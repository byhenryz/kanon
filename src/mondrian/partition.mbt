///|
priv struct Axis {
  column : Int32
  cover : @model.GenValue
  width : Double
}

///|
fn numeric_point(row : Array[@model.GenValue], col : Int32) -> Int64 {
  guard row[col] is NumRange(point, _) else { abort("expected numeric QID") }
  point
}

///|
fn category(row : Array[@model.GenValue], col : Int32) -> Int32 {
  guard row[col] is CatNode(node) else { abort("expected categorical QID") }
  node
}

///|
fn partition_axes(
  source : @model.GenTable,
  rows : Array[Int32],
  roles : Array[@model.Role],
  domains : Array[(Int64, Int64)?],
) -> Array[Axis] {
  let axes = []
  let first = source.rows[rows[0]]
  for column, role in roles {
    let cover : @model.GenValue = match role {
      NumericQid(_) => {
        let start = numeric_point(first, column)
        let mut lo = start
        let mut hi = start
        for row in rows {
          let n = numeric_point(source.rows[row], column)
          lo = lo.min(n)
          hi = hi.max(n)
        }
        NumRange(lo, hi)
      }
      CategoricalQid(tree) => {
        let mut common = category(first, column)
        for row in rows {
          common = tree.lca(common, category(source.rows[row], column))
        }
        CatNode(common)
      }
      _ => continue
    }
    let width = @audit.penalty(cover, role, domains[column])
    axes.push({ column, cover, width, })
  }
  axes.sort_by((left, right) => {
    let order = right.width.compare(left.width)
    if order == 0 {
      left.column.compare(right.column)
    } else {
      order
    }
  })
  axes
}

///|
fn split_numeric(
  source : @model.GenTable,
  rows : Array[Int32],
  col : Int32,
  mode : PartitionMode,
  legal : (Array[Int32]) -> Bool,
) -> Array[Array[Int32]]? {
  let sorted = rows.copy()
  sorted.sort_by((left, right) => {
    let a = numeric_point(source.rows[left], col)
    let b = numeric_point(source.rows[right], col)
    if a == b {
      left.compare(right)
    } else {
      a.compare(b)
    }
  })
  let middle = sorted.length() / 2
  let mut cut = middle
  if mode is Strict {
    let median = numeric_point(source.rows[sorted[middle]], col)
    while cut < sorted.length() &&
          numeric_point(source.rows[sorted[cut]], col) == median {
      cut += 1
    }
    if cut == sorted.length() {
      cut = middle
      while cut > 0 &&
            numeric_point(source.rows[sorted[cut - 1]], col) == median {
        cut -= 1
      }
    }
  }
  if cut == 0 || cut == sorted.length() {
    return None
  }
  let left = sorted[:cut].to_owned()
  let right = sorted[cut:].to_owned()
  if legal(left) && legal(right) {
    Some([left, right])
  } else {
    None
  }
}

///|
priv struct Bucket {
  node : Int32
  label : String
  first : Int32
  rows : Array[Int32]
}

///|
fn split_category(
  source : @model.GenTable,
  rows : Array[Int32],
  col : Int32,
  tree : @model.Hierarchy,
  common : Int32,
  legal : (Array[Int32]) -> Bool,
) -> Array[Array[Int32]]? {
  let by_node : Map[Int32, Array[Int32]] = Map([])
  for row in rows {
    let mut node = category(source.rows[row], col)
    if node != common {
      while tree.parent(node) is Some(parent) && parent != common {
        node = parent
      }
    }
    match by_node.get(node) {
      Some(bucket) => bucket.push(row)
      None => by_node[node] = [row]
    }
  }
  if by_node.length() < 2 {
    return None
  }
  let buckets = []
  for node, rows in by_node {
    let mut first = rows[0]
    for row in rows {
      first = first.min(row)
    }
    buckets.push({ node, label: tree.name(node).unwrap(), first, rows, })
  }
  buckets.sort_by((left, right) => {
    let size = left.rows.length().compare(right.rows.length())
    if size != 0 {
      size
    } else {
      let name = left.label.compare(right.label)
      if name == 0 {
        left.first.compare(right.first)
      } else {
        name
      }
    }
  })
  let groups = []
  let residue = []
  for bucket in buckets {
    if bucket.node != common && legal(bucket.rows) {
      groups.push(bucket.rows)
    } else {
      for row in bucket.rows {
        residue.push(row)
      }
    }
  }
  if !residue.is_empty() {
    if legal(residue) {
      groups.push(residue)
    } else {
      if groups.length() < 2 {
        return None
      }
      let mut absorbed = false
      for i, group in groups {
        let merged = group + residue
        if legal(merged) {
          groups[i] = merged
          absorbed = true
          break
        }
      }
      if !absorbed {
        return None
      }
    }
  }
  if groups.length() >= 2 {
    Some(groups)
  } else {
    None
  }
}
