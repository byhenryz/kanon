///|
fn constraint_name(value : @audit.Constraint) -> String {
  match value {
    K => "k"
    DistinctL => "distinct_l"
    EntropyL => "entropy_l"
    TCloseness => "t_closeness"
  }
}

///|
fn int_json(n : Int32) -> Json {
  Json::number(n.to_double(), repr=n.to_string())
}

///|
/// Serialize an `AuditReport` into a deterministic `Json` object.
pub fn report_json(report : @audit.AuditReport) -> Json {
  let violations = report.violations.map(violation => {
    let constraints = violation.constraints.map(value => {
      Json::string(constraint_name(value))
    })
    Json::object({
      "key": Json::array(violation.key.map(Json::string)),
      "rows": Json::array(violation.rows.map(int_json)),
      "constraints": Json::array(constraints),
    })
  })
  {
    "compliant": Json::boolean(report.compliant),
    "actual_k": report.actual_k.map(int_json).unwrap_or(Json::null()),
    "actual_distinct_l": report.actual_distinct_l
    .map(int_json)
    .unwrap_or(Json::null()),
    "actual_entropy_l": report.actual_entropy_l
    .map(n => Json::number(n))
    .unwrap_or(Json::null()),
    "actual_t_closeness": report.actual_t_closeness
    .map(n => Json::number(n))
    .unwrap_or(Json::null()),
    "suppressed": int_json(report.suppressed),
    "over_budget": Json::boolean(report.over_budget),
    "no_retained": Json::boolean(report.no_retained),
    "ncp": report.ncp.map(n => Json::number(n)).unwrap_or(Json::null()),
    "dm": Json::number(report.dm.to_double(), repr=report.dm.to_string()),
    "violations": Json::array(violations),
  }
}

///|
/// Render an `AuditReport` as canonical text (`json=false`) or JSON (`json=true`).
pub fn format_report(
  report : @audit.AuditReport,
  json~ : Bool = false,
) -> String {
  let data = report_json(report)
  if json {
    return data.stringify() + "\n"
  }
  let lines = []
  guard data is Object(fields) else {
    abort("audit report must be a JSON object")
  }
  for name, value in fields {
    if name == "violations" && value is Array(violations) {
      for violation in violations {
        lines.push("violation " + violation.stringify())
      }
    } else {
      lines.push(name + "=" + value.stringify())
    }
  }
  lines.join("\n") + "\n"
}
