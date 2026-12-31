///|
/// Validated single-rooted acyclic generalization hierarchy tree rooted at `"*"`.
struct Hierarchy {
  names : Array[String]
  ids : Map[String, Int32]
  parents : Array[Int32]
  depths : Array[Int32]
  leaf_counts : Array[Int32]
  root_id : Int32
}

///|
/// Build and validate a generalization hierarchy from `(node_name, parent_name?)` pairs.
pub fn Hierarchy::new(
  nodes : Array[(String, String?)],
) -> Result[Hierarchy, KanonError] {
  let names = []
  let ids = Map([])
  for i, entry in nodes {
    let (name, _) = entry
    if name.is_empty() || name == suppression_marker || ids.contains(name) {
      return Err(InvalidInput("invalid or duplicate hierarchy node: " + name))
    }
    ids[name] = i
    names.push(name)
  }
  guard ids.get("*") is Some(root_id) else {
    return Err(InvalidInput("hierarchy must have root *"))
  }
  let parents = Array::make(nodes.length(), -1)
  let children = Array::makei(nodes.length(), _ => [])
  for i, entry in nodes {
    let (name, parent) = entry
    if i == root_id {
      if parent is Some(_) {
        return Err(InvalidInput("hierarchy root must have no parent"))
      }
    } else {
      guard parent is Some(label) && ids.get(label) is Some(parent_id) else {
        return Err(InvalidInput("missing hierarchy parent: " + name))
      }
      parents[i] = parent_id
      children[parent_id].push(i)
    }
  }
  let depths = Array::make(nodes.length(), 0)
  let order = [root_id]
  for pos = 0; pos < order.length(); pos = pos + 1 {
    let node = order[pos]
    for child in children[node] {
      depths[child] = depths[node] + 1
      order.push(child)
    }
  }
  if order.length() != nodes.length() {
    return Err(InvalidInput("hierarchy contains a disconnected cycle"))
  }
  let leaf_counts = Array::make(nodes.length(), 0)
  for pos = order.length() - 1; pos >= 0; pos = pos - 1 {
    let node = order[pos]
    if children[node].is_empty() {
      leaf_counts[node] = 1
    }
    if node != root_id {
      leaf_counts[parents[node]] += leaf_counts[node]
    }
  }
  Ok({ names, ids, parents, depths, leaf_counts, root_id, })
}

///|
/// Look up the internal integer node ID for `name`.
pub fn Hierarchy::node(self : Hierarchy, name : String) -> Int32? {
  self.ids.get(name)
}

///|
/// Look up the label string for node ID `node`.
pub fn Hierarchy::name(self : Hierarchy, node : Int32) -> String? {
  self.names.get(node)
}

///|
/// Return the node ID of the unique root `"*"`.
pub fn Hierarchy::root(self : Hierarchy) -> Int32 {
  self.root_id
}

///|
/// Return the number of leaf descendants in the subtree rooted at `node`.
pub fn Hierarchy::leaves(self : Hierarchy, node : Int32) -> Int32 {
  self.leaf_counts[node]
}

///|
/// Return the parent node ID of `node`, or `None` for the root.
pub fn Hierarchy::parent(self : Hierarchy, node : Int32) -> Int32? {
  if node == self.root_id {
    None
  } else {
    Some(self.parents[node])
  }
}

///|
/// Return the lowest common ancestor of node IDs `a` and `b`.
pub fn Hierarchy::lca(self : Hierarchy, a : Int32, b : Int32) -> Int32 {
  let mut left = a
  let mut right = b
  while self.depths[left] > self.depths[right] {
    left = self.parents[left]
  }
  while self.depths[right] > self.depths[left] {
    right = self.parents[right]
  }
  while left != right {
    left = self.parents[left]
    right = self.parents[right]
  }
  left
}

///|
/// Return true iff `ancestor` lies on the path from `node` up to the root (inclusive).
pub fn Hierarchy::is_ancestor(
  self : Hierarchy,
  ancestor : Int32,
  node : Int32,
) -> Bool {
  self.lca(ancestor, node) == ancestor
}
