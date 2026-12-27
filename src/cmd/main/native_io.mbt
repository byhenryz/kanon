///|
#borrow(path, ok)
extern "c" fn read_ffi(path : Bytes, ok : @ref.Ref[Int32]) -> Bytes = "kanon_read_file"

///|
#borrow(path, original, schema)
extern "c" fn check_ffi(
  path : Bytes,
  original : Bytes,
  schema : Bytes,
) -> Int32 = "kanon_check_destination"

///|
#borrow(path, original, schema, data, report)
extern "c" fn publish_ffi(
  path : Bytes,
  original : Bytes,
  schema : Bytes,
  data : Bytes,
  report : Bytes,
) -> Int32 = "kanon_publish"

///|
#borrow(data)
extern "c" fn console_ffi(data : Bytes, stderr : Int32) -> Int32 = "kanon_console"

///|
extern "c" fn exit_process(code : Int32) -> Unit = "kanon_exit"

///|
fn read_text(path : String) -> String raise CliFailure {
  let ok = @ref.Ref(0)
  let data = read_ffi(@utf8.encode(path), ok)
  if ok.val == 0 {
    raise InputError("cannot read file: " + path)
  }
  @utf8.decode(data) catch {
    _ => raise InputError("file is not valid UTF-8: " + path)
  }
}

///|
fn check_destination(
  path : String,
  original : String,
  schema : String,
) -> Unit raise CliFailure {
  let status = check_ffi(
    @utf8.encode(path),
    @utf8.encode(original),
    @utf8.encode(schema),
  )
  check_output_status(status, path)
}

///|
fn publish(
  path : String,
  original : String,
  schema : String,
  text : String,
  report : String,
) -> Unit raise CliFailure {
  let status = publish_ffi(
    @utf8.encode(path),
    @utf8.encode(original),
    @utf8.encode(schema),
    @utf8.encode(text),
    @utf8.encode(report),
  )
  check_output_status(status, path)
}

///|
fn check_output_status(status : Int32, path : String) -> Unit raise CliFailure {
  if status == -2 {
    raise InputError("cannot write report to stdout")
  }
  if status < 0 {
    raise InputError("--out aliases the original CSV or Schema: " + path)
  }
  if status == 0 {
    raise InputError("cannot publish to: " + path)
  }
}

///|
fn write_console(text : String, stderr~ : Bool = false) -> Bool {
  console_ffi(@utf8.encode(text), if stderr { 1 } else { 0 }) != 0
}
