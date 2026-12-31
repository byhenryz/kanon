///|
/// Mondrian multidimensional partitioning strategy (`Strict` or `Relaxed`).
pub(all) enum PartitionMode {
  Strict
  Relaxed
}

///|
/// Output of `anonymize`: independently verified generalized table and its audit report.
pub struct AnonymizeResult {
  table : @model.GenTable
  report : @audit.AuditReport
}

///|
/// Anonymize `table` under `schema` and `target` using deterministic Mondrian
/// generalization (`Strict` or `Relaxed`) and minimum maximum-bucket suppression.
pub fn anonymize(
  table : @model.RawTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
  mode : PartitionMode,
) -> Result[AnonymizeResult, @model.KanonError] {
  if target.validate(schema) is Err(error) {
    return Err(error)
  }
  let original = match @model.encode_original(table, schema) {
    Ok(encoded) => encoded
    Err(error) => return Err(error)
  }
  let roles = schema.layout(original.header, allow_projected=true).unwrap()
  let domains = @audit.numeric_domains(original, roles)
  let all = Array::makei(original.rows.length(), i => i)
  guard @audit.sensitive_values(original, roles, all) is Ok(sensitive) else {
    return Err(InvalidInput("invalid original sensitive values"))
  }
  let retained = match retain(sensitive, target) {
    Ok(rows) => rows
    Err(error) => return Err(error)
  }
  let reference = @audit.Reference::new(sensitive, retained)
  let legal = (rows : Array[Int32]) => {
    rows.length() >= target.k && reference.metrics(rows).satisfies(target)
  }
  let output = Array::makei(original.rows.length(), _ => {
    Array::make(roles.length(), @model.Suppressed)
  })
  let pending = [retained]
  while pending.pop() is Some(rows) {
    let axes = partition_axes(original, rows, roles, domains)
    let mut children = None
    // Division avoids overflow for k near Int::MAX_VALUE.
    if rows.length() / 2 >= target.k {
      for axis in axes {
        children = match (roles[axis.column], axis.cover) {
          (NumericQid(_), _) =>
            split_numeric(original, rows, axis.column, mode, legal)
          (CategoricalQid(tree), CatNode(common)) =>
            split_category(original, rows, axis.column, tree, common, legal)
          _ => None
        }
        if children is Some(_) {
          break
        }
      }
    }
    match children {
      Some(groups) =>
        for group in groups {
          pending.push(group)
        }
      None =>
        for row in rows {
          let values = original.rows[row].copy()
          for axis in axes {
            values[axis.column] = axis.cover
          }
          output[row] = values
        }
    }
  }
  let candidate : @model.GenTable = { header: original.header, rows: output, }
  match verify_encoded(original, candidate, schema, target, roles, domains) {
    Ok(report) => Ok({ table: candidate, report, })
    Err(_) =>
      Err(InvalidInput("generated candidate failed independent verification"))
  }
}
