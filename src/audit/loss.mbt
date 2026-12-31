///|
/// Find the numeric QID bounds of a validated, nonempty original table.
pub fn numeric_domains(
  original : @model.GenTable,
  roles : Array[@model.Role],
) -> Array[(Int64, Int64)?] {
  Array::makei(roles.length(), col => {
    if roles[col] is NumericQid(_) &&
      original.rows[0][col] is NumRange(first, _) {
      let mut lo = first
      let mut hi = first
      for row in original.rows {
        if row[col] is NumRange(value, _) {
          lo = lo.min(value)
          hi = hi.max(value)
        }
      }
      Some((lo, hi))
    } else {
      None
    }
  })
}

///|
/// Compute the normalized information-loss penalty in `[0, 1]` for a single QID cell.
pub fn penalty(
  value : @model.GenValue,
  role : @model.Role,
  domain : (Int64, Int64)?,
) -> Double {
  match (value, role, domain) {
    (NumRange(lo, hi), NumericQid(_), Some((min, max))) if min < max =>
      @model.span(lo, hi).to_double() / @model.span(min, max).to_double()
    (CatNode(node), CategoricalQid(tree), _) =>
      if tree.leaves(tree.root()) <= 1 {
        0.0
      } else {
        (tree.leaves(node) - 1).to_double() /
        (tree.leaves(tree.root()) - 1).to_double()
      }
    (Suppressed, _, _) => 1.0
    _ => 0.0
  }
}

///|
/// Compute loss for a validated candidate using original numeric domains.
pub fn ncp(
  candidate : @model.GenTable,
  roles : Array[@model.Role],
  domains : Array[(Int64, Int64)?],
) -> Double {
  let mut sum = 0.0
  let mut qids = 0
  for col, role in roles {
    if role is NumericQid(_) || role is CategoricalQid(_) {
      qids += 1
      for row in candidate.rows {
        sum += penalty(row[col], role, domains[col])
      }
    }
  }
  sum / (qids.to_double() * candidate.rows.length().to_double())
}
