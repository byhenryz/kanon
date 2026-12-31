///|
/// Privacy constraint category reported in equivalence-class violations.
#derive(Eq, Debug)
pub(all) enum Constraint {
  K
  DistinctL
  EntropyL
  TCloseness
}

///|
/// Equivalence class failing one or more privacy constraints, with 1-based row numbers.
pub struct Violation {
  key : Array[String]
  rows : Array[Int32]
  constraints : Array[Constraint]
}

///|
/// Deterministic privacy audit report covering compliance, worst-case metrics,
/// violations, suppression counts, NCP, and discernibility metric (DM).
pub struct AuditReport {
  compliant : Bool
  actual_k : Int32?
  actual_distinct_l : Int32?
  actual_entropy_l : Double?
  actual_t_closeness : Double?
  violations : Array[Violation]
  suppressed : Int32
  over_budget : Bool
  no_retained : Bool
  ncp : Double?
  dm : Int64
}

///|
fn key_field(value : @model.GenValue, role : @model.Role) -> String? {
  match (value, role) {
    (NumRange(lo, hi), NumericQid(d)) if lo == hi =>
      Some(@model.format_fixed(lo, d))
    (NumRange(lo, hi), NumericQid(d)) if lo < hi =>
      Some(
        "[" +
        @model.format_fixed(lo, d) +
        "," +
        @model.format_fixed(hi, d) +
        "]",
      )
    (CatNode(node), CategoricalQid(tree)) => tree.name(node)
    _ => None
  }
}

///|
/// Audit a typed `GenTable` against `schema` and `target`, returning exact
/// k-anonymity, distinct/entropy l-diversity, EMD t-closeness, DM, and violations.
pub fn audit(
  table : @model.GenTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
) -> Result[AuditReport, @model.KanonError] {
  if target.validate(schema) is Err(error) {
    return Err(error)
  }
  guard schema.layout(table.header, allow_projected=true) is Ok(roles) else {
    return Err(InvalidInput("audit header must match full or projected schema"))
  }
  let total = table.rows.length()
  if total == 0 {
    return Err(InvalidInput("audit table must contain data"))
  }
  let keep_cols = []
  let mut has_sensitive = false
  for col, role in roles {
    if !(role is DirectId) {
      keep_cols.push(col)
    }
    if role is CategoricalSensitive || role is OrderedNumeric(_) {
      has_sensitive = true
    }
  }
  let groups : Map[Array[String], Array[Int32]] = Map([])
  let retained = []
  for row, values in table.rows {
    if values.length() != roles.length() {
      return Err(InvalidInput("invalid column count on row \{row + 1}"))
    }
    let mut marks = 0
    for col in keep_cols {
      if values[col] is Suppressed {
        marks += 1
      }
    }
    if marks == keep_cols.length() {
      continue
    }
    if marks > 0 {
      return Err(InvalidInput("partial suppression on row \{row + 1}"))
    }
    let key = []
    for col, role in roles {
      let value = values[col]
      match role {
        NumericQid(_) | CategoricalQid(_) =>
          match key_field(value, role) {
            Some(field) => key.push(field)
            None => return Err(InvalidInput("invalid QID on row \{row + 1}"))
          }
        _ =>
          if !(value is Raw(text) &&
            !text.is_empty() &&
            text != @model.suppression_marker) {
            return Err(InvalidInput("invalid raw field on row \{row + 1}"))
          }
      }
    }
    retained.push(row)
    match groups.get(key) {
      Some(rows) => rows.push(row)
      None => groups[key] = [row]
    }
  }
  let sensitive = match sensitive_values(table, roles, retained) {
    Ok(values) => values
    Err(error) => return Err(error)
  }
  let reference = Reference::new(sensitive, retained)
  let keys = []
  for key, _ in groups {
    keys.push(key)
  }
  keys.sort()
  let suppressed = total - retained.length()
  let mut dm = suppressed.to_int64() * total.to_int64()
  let mut smallest = total
  let mut distinct = total
  let mut entropy = 0.0
  let mut distance = 0.0
  let violations = []
  for i, key in keys {
    let rows = groups[key]
    let metrics = reference.metrics(rows)
    smallest = smallest.min(metrics.size)
    distinct = distinct.min(metrics.distinct)
    entropy = if i == 0 {
      metrics.entropy
    } else {
      entropy.min(metrics.entropy)
    }
    distance = distance.max(metrics.distance)
    dm += metrics.size.to_int64() * metrics.size.to_int64()
    let constraints = []
    if metrics.size < target.k {
      constraints.push(K)
    }
    if !enough_distinct(target, metrics.distinct) {
      constraints.push(DistinctL)
    }
    if !enough_entropy(target, metrics.entropy) {
      constraints.push(EntropyL)
    }
    if !close_enough(target, metrics.distance) {
      constraints.push(TCloseness)
    }
    if !constraints.is_empty() {
      violations.push({ key, rows: rows.map(row => row + 1), constraints, })
    }
  }
  let over_budget = suppressed > target.max_suppression
  let no_retained = retained.is_empty()
  let report_sensitive = has_sensitive && !no_retained
  Ok({
    compliant: !over_budget && !no_retained && violations.is_empty(),
    actual_k: if no_retained {
      None
    } else {
      Some(smallest)
    },
    actual_distinct_l: if report_sensitive {
      Some(distinct)
    } else {
      None
    },
    actual_entropy_l: if report_sensitive {
      Some(@math.exp(entropy))
    } else {
      None
    },
    actual_t_closeness: if report_sensitive {
      Some(distance)
    } else {
      None
    },
    violations,
    suppressed,
    over_budget,
    no_retained,
    ncp: None,
    dm,
  })
}

///|
/// Return a copy of `self` with its Normalized Certainty Penalty (`ncp`) set to `value`.
pub fn AuditReport::with_ncp(self : AuditReport, value : Double) -> AuditReport {
  { ..self, ncp: Some(value), }
}
