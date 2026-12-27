///|
test "R1 pinpoints both medical table violations in canonical row order" {
  let gender = @model.Hierarchy::new([
    ("*", None),
    ("F", Some("*")),
    ("M", Some("*")),
  ]).unwrap()
  let schema = @model.Schema::new([
    ("age", NumericQid(0)),
    ("zip", NumericQid(0)),
    ("gender", CategoricalQid(gender)),
    ("illness", CategoricalSensitive),
  ]).unwrap()
  let raw : @model.RawTable = {
    header: ["age", "zip", "gender", "illness"],
    rows: [
      ["40", "520", "M", "B"],
      ["31", "510", "F", "A"],
      ["024", "500", "F", "C"],
      ["40", "520", "M", "A"],
      ["031", "510", "F", "A"],
      ["40", "520", "M", "A"],
    ],
  }
  let report = @audit.audit(
    @model.encode_original(raw, schema).unwrap(),
    schema,
    @model.PrivacyTarget::new(2, distinct_l=Some(2)),
  ).unwrap()
  assert_false(report.compliant)
  assert_eq(report.actual_k, Some(1))
  assert_eq(report.actual_distinct_l, Some(1))
  assert_eq(report.ncp, None)
  assert_eq(report.dm, 14L)
  assert_eq(report.violations.length(), 2)
  assert_eq(report.violations[0].key, ["24", "500", "F"])
  assert_eq(report.violations[0].rows, [3])
  assert_eq(report.violations[0].constraints, [K, DistinctL])
  assert_eq(report.violations[1].key, ["31", "510", "F"])
  assert_eq(report.violations[1].rows, [2, 5])
  assert_eq(report.violations[1].constraints, [DistinctL])
}

///|
test "R3 classification and rank EMD and tolerance match analytic values" {
  for
    entry in [
      (@model.CategoricalSensitive, 2.0 / 3.0),
      (@model.OrderedNumeric(0), 0.5),
    ] {
    let (role, distance) = entry
    let schema = @model.Schema::new([("q", NumericQid(0)), ("s", role)]).unwrap()
    let table = @model.encode_original(
      { header: ["q", "s"], rows: [["0", "0"], ["1", "1"], ["2", "100"]], },
      schema,
    ).unwrap()
    for offset in [0.0, -0.5e-12, -2.0e-12] {
      let report = @audit.audit(
        table,
        schema,
        @model.PrivacyTarget::new(1, t_closeness=Some(distance + offset)),
      ).unwrap()
      assert_true(
        (report.actual_t_closeness.unwrap() - distance).abs() < 1.0e-12,
      )
      assert_eq(report.compliant, offset >= -1.0e-12)
    }
    let one = @model.encode_original(
      { header: ["q", "s"], rows: [["0", "0"]], },
      schema,
    ).unwrap()
    let report = @audit.audit(
      one,
      schema,
      @model.PrivacyTarget::new(1, t_closeness=Some(0.0)),
    ).unwrap()
    assert_eq(report.actual_t_closeness, Some(0.0))
  }
}

///|
test "R3 entropy, equal distributions and suppression use the retained reference" {
  let schema = @model.Schema::new([
    ("q", NumericQid(0)),
    ("s", CategoricalSensitive),
    ("note", Ignore),
  ]).unwrap()
  let table : @model.GenTable = {
    header: ["q", "s", "note"],
    rows: [
      [NumRange(0L, 0L), Raw("A"), Raw("x")],
      [NumRange(0L, 0L), Raw("B"), Raw("x")],
      [NumRange(1L, 1L), Raw("A"), Raw("x")],
      [NumRange(1L, 1L), Raw("B"), Raw("x")],
      [Suppressed, Suppressed, Suppressed],
    ],
  }
  let report = @audit.audit(
    table,
    schema,
    @model.PrivacyTarget::new(
      2,
      entropy_l=Some(2.0),
      t_closeness=Some(0.0),
      max_suppression=1,
    ),
  ).unwrap()
  assert_true(report.compliant)
  assert_true((report.actual_entropy_l.unwrap() - 2.0).abs() < 1.0e-12)
  assert_eq(report.actual_t_closeness, Some(0.0))
  assert_eq(report.dm, 13L)
  let over = @audit.audit(table, schema, @model.PrivacyTarget::new(1)).unwrap()
  assert_true(over.over_budget)
  assert_false(over.compliant)
  let all = @audit.audit(
    { header: table.header, rows: [[Suppressed, Suppressed, Suppressed]], },
    schema,
    @model.PrivacyTarget::new(1, max_suppression=1),
  ).unwrap()
  assert_true(all.no_retained)
  assert_false(all.compliant)
  assert_eq(
    (
      all.actual_k,
      all.actual_distinct_l,
      all.actual_entropy_l,
      all.actual_t_closeness,
    ),
    (None, None, None, None),
  )
  let partial : @model.GenTable = {
    header: table.header,
    rows: [[Suppressed, Suppressed, Raw("x")]],
  }
  guard @audit.audit(partial, schema, @model.PrivacyTarget::new(1)) is Err(_) else {
    fail("accepted partial suppression")
  }
}

///|
test "R3 entropy-space tolerance and R4 invalid encodings" {
  let schema = @model.Schema::new([
    ("q", NumericQid(0)),
    ("s", OrderedNumeric(0)),
  ]).unwrap()
  let raw : @model.RawTable = {
    header: ["q", "s"],
    rows: [["0", "001"], ["0", "+1"], ["0", "2"]],
  }
  let table = @model.encode_original(raw, schema).unwrap()
  let h = -2.0 / 3.0 * @math.ln(2.0 / 3.0) - 1.0 / 3.0 * @math.ln(1.0 / 3.0)
  for offset in [0.0, 0.5e-12, 2.0e-12] {
    let report = @audit.audit(
      table,
      schema,
      @model.PrivacyTarget::new(3, entropy_l=Some(@math.exp(h + offset))),
    ).unwrap()
    assert_eq(report.actual_distinct_l, Some(2))
    assert_true(
      (report.actual_entropy_l.unwrap() - @math.exp(h)).abs() < 1.0e-12,
    )
    assert_eq(report.compliant, offset <= 1.0e-12)
  }
  for
    cells in [
      [@model.NumRange(2L, 1L), Raw("1")],
      [NumRange(1L, 1L), Raw("1.0")],
      [NumRange(1L, 1L), Raw("__SUPPRESSED__")],
    ] {
    guard @audit.audit(
        { header: table.header, rows: [cells], },
        schema,
        @model.PrivacyTarget::new(1),
      )
      is Err(_) else {
      fail("invalid cells accepted")
    }
  }
  let no_sensitive = @model.Schema::new([("q", NumericQid(0))]).unwrap()
  let clean = @audit.audit(
    { header: ["q"], rows: [[NumRange(0L, 0L)]], },
    no_sensitive,
    @model.PrivacyTarget::new(1),
  ).unwrap()
  assert_eq(clean.actual_k, Some(1))
  assert_eq(
    (clean.actual_distinct_l, clean.actual_entropy_l, clean.actual_t_closeness),
    (None, None, None),
  )
}

///|
test "R2 loss handles full signed range and suppressed rows" {
  let tree = @model.Hierarchy::new([
    ("*", None),
    ("a", Some("*")),
    ("b", Some("*")),
  ]).unwrap()
  let schema = @model.Schema::new([
    ("q", NumericQid(0)),
    ("c", CategoricalQid(tree)),
  ]).unwrap()
  let roles = schema.layout(["q", "c"]).unwrap()
  let lo = -9223372036854775807L - 1L
  let hi = 9223372036854775807L
  let original : @model.GenTable = {
    header: ["q", "c"],
    rows: [[NumRange(lo, lo), CatNode(1)], [NumRange(hi, hi), CatNode(2)]],
  }
  let candidate : @model.GenTable = {
    header: original.header,
    rows: [[NumRange(lo, 0L), CatNode(0)], [Suppressed, Suppressed]],
  }
  let domains = @audit.numeric_domains(original, roles)
  assert_true((@audit.ncp(candidate, roles, domains) - 0.875).abs() < 1.0e-12)
}

///|
test "Audit of a projected table with no sensitive column reports absent metrics" {
  let schema = @model.Schema::new([
    ("编号", DirectId),
    ("年龄", NumericQid(0)),
    ("备注", Ignore),
  ]).unwrap()
  let table : @model.GenTable = {
    header: ["年龄", "备注"],
    rows: [
      [NumRange(20L, 21L), Raw("甲")],
      [NumRange(20L, 21L), Raw("乙")],
      [NumRange(40L, 41L), Raw("丙")],
      [NumRange(40L, 41L), Raw("丁")],
    ],
  }
  let target = @model.PrivacyTarget::new(2)
  let report = @audit.audit(table, schema, target).unwrap()
  assert_true(report.compliant)
  assert_eq(report.actual_k, Some(2))
  assert_eq(report.dm, 8L)
  assert_eq(report.violations.length(), 0)
  assert_eq(report.actual_distinct_l, None)
  assert_eq(report.actual_entropy_l, None)
  assert_eq(report.actual_t_closeness, None)
  assert_eq(report.ncp, None)
  assert_true(
    @audit.audit(
      table,
      schema,
      @model.PrivacyTarget::new(2, distinct_l=Some(1)),
    )
    is Err(InvalidInput(_)),
  )
}
