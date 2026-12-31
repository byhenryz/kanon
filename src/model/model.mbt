///|
/// Reserved cell token marking a fully suppressed row in generalized CSV output.
pub let suppression_marker : String = "__SUPPRESSED__"

///|
/// Error returned by model validation, auditing, or Mondrian anonymization.
#derive(Eq, Debug)
pub(all) enum KanonError {
  InvalidInput(String)
  Unsatisfiable(String)
}

///|
/// Privacy role assigned to each column in a table `Schema`.
pub(all) enum Role {
  DirectId
  NumericQid(Int32)
  CategoricalQid(Hierarchy)
  CategoricalSensitive
  OrderedNumeric(Int32)
  Ignore
}

///|
/// Validated table schema declaring column roles and generalization hierarchies.
struct Schema {
  roles : Map[String, Role]
  has_sensitive : Bool
}

///|
/// Construct and validate a `Schema` from `(column_name, role)` pairs.
pub fn Schema::new(
  columns : Array[(String, Role)],
) -> Result[Schema, KanonError] {
  let roles = Map([])
  let mut qids = 0
  let mut sensitive = 0
  for entry in columns {
    let (name, role) = entry
    if name.is_empty() || roles.contains(name) {
      return Err(InvalidInput("empty or duplicate schema column: " + name))
    }
    match role {
      NumericQid(d) | OrderedNumeric(d) if d < 0 || d > 4 =>
        return Err(InvalidInput("decimals out of range: " + name))
      NumericQid(_) | CategoricalQid(_) => qids += 1
      OrderedNumeric(_) | CategoricalSensitive => sensitive += 1
      _ => ()
    }
    roles[name] = role
  }
  if qids == 0 || sensitive > 1 {
    return Err(
      InvalidInput(
        "schema needs at least one QID and at most one sensitive column",
      ),
    )
  }
  Ok({ roles, has_sensitive: sensitive == 1, })
}

///|
/// Resolve roles in physical column order, accepting either a full header or,
/// when allowed, the header with all direct identifiers omitted.
pub fn Schema::layout(
  self : Schema,
  header : Array[String],
  allow_projected~ : Bool = false,
) -> Result[Array[Role], KanonError] {
  let seen = Map([])
  let layout = []
  let mut ids_present = 0
  for name in header {
    guard self.roles.get(name) is Some(role) && !seen.contains(name) else {
      return Err(InvalidInput("unknown or duplicate column: " + name))
    }
    seen[name] = ()
    if role is DirectId {
      ids_present += 1
    }
    layout.push(role)
  }
  if header.length() != self.roles.length() {
    if !allow_projected || ids_present != 0 {
      return Err(InvalidInput("missing schema columns"))
    }
    for name, role in self.roles {
      if !(role is DirectId) && !seen.contains(name) {
        return Err(InvalidInput("missing schema column: " + name))
      }
    }
  }
  Ok(layout)
}

///|
/// Privacy thresholds (`k`, optional `distinct_l`/`entropy_l`/`t_closeness`, and
/// `max_suppression` row budget).
pub struct PrivacyTarget {
  k : Int32
  distinct_l : Int32?
  entropy_l : Double?
  t_closeness : Double?
  max_suppression : Int32
}

///|
/// Construct a `PrivacyTarget` with required `k` and optional diversity/closeness bounds.
pub fn PrivacyTarget::new(
  k : Int32,
  distinct_l~ : Int32? = None,
  entropy_l~ : Double? = None,
  t_closeness~ : Double? = None,
  max_suppression~ : Int32 = 0,
) -> PrivacyTarget {
  { k, distinct_l, entropy_l, t_closeness, max_suppression, }
}

///|
/// Validate `self` against `schema` (checking bounds and sensitive-column requirements).
pub fn PrivacyTarget::validate(
  self : PrivacyTarget,
  schema : Schema,
) -> Result[Unit, KanonError] {
  if self.k <= 0 || self.max_suppression < 0 {
    return Err(
      InvalidInput("k must be positive and suppression budget nonnegative"),
    )
  }
  if self.distinct_l is Some(l) && l < 1 {
    return Err(InvalidInput("distinct-l must be positive"))
  }
  if self.entropy_l is Some(l) && (!(l >= 1.0) || l - l != 0.0) {
    return Err(InvalidInput("entropy-l must be finite and at least one"))
  }
  if self.t_closeness is Some(t) && !(t >= 0.0 && t <= 1.0) {
    return Err(InvalidInput("t-closeness must be in [0,1]"))
  }
  if !schema.has_sensitive &&
    (
      self.distinct_l is Some(_) ||
      self.entropy_l is Some(_) ||
      self.t_closeness is Some(_)
    ) {
    return Err(InvalidInput("l/t targets require a sensitive column"))
  }
  Ok(())
}

///|
/// Typed cell value in a generalized table (numeric interval, hierarchy node,
/// suppression marker, or raw string).
#derive(Eq, Debug)
pub(all) enum GenValue {
  NumRange(Int64, Int64)
  CatNode(Int32)
  Suppressed
  Raw(String)
}

///|
/// Un-generalized original string table with header and data rows.
pub(all) struct RawTable {
  header : Array[String]
  rows : Array[Array[String]]
}

///|
/// Generalized typed table projected according to a `Schema`.
pub(all) struct GenTable {
  header : Array[String]
  rows : Array[Array[GenValue]]
}

///|
/// Validate and encode an original `RawTable` into a projected `GenTable`
/// (dropping `DirectId` columns).
pub fn encode_original(
  table : RawTable,
  schema : Schema,
) -> Result[GenTable, KanonError] {
  guard schema.layout(table.header) is Ok(layout) else {
    return Err(InvalidInput("original header must match schema"))
  }
  if table.rows.is_empty() {
    return Err(InvalidInput("original table must contain data"))
  }
  let header = []
  for col, role in layout {
    if !(role is DirectId) {
      header.push(table.header[col])
    }
  }
  let rows = []
  for i, row in table.rows {
    if row.length() != layout.length() {
      return Err(InvalidInput("invalid column count on original row \{i + 1}"))
    }
    let values = []
    for col, role in layout {
      let value = row[col]
      if value.is_empty() || value == suppression_marker {
        return Err(
          InvalidInput("empty or reserved value on original row \{i + 1}"),
        )
      }
      match role {
        DirectId => ()
        NumericQid(d) =>
          match parse_fixed(value, d) {
            Ok(n) => values.push(NumRange(n, n))
            Err(e) => return Err(e)
          }
        OrderedNumeric(d) =>
          match parse_fixed(value, d) {
            Ok(_) => values.push(Raw(value))
            Err(e) => return Err(e)
          }
        CategoricalQid(tree) =>
          match tree.node(value) {
            Some(node) => values.push(CatNode(node))
            None =>
              return Err(InvalidInput("unknown hierarchy value: " + value))
          }
        _ => values.push(Raw(value))
      }
    }
    rows.push(values)
  }
  Ok({ header, rows, })
}
