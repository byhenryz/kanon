///|
/// Typed sensitive attribute value (categorical string or scaled ordered integer).
#derive(Eq, Compare, Hash)
pub(all) enum SensitiveValue {
  Category(String)
  Ordered(Int64)
}

///|
/// Parse normalized sensitive values from already shape-validated records.
pub fn sensitive_values(
  table : @model.GenTable,
  roles : Array[@model.Role],
  retained : Array[Int32],
) -> Result[Array[SensitiveValue?], @model.KanonError] {
  let values = Array::make(table.rows.length(), None)
  for col, role in roles {
    match role {
      CategoricalSensitive =>
        for row in retained {
          guard table.rows[row][col] is Raw(text) else {
            return Err(InvalidInput("invalid sensitive value"))
          }
          values[row] = Some(Category(text))
        }
      OrderedNumeric(decimals) =>
        for row in retained {
          guard table.rows[row][col] is Raw(text) else {
            return Err(InvalidInput("invalid sensitive value"))
          }
          match @model.parse_fixed(text, decimals) {
            Ok(value) => values[row] = Some(Ordered(value))
            Err(error) => return Err(error)
          }
        }
      _ => ()
    }
  }
  Ok(values)
}

///|
/// Global sensitive-value reference distribution over retained rows for EMD computation.
struct Reference {
  ranks : Array[Int32]
  totals : Array[Int32]
  size : Int32
  ordered : Bool
}

///|
/// Build a global sensitive-value `Reference` distribution over `retained` row indices.
pub fn Reference::new(
  values : Array[SensitiveValue?],
  retained : Array[Int32],
) -> Reference {
  let unique = Map([])
  for row in retained {
    if values[row] is Some(value) {
      unique[value] = ()
    }
  }
  let support = []
  for key, _ in unique {
    support.push(key)
  }
  support.sort()
  let ids = Map([])
  for rank, value in support {
    ids[value] = rank
  }
  let ranks = Array::make(values.length(), -1)
  let totals = Array::make(support.length(), 0)
  for row in retained {
    if values[row] is Some(value) {
      let id = ids[value]
      ranks[row] = id
      totals[id] += 1
    }
  }
  let ordered = support.get(0) is Some(Ordered(_))
  { ranks, totals, size: retained.length(), ordered, }
}

///|
/// Privacy metrics (`size`, `distinct`, Shannon `entropy`, and EMD `distance`) for one class.
pub struct ClassMetrics {
  size : Int32
  distinct : Int32
  entropy : Double
  distance : Double
}

///|
/// Compute `(distinct_count, shannon_entropy)` for a non-empty class frequency vector.
pub fn class_entropy(counts : Array[Int32], size : Int32) -> (Int32, Double) {
  let mut distinct = 0
  let mut entropy = 0.0
  for count in counts {
    if count > 0 {
      distinct += 1
      let p = count.to_double() / size.to_double()
      entropy -= p * @math.ln(p)
    }
  }
  (distinct, entropy)
}

///|
/// Compute privacy metrics for the equivalence class `rows` relative to `self`.
pub fn Reference::metrics(
  self : Reference,
  rows : Array[Int32],
) -> ClassMetrics {
  let size = rows.length()
  if self.totals.is_empty() {
    return { size, distinct: 0, entropy: 0.0, distance: 0.0, }
  }
  let counts = Array::make(self.totals.length(), 0)
  for row in rows {
    counts[self.ranks[row]] += 1
  }
  let (distinct, entropy) = class_entropy(counts, size)
  let local_size = size.to_int64()
  let global_size = self.size.to_int64()
  let mut distance = 0.0
  if self.ordered {
    let mut local_prefix = 0L
    let mut global_prefix = 0L
    for i in 0..<(counts.length() - 1) {
      local_prefix += counts[i].to_int64()
      global_prefix += self.totals[i].to_int64()
      let delta = local_prefix * global_size - global_prefix * local_size
      distance += delta.abs().to_double()
    }
    if counts.length() > 1 {
      distance /= (local_size * global_size).to_double() *
        (counts.length() - 1).to_double()
    }
  } else {
    for i, count in counts {
      let delta = count.to_int64() * global_size -
        self.totals[i].to_int64() * local_size
      distance += delta.abs().to_double()
    }
    distance /= (local_size * global_size).to_double() * 2.0
  }
  { size, distinct, entropy, distance, }
}

///|
let tolerance : Double = 1.0e-12

///|
fn enough_distinct(target : @model.PrivacyTarget, distinct : Int32) -> Bool {
  match target.distinct_l {
    Some(minimum) => distinct >= minimum
    None => true
  }
}

///|
fn enough_entropy(target : @model.PrivacyTarget, entropy : Double) -> Bool {
  match target.entropy_l {
    Some(minimum) => entropy >= @math.ln(minimum) - tolerance
    None => true
  }
}

///|
fn close_enough(target : @model.PrivacyTarget, distance : Double) -> Bool {
  match target.t_closeness {
    Some(maximum) => distance <= maximum + tolerance
    None => true
  }
}

///|
/// Return true iff `self` satisfies all configured diversity and closeness thresholds in `target`.
pub fn ClassMetrics::satisfies(
  self : ClassMetrics,
  target : @model.PrivacyTarget,
) -> Bool {
  self.size >= target.k &&
  enough_distinct(target, self.distinct) &&
  enough_entropy(target, self.entropy) &&
  close_enough(target, self.distance)
}

///|
/// For a sole retained class, the reference and class distributions coincide.
pub fn single_class_feasible(
  size : Int32,
  counts : Array[Int32],
  target : @model.PrivacyTarget,
) -> Bool {
  let (distinct, entropy) = class_entropy(counts, size)
  size >= target.k &&
  enough_distinct(target, distinct) &&
  enough_entropy(target, entropy)
}
