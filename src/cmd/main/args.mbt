///|
let usage : String =
  #|kanon audit <input.csv> --schema <schema.json> --k N [options]
  #|kanon anonymize <input.csv> --schema <schema.json> --k N --out <output.csv> [--relaxed] [options]
  #|kanon verify <original.csv> <candidate.csv> --schema <schema.json> --k N [options]
  #|
  #|Options: --distinct-l N  --entropy-l X  --t-closeness X  --max-suppression N  --json
  #|

///|
priv enum Operation {
  Audit
  Anonymize(String, @mondrian.PartitionMode)
  Verify(String)
}

///|
priv struct Command {
  operation : Operation
  input : String
  schema_path : String
  target : @model.PrivacyTarget
  json : Bool
}

///|
priv suberror CliFailure {
  InputError(String)
  Rejected(String)
}

///|
fn parse_cli(args : Array[String]) -> Command raise CliFailure {
  let positions = []
  let options : Map[String, String] = Map([])
  let mut index = 2
  let mut positional_only = false
  while index < args.length() {
    let name = args[index]
    index += 1
    if !positional_only && name == "--" {
      positional_only = true
    } else if !positional_only && name.has_prefix("-") {
      if options.contains(name) {
        raise InputError("duplicate option " + name)
      }
      match name {
        "--json" | "--relaxed" => options[name] = ""
        "--schema"
        | "--out"
        | "--k"
        | "--distinct-l"
        | "--entropy-l"
        | "--t-closeness"
        | "--max-suppression" => {
          guard args.get(index) is Some(value) &&
            !value.is_empty() &&
            !value.has_prefix("--") else {
            raise InputError("missing value for " + name)
          }
          options[name] = value
          index += 1
        }
        _ => raise InputError("unknown option " + name)
      }
    } else {
      positions.push(name)
    }
  }
  let verb = args[1]
  if verb != "anonymize" &&
    (options.contains("--out") || options.contains("--relaxed")) {
    raise InputError("--out and --relaxed apply to anonymize")
  }
  let operation = match verb {
    "audit" if positions.length() == 1 => Audit
    "anonymize" if positions.length() == 1 => {
      guard options.get("--out") is Some(path) else {
        raise InputError("anonymize requires --out")
      }
      Anonymize(
        path,
        if options.contains("--relaxed") {
          Relaxed
        } else {
          Strict
        },
      )
    }
    "verify" if positions.length() == 2 => Verify(positions[1])
    "audit" | "anonymize" | "verify" =>
      raise InputError("incorrect number of CSV paths")
    _ => raise InputError("unknown command " + verb)
  }
  guard options.get("--schema") is Some(schema_path) else {
    raise InputError("--schema is required")
  }
  guard integer_option(options, "--k") is Some(k) else {
    raise InputError("--k is required")
  }
  let target = @model.PrivacyTarget::new(
    k,
    distinct_l=integer_option(options, "--distinct-l"),
    entropy_l=real_option(options, "--entropy-l"),
    t_closeness=real_option(options, "--t-closeness"),
    max_suppression=integer_option(options, "--max-suppression").unwrap_or(0),
  )
  {
    operation,
    input: positions[0],
    schema_path,
    target,
    json: options.contains("--json"),
  }
}

///|
fn integer_option(
  options : Map[String, String],
  name : String,
) -> Int32? raise CliFailure {
  guard options.get(name) is Some(value) else { return None }
  guard @model.parse_fixed(value, 0) is Ok(n) && n >= 0L && n <= 2147483647L else {
    raise InputError("expected a nonnegative 32-bit integer for " + name)
  }
  Some(n.to_int())
}

///|
fn real_option(
  options : Map[String, String],
  name : String,
) -> Double? raise CliFailure {
  guard options.get(name) is Some(value) else { return None }
  let number = @string.parse_double(value[:]) catch {
    _ => raise InputError("expected a real number for " + name)
  }
  Some(number)
}
