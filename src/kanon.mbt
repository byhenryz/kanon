///|
/// Return the `kanon` library version string.
pub fn version() -> String {
  "0.1.1"
}

///|
/// Construct a `PrivacyTarget` with required `k` and optional `distinct_l`,
/// `entropy_l`, `t_closeness`, and `max_suppression` bounds.
pub fn privacy_target(
  k : Int32,
  distinct_l~ : Int32? = None,
  entropy_l~ : Double? = None,
  t_closeness~ : Double? = None,
  max_suppression~ : Int32 = 0,
) -> @model.PrivacyTarget {
  @model.PrivacyTarget::new(
    k,
    distinct_l~,
    entropy_l~,
    t_closeness~,
    max_suppression~,
  )
}

///|
/// Parse a JSON schema string declaring column names, roles, decimal places,
/// and categorical generalization hierarchies.
#warnings("-result_error_return")
pub fn parse_schema(text : String) -> Result[@model.Schema, @io.IoError] {
  @io.parse_schema(text)
}

///|
/// Parse an original (un-generalized) CSV table into a `RawTable`.
#warnings("-result_error_return")
pub fn parse_original_csv(
  text : String,
) -> Result[@model.RawTable, @io.IoError] {
  @io.parse_original_csv(text)
}

///|
/// Decode a generalized or original CSV table against a validated `Schema`.
#warnings("-result_error_return")
pub fn decode_csv(
  text : String,
  schema : @model.Schema,
) -> Result[@model.GenTable, @io.IoError] {
  @io.decode_csv(text, schema)
}

///|
/// Encode a generalized table back into canonical LF-terminated CSV.
#warnings("-result_error_return")
pub fn encode_csv(
  table : @model.GenTable,
  schema : @model.Schema,
) -> Result[String, @io.IoError] {
  @io.encode_csv(table, schema)
}

///|
/// Audit a typed table against a `Schema` and `PrivacyTarget`, computing exact
/// k-anonymity, distinct/entropy l-diversity, EMD t-closeness, DM, and violations.
pub fn audit(
  table : @model.GenTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
) -> Result[@audit.AuditReport, @model.KanonError] {
  @audit.audit(table, schema, target)
}

///|
/// Run deterministic Strict or Relaxed Mondrian generalization with optional
/// maximum-bucket suppression, and verify the released table independently.
///
/// # Example
/// ```mbt check
/// test {
///   let schema_json =
///     #|{"columns":[
///     #|  {"name":"id","role":"direct_id"},
///     #|  {"name":"age","role":"numeric_qid","decimals":0},
///     #|  {"name":"diagnosis","role":"categorical_sensitive"}
///     #|]}
///   let csv =
///     #|id,age,diagnosis
///     #|1,21,flu
///     #|2,22,cold
///     #|3,41,flu
///     #|4,45,cold
///     #|
///   let schema = @kanon.parse_schema(schema_json).unwrap()
///   let original = @kanon.parse_original_csv(csv).unwrap()
///   let target = @kanon.privacy_target(2, distinct_l=Some(2))
///   let released = @kanon.anonymize(original, schema, target, mode=Relaxed).unwrap()
///   inspect(released.report.compliant, content="true")
///   assert_eq(released.report.actual_k, Some(2))
///   assert_eq(released.report.actual_distinct_l, Some(2))
///   let out_csv = @kanon.encode_csv(released.table, schema).unwrap()
///   let candidate = @kanon.decode_csv(out_csv, schema).unwrap()
///   let verified = @kanon.verify(original, candidate, schema, target).unwrap()
///   inspect(verified.dm, content="8")
/// }
/// ```
pub fn anonymize(
  table : @model.RawTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
  mode~ : @mondrian.PartitionMode = Strict,
) -> Result[@mondrian.AnonymizeResult, @model.KanonError] {
  @mondrian.anonymize(table, schema, target, mode)
}

///|
/// Independently verify a candidate generalized table against the original
/// table, schema, and privacy target (recomputing all metrics and NCP/DM).
pub fn verify(
  original : @model.RawTable,
  candidate : @model.GenTable,
  schema : @model.Schema,
  target : @model.PrivacyTarget,
) -> Result[@audit.AuditReport, @mondrian.VerifyError] {
  @mondrian.verify(original, candidate, schema, target)
}

///|
/// Render an `AuditReport` as canonical text or JSON.
pub fn format_report(
  report : @audit.AuditReport,
  json~ : Bool = false,
) -> String {
  @io.format_report(report, json~)
}

///|
/// Convert an `AuditReport` into a structured `Json` value.
pub fn report_json(report : @audit.AuditReport) -> Json {
  @io.report_json(report)
}

///|
/// End-to-end CSV anonymization helper: parse schema & CSV, run Strict or
/// Relaxed Mondrian, encode canonical CSV, and return `(csv, report)`.
///
/// # Example
/// ```mbt check
/// test {
///   let schema = "{\"columns\":[{\"name\":\"age\",\"role\":\"numeric_qid\",\"decimals\":0}]}"
///   let csv = "age\n21\n22\n"
///   let target = @kanon.privacy_target(2)
///   let (out_csv, report) = @kanon.anonymize_csv(csv, schema, target).unwrap()
///   inspect(report.compliant, content="true")
///   let verified = @kanon.verify_csv(csv, out_csv, schema, target).unwrap()
///   inspect(verified.dm, content="4")
/// }
/// ```
pub fn anonymize_csv(
  input_csv : String,
  schema_json : String,
  target : @model.PrivacyTarget,
  relaxed~ : Bool = false,
) -> Result[(String, @audit.AuditReport), String] {
  let schema = match @io.parse_schema(schema_json) {
    Ok(s) => s
    Err(e) => return Err(e.message())
  }
  let original = match @io.parse_original_csv(input_csv) {
    Ok(t) => t
    Err(e) => return Err(e.message())
  }
  let mode : @mondrian.PartitionMode = if relaxed { Relaxed } else { Strict }
  let result = match @mondrian.anonymize(original, schema, target, mode) {
    Ok(r) => r
    Err(InvalidInput(msg) | Unsatisfiable(msg)) => return Err(msg)
  }
  match @io.encode_csv(result.table, schema) {
    Ok(csv) => Ok((csv, result.report))
    Err(e) => Err(e.message())
  }
}

///|
/// End-to-end independent CSV verification against the original CSV and schema.
pub fn verify_csv(
  original_csv : String,
  candidate_csv : String,
  schema_json : String,
  target : @model.PrivacyTarget,
) -> Result[@audit.AuditReport, String] {
  let schema = match @io.parse_schema(schema_json) {
    Ok(s) => s
    Err(e) => return Err(e.message())
  }
  let original = match @io.parse_original_csv(original_csv) {
    Ok(t) => t
    Err(e) => return Err(e.message())
  }
  let candidate = match @io.decode_csv(candidate_csv, schema) {
    Ok(t) => t
    Err(e) => return Err(e.message())
  }
  match @mondrian.verify(original, candidate, schema, target) {
    Ok(report) => Ok(report)
    Err(BadOriginal(InvalidInput(msg) | Unsatisfiable(msg))) => Err(msg)
    Err(InvalidCandidate(msg)) => Err(msg)
    Err(PrivacyFailure(_)) => Err("candidate failed privacy target")
  }
}
