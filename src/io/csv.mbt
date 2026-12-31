///|
priv enum Cell {
  Plain(String)
  Interval(String, String)
}

///|
fn decimal_lexeme(text : StringView) -> Bool {
  if text.is_empty() {
    return false
  }
  let mut start = 0
  if text[0] == '+' || text[0] == '-' {
    start = 1
  }
  let mut cursor = start
  while cursor < text.length() && text[cursor] >= '0' && text[cursor] <= '9' {
    cursor += 1
  }
  if cursor == start {
    return false
  }
  if cursor == text.length() {
    return true
  }
  if text[cursor] != '.' || cursor + 1 == text.length() {
    return false
  }
  text[cursor + 1:].all(ch => ch >= '0' && ch <= '9')
}

///|
fn read_interval(field : StringView, location : String) -> Cell raise IoError {
  guard field.strip_prefix("[") is Some(body) &&
    body.strip_suffix("]") is Some(body) &&
    body.split_once(",") is Some((left, right)) else {
    raise CsvSyntax("quoted field must be a numeric interval at " + location)
  }
  let right = right.trim_start(chars=" ")
  if !decimal_lexeme(left) || !decimal_lexeme(right) {
    raise CsvSyntax("malformed quoted numeric interval at " + location)
  }
  Interval(left.to_owned(), right.to_owned())
}

///|
fn read_row(
  line : StringView,
  line_no : Int32,
  intervals : Bool,
) -> Array[Cell] raise IoError {
  let cells = []
  let mut start = 0
  while true {
    let location = "line \{line_no}, column \{cells.length() + 1}"
    if start == line.length() {
      raise CsvSyntax("empty CSV field at " + location)
    }
    let mut end = start
    if line[start] == '"' {
      if !intervals {
        raise CsvSyntax("quoted field at " + location)
      }
      end += 1
      while end < line.length() && line[end] != '"' {
        end += 1
      }
      if end == line.length() {
        raise CsvSyntax("unclosed quote at " + location)
      }
      cells.push(read_interval(line[start + 1:end], location))
      end += 1
    } else {
      while end < line.length() && line[end] != ',' {
        end += 1
      }
      let field = line[start:end]
      if !plain_field(field) {
        raise CsvSyntax("empty or invalid CSV field at " + location)
      }
      cells.push(Plain(field.to_owned()))
    }
    if end == line.length() {
      return cells
    }
    if line[end] != ',' {
      raise CsvSyntax("expected comma after quoted field at " + location)
    }
    start = end + 1
  }
  cells
}

///|
fn read_csv(
  text : String,
  intervals : Bool,
) -> (Array[String], Array[Array[Cell]]) raise IoError {
  let lines = text.split("\n").collect()
  let count = if text.has_suffix("\n") {
    lines.length() - 1
  } else {
    lines.length()
  }
  if count < 2 {
    raise CsvSyntax("CSV must have a header and at least one data row")
  }
  let header = []
  let rows = []
  for i in 0..<count {
    let line = lines[i]
    let followed_by_lf = i < lines.length() - 1
    let view = if followed_by_lf {
      line.strip_suffix("\r").unwrap_or(line)
    } else {
      line
    }
    let cells = read_row(view, i + 1, intervals && i > 0)
    if i == 0 {
      for cell in cells {
        if cell is Plain(name) {
          header.push(name)
        }
      }
    } else {
      if cells.length() != header.length() {
        raise CsvSyntax("wrong column count at line \{i + 1}")
      }
      rows.push(cells)
    }
  }
  (header, rows)
}

///|
/// Parse an original (un-generalized) UTF-8 CSV table into a `RawTable`.
#warnings("-result_error_return")
pub fn parse_original_csv(text : String) -> Result[@model.RawTable, IoError] {
  Ok(read_original(text)) catch {
    error => Err(error)
  }
}

///|
fn read_original(text : String) -> @model.RawTable raise IoError {
  let (header, cells) = read_csv(text, false)
  let rows = []
  for row in cells {
    rows.push(
      row.map(cell => {
        guard cell is Plain(value) else {
          abort("raw CSV contains quoted interval")
        }
        value
      }),
    )
  }
  { header, rows, }
}

///|
fn fixed(
  text : String,
  decimals : Int32,
  location : String,
) -> Int64 raise IoError {
  match @model.parse_fixed(text, decimals) {
    Ok(value) => value
    Err(_) => raise InvalidData("invalid fixed-point value at " + location)
  }
}

///|
fn decode_cell(
  cell : Cell,
  role : @model.Role,
  location : String,
) -> @model.GenValue raise IoError {
  match (cell, role) {
    (Plain(value), _) if value == @model.suppression_marker => Suppressed
    (Interval(left, right), NumericQid(decimals)) => {
      let lo = fixed(left, decimals, location)
      let hi = fixed(right, decimals, location)
      if lo > hi {
        raise InvalidData("reversed numeric interval at " + location)
      }
      NumRange(lo, hi)
    }
    (Interval(_, _), _) =>
      raise CsvSyntax("quoted non-QID field at " + location)
    (Plain(value), NumericQid(decimals)) => {
      let point = fixed(value, decimals, location)
      NumRange(point, point)
    }
    (Plain(value), CategoricalQid(tree)) => {
      guard tree.node(value) is Some(node) else {
        raise InvalidData(
          "unknown hierarchy value at " + location + ": " + value,
        )
      }
      CatNode(node)
    }
    (Plain(value), OrderedNumeric(decimals)) => {
      fixed(value, decimals, location) |> ignore
      Raw(value)
    }
    (Plain(value), _) => Raw(value)
  }
}

///|
/// Decode a generalized or original CSV table against `schema` into a typed `GenTable`.
#warnings("-result_error_return")
pub fn decode_csv(
  text : String,
  schema : @model.Schema,
) -> Result[@model.GenTable, IoError] {
  Ok(read_generalized(text, schema)) catch {
    error => Err(error)
  }
}

///|
fn read_generalized(
  text : String,
  schema : @model.Schema,
) -> @model.GenTable raise IoError {
  let (header, cells) = read_csv(text, true)
  let roles = match schema.layout(header, allow_projected=true) {
    Ok(roles) => roles
    Err(InvalidInput(message) | Unsatisfiable(message)) =>
      raise InvalidData(message)
  }
  // Validate role-specific quote syntax throughout the file before decoding values.
  for i, row in cells {
    for col, cell in row {
      if cell is Interval(_, _) && !(roles[col] is NumericQid(_)) {
        raise CsvSyntax(
          "quoted non-QID field at line \{i + 2}, column \{header[col]}",
        )
      }
    }
  }
  let rows = []
  for i, row in cells {
    let values = []
    for col, cell in row {
      let location = "line \{i + 2}, column \{header[col]}"
      values.push(decode_cell(cell, roles[col], location))
    }
    rows.push(values)
  }
  { header, rows, }
}

///|
/// Encode a typed `GenTable` into canonical LF-terminated CSV.
#warnings("-result_error_return")
pub fn encode_csv(
  table : @model.GenTable,
  schema : @model.Schema,
) -> Result[String, IoError] {
  Ok(write_generalized(table, schema)) catch {
    error => Err(error)
  }
}

///|
fn write_generalized(
  table : @model.GenTable,
  schema : @model.Schema,
) -> String raise IoError {
  guard schema.layout(table.header, allow_projected=true) is Ok(roles) else {
    raise InvalidData("invalid table header")
  }
  if table.rows.is_empty() ||
    !table.header.iter().all(name => plain_field(name[:])) {
    raise InvalidData("empty table or invalid CSV header")
  }
  let output = StringBuilder()
  output.write_string(table.header.join(","))
  output.write_char('\n')
  for i, row in table.rows {
    if row.length() != roles.length() {
      raise InvalidData("wrong column count on row \{i + 1}")
    }
    for col, value in row {
      if col != 0 {
        output.write_char(',')
      }
      let field = match (value, roles[col]) {
        (Suppressed, _) => @model.suppression_marker
        (NumRange(lo, hi), NumericQid(decimals)) if lo <= hi => {
          let left = @model.format_fixed(lo, decimals)
          if lo == hi {
            left
          } else {
            let right = @model.format_fixed(hi, decimals)
            "\"[\{left},\{right}]\""
          }
        }
        (CatNode(node), CategoricalQid(tree)) => {
          guard tree.name(node) is Some(label) && plain_field(label[:]) else {
            raise InvalidData("invalid categorical QID on row \{i + 1}")
          }
          label
        }
        (Raw(text), DirectId | CategoricalSensitive | OrderedNumeric(_) | Ignore
        ) if plain_field(text[:]) && text != @model.suppression_marker => text
        _ => raise InvalidData("invalid CSV cell on row \{i + 1}")
      }
      output.write_string(field)
    }
    output.write_char('\n')
  }
  output.to_string()
}
