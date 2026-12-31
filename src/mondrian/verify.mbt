///|
/// Error returned by `verify` distinguishing invalid original input, invalid
/// candidate structure/generalization, and privacy-threshold violations.
pub(all) enum VerifyError {
  BadOriginal(@model.KanonError)
  InvalidCandidate(String)
  PrivacyFailure(@audit.AuditReport)
}

///|
/// Independently verify `candidate` against `original`, `schema`, and `target`,
/// checking row-by-row generalization validity and recomputing all privacy metrics and NCP/DM.
pub fn verify(
  original : @model.RawTable,
  candidate : @model.GenTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
) -> Result[@audit.AuditReport, VerifyError] {
  if target.validate(schema) is Err(error) {
    return Err(BadOriginal(error))
  }
  match @model.encode_original(original, schema) {
    Ok(encoded) => {
      let roles = schema.layout(encoded.header, allow_projected=true).unwrap()
      let domains = @audit.numeric_domains(encoded, roles)
      verify_encoded(encoded, candidate, schema, target, roles, domains)
    }
    Err(error) => Err(BadOriginal(error))
  }
}

///|
fn verify_encoded(
  original : @model.GenTable,
  candidate : @model.GenTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
  roles : Array[@model.Role],
  domains : Array[(Int64, Int64)?],
) -> Result[@audit.AuditReport, VerifyError] {
  if candidate.header != original.header {
    return Err(
      InvalidCandidate(
        "candidate header must match original projection in order",
      ),
    )
  }
  if candidate.rows.length() != original.rows.length() {
    return Err(InvalidCandidate("candidate row count differs from original"))
  }
  for row, values in candidate.rows {
    if values.length() != roles.length() {
      return Err(
        InvalidCandidate("invalid candidate column count on row \{row + 1}"),
      )
    }
    let mut marked = 0
    for value in values {
      if value is Suppressed {
        marked += 1
      }
    }
    if marked == roles.length() {
      continue
    }
    if marked > 0 {
      return Err(
        InvalidCandidate("partial suppression on candidate row \{row + 1}"),
      )
    }
    for col, role in roles {
      let source = original.rows[row][col]
      let value = values[col]
      let valid = match (role, source, value) {
        (NumericQid(_), NumRange(n, _), NumRange(lo, hi)) => {
          let (min, max) = domains[col].unwrap()
          min <= lo && lo <= n && n <= hi && hi <= max
        }
        (CategoricalQid(tree), CatNode(src), CatNode(out)) =>
          tree.name(out) is Some(_) && tree.is_ancestor(out, src)
        (
          Ignore
          | CategoricalSensitive
          | OrderedNumeric(_),
          Raw(before),
          Raw(after),
        ) => before == after
        _ => false
      }
      if !valid {
        return Err(
          InvalidCandidate(
            "invalid candidate value on row \{row + 1}, column \{candidate.header[col]}",
          ),
        )
      }
    }
  }
  match @audit.audit(candidate, schema, target) {
    Ok(report) => {
      let report = report.with_ncp(@audit.ncp(candidate, roles, domains))
      if report.compliant {
        Ok(report)
      } else {
        Err(PrivacyFailure(report))
      }
    }
    Err(_) => Err(InvalidCandidate("candidate values could not be audited"))
  }
}
