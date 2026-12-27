///|
/// Return original row positions for the first feasible retained size.
fn retain(
  values : Array[@audit.SensitiveValue?],
  target : @model.PrivacyTarget,
) -> Result[Array[Int32], @model.KanonError] {
  let total = values.length()
  if total < target.k {
    return Err(Unsatisfiable("original row count is below k"))
  }
  let by_value : Map[@audit.SensitiveValue, Array[Int32]] = Map([])
  for row, value in values {
    if value is Some(key) {
      match by_value.get(key) {
        Some(bucket) => bucket.push(row)
        None => by_value[key] = [row]
      }
    }
  }
  let keys = []
  for key, _ in by_value {
    keys.push(key)
  }
  keys.sort()
  if target.distinct_l is Some(minimum) && keys.length() < minimum {
    return Err(
      Unsatisfiable("original table has fewer sensitive values than distinct-l"),
    )
  }
  let buckets = keys.map(key => by_value[key])
  let counts = buckets.map(bucket => bucket.length())
  let removed = Array::make(total, false)
  let limit = target.max_suppression.min(total - target.k)
  for count in 0..<=limit {
    if @audit.single_class_feasible(total - count, counts, target) {
      let retained = []
      for row, marked in removed {
        if !marked {
          retained.push(row)
        }
      }
      return Ok(retained)
    }
    if count == limit || buckets.is_empty() {
      break
    }
    // Sorted keys break bucket ties. Original row order breaks ties within a bucket.
    let mut largest = 0
    for i in 1..<counts.length() {
      if counts[i] > counts[largest] {
        largest = i
      }
    }
    let bucket = buckets[largest]
    removed[bucket[bucket.length() - counts[largest]]] = true
    counts[largest] -= 1
  }
  Err(
    Unsatisfiable(
      "no retained subset fits the privacy targets and suppression budget",
    ),
  )
}
