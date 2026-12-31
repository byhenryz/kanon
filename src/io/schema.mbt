///|
/// Error raised when parsing JSON schemas or encoding/decoding CSV tables fails.
#derive(Debug)
pub(all) suberror IoError {
  CsvSyntax(String)
  InvalidData(String)
}

///|
/// Extract the human-readable error message from an `IoError`.
pub fn IoError::message(self : IoError) -> String {
  match self {
    CsvSyntax(message) | InvalidData(message) => message
  }
}

///|
fn plain_field(text : StringView) -> Bool {
  !text.is_empty() && !text.contains_any(chars=",\"\r\n")
}

///|
/// Parse and validate a JSON schema string with duplicate-key rejection.
#warnings("-result_error_return")
pub fn parse_schema(text : String) -> Result[@model.Schema, IoError] {
  Ok(schema_from_json(text)) catch {
    error => Err(error)
  }
}

///|
fn schema_from_json(text : String) -> @model.Schema raise IoError {
  let json = @json.parse(text) catch {
    _ => raise InvalidData("invalid Schema JSON")
  }
  reject_duplicate_keys(text)
  guard json is Object(fields) && fields.get("columns") is Some(Array(entries)) else {
    raise InvalidData("Schema needs a columns array")
  }
  let columns = []
  for entry in entries {
    guard entry is Object(fields) &&
      fields.get("name") is Some(String(name)) &&
      plain_field(name[:]) else {
      raise InvalidData("invalid Schema column name")
    }
    guard fields.get("role") is Some(String(role)) else {
      raise InvalidData("missing role on Schema column: " + name)
    }
    let parsed : @model.Role = match role {
      "direct_id" => DirectId
      "ignore" => Ignore
      "categorical_sensitive" => CategoricalSensitive
      "numeric_qid" => NumericQid(schema_decimals(fields, name))
      "ordered_numeric" => OrderedNumeric(schema_decimals(fields, name))
      "categorical_qid" => CategoricalQid(schema_tree(fields, name))
      _ => raise InvalidData("unknown Schema role: " + role)
    }
    columns.push((name, parsed))
  }
  match @model.Schema::new(columns) {
    Ok(schema) => schema
    Err(InvalidInput(message) | Unsatisfiable(message)) =>
      raise InvalidData(message)
  }
}

///|
fn schema_decimals(
  fields : Map[String, Json],
  name : String,
) -> Int32 raise IoError {
  guard fields.get("decimals") is Some(Number(n, ..)) &&
    n >= 0.0 &&
    n <= 4.0 &&
    n.to_int().to_double() == n else {
    raise InvalidData("decimals must be an integer in [0,4] on column: " + name)
  }
  n.to_int()
}

///|
fn schema_tree(
  fields : Map[String, Json],
  name : String,
) -> @model.Hierarchy raise IoError {
  guard fields.get("parent") is Some(Object(parents)) else {
    raise InvalidData("categorical QID needs a parent object: " + name)
  }
  let nodes = []
  for node, parent in parents {
    if !plain_field(node[:]) {
      raise InvalidData("invalid hierarchy node: " + node)
    }
    let parent_name = match parent {
      Null => None
      String(value) => Some(value)
      _ => raise InvalidData("invalid parent of node: " + node)
    }
    nodes.push((node, parent_name))
  }
  match @model.Hierarchy::new(nodes) {
    Ok(tree) => tree
    Err(InvalidInput(message) | Unsatisfiable(message)) =>
      raise InvalidData(message)
  }
}

///|
/// The standard JSON parser accepts duplicate properties. For Schema, reject
/// them after syntax validation so an apparent column role cannot be overwritten.
fn reject_duplicate_keys(text : String) -> Unit raise IoError {
  let objects : Array[Map[String, Unit]] = []
  let mut cursor = 0
  while cursor < text.length() {
    match text[cursor] {
      '{' => {
        objects.push(Map([]))
        cursor += 1
      }
      '}' => {
        objects.pop() |> ignore
        cursor += 1
      }
      '"' => {
        let start = cursor
        cursor += 1
        while text[cursor] != '"' {
          cursor += if text[cursor] == '\\' { 2 } else { 1 }
        }
        cursor += 1
        let end = cursor
        while cursor < text.length() {
          match text[cursor] {
            ' ' | '\t' | '\n' | '\r' => cursor += 1
            _ => break
          }
        }
        if cursor < text.length() && text[cursor] == ':' {
          // Parse the key with the same escape normalization as the document.
          let key = @json.parse(text[start:end]) catch {
            _ => raise InvalidData("invalid Schema property")
          }
          if key is String(name) && objects.last() is Some(keys) {
            if keys.contains(name) {
              raise InvalidData("duplicate Schema property: " + name)
            }
            keys[name] = ()
          }
        }
      }
      _ => cursor += 1
    }
  }
}
