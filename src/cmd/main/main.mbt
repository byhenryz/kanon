///|
fn main {
  let args = @env.args()
  let code = run(args) catch {
    InputError(message) => {
      write_console("error: " + message + "\n", stderr=true) |> ignore
      2
    }
    Rejected(message) =>
      if write_console("rejected: " + message + "\n", stderr=true) {
        1
      } else {
        2
      }
  }
  if code != 0 {
    exit_process(code)
  }
}

///|
fn run(args : Array[String]) -> Int32 raise CliFailure {
  if args.length() == 2 && (args[1] == "--help" || args[1] == "-h") {
    emit(usage)
    return 0
  }
  if args.length() == 2 && (args[1] == "--version" || args[1] == "-V") {
    emit("kanon 0.1.0\n")
    return 0
  }
  if args.length() < 2 {
    raise InputError("a command is required\n" + usage)
  }
  let cmd = parse_cli(args)
  let schema = match @io.parse_schema(read_text(cmd.schema_path)) {
    Ok(schema) => schema
    Err(error) => raise InputError(error.message())
  }
  if cmd.target.validate(schema) is Err(error) {
    raise InputError(model_message(error))
  }
  match cmd.operation {
    Audit => {
      let table = decode_table(cmd.input, schema, candidate=false)
      match @audit.audit(table, schema, cmd.target) {
        Ok(report) => emit_report(report, cmd.json)
        Err(error) => raise InputError(model_message(error))
      }
    }
    Verify(path) => {
      let original = decode_original(cmd.input)
      if @model.encode_original(original, schema) is Err(error) {
        raise InputError(model_message(error))
      }
      let candidate = decode_table(path, schema, candidate=true)
      match @mondrian.verify(original, candidate, schema, cmd.target) {
        Ok(report) | Err(PrivacyFailure(report)) =>
          emit_report(report, cmd.json)
        Err(InvalidCandidate(message)) => raise Rejected(message)
        Err(BadOriginal(error)) => raise InputError(model_message(error))
      }
    }
    Anonymize(path, mode) => {
      check_destination(path, cmd.input, cmd.schema_path)
      let original = decode_original(cmd.input)
      let result = match
        @mondrian.anonymize(original, schema, cmd.target, mode) {
        Ok(result) => result
        Err(Unsatisfiable(message)) => raise Rejected(message)
        Err(error) => raise InputError(model_message(error))
      }
      let csv = match @io.encode_csv(result.table, schema) {
        Ok(csv) => csv
        Err(error) => raise InputError(error.message())
      }
      let report = @io.format_report(result.report, json=cmd.json)
      publish(path, cmd.input, cmd.schema_path, csv, report)
      0
    }
  }
}

///|
fn decode_original(path : String) -> @model.RawTable raise CliFailure {
  match @io.parse_original_csv(read_text(path)) {
    Ok(table) => table
    Err(error) => raise InputError(error.message())
  }
}

///|
fn decode_table(
  path : String,
  schema : @model.Schema,
  candidate~ : Bool,
) -> @model.GenTable raise CliFailure {
  match @io.decode_csv(read_text(path), schema) {
    Ok(table) => table
    Err(InvalidData(message)) if candidate => raise Rejected(message)
    Err(error) => raise InputError(error.message())
  }
}

///|
fn model_message(error : @model.KanonError) -> String {
  match error {
    InvalidInput(message) | Unsatisfiable(message) => message
  }
}

///|
fn emit_report(
  report : @audit.AuditReport,
  json : Bool,
) -> Int32 raise CliFailure {
  emit(@io.format_report(report, json~))
  if report.compliant {
    0
  } else {
    1
  }
}

///|
fn emit(text : String) -> Unit raise CliFailure {
  if !write_console(text) {
    raise InputError("cannot write report to stdout")
  }
}
