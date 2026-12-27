///|
fn hierarchy() -> @model.Hierarchy {
  @model.Hierarchy::new([
    ("*", None),
    ("east", Some("*")),
    ("west", Some("*")),
    ("a", Some("east")),
    ("b", Some("east")),
    ("c", Some("west")),
    ("d", Some("west")),
  ]).unwrap()
}

///|
fn mixed_schema(
  tree : @model.Hierarchy,
  sensitive : @model.Role,
) -> @model.Schema {
  @model.Schema::new([
    ("id", DirectId),
    ("q", NumericQid(0)),
    ("cat", CategoricalQid(tree)),
    ("s", sensitive),
    ("note", Ignore),
  ]).unwrap()
}

///|
test "R2 mixed hierarchies and midpoint ties produce canonical per-mode bytes" {
  let tree = hierarchy()
  let schema = mixed_schema(tree, CategoricalSensitive)
  let header = ["id", "q", "cat", "s", "note"]
  let target = @model.PrivacyTarget::new(3, distinct_l=Some(2))
  let mixed : @model.RawTable = {
    header,
    rows: [
      ["1", "0", "a", "A", "r1"],
      ["2", "0", "c", "A", "r2"],
      ["3", "1", "b", "A", "r3"],
      ["4", "1", "d", "B", "r4"],
      ["5", "2", "east", "B", "r5"],
      ["6", "3", "west", "B", "r6"],
    ],
  }
  let ties : @model.RawTable = {
    header,
    rows: [
      ["1", "0", "a", "A", "r1"],
      ["2", "1", "a", "B", "r2"],
      ["3", "1", "a", "A", "r3"],
      ["4", "1", "a", "B", "r4"],
      ["5", "1", "a", "A", "r5"],
      ["6", "2", "a", "B", "r6"],
    ],
  }
  for mode in [@mondrian.Strict, @mondrian.Relaxed] {
    let result = @mondrian.anonymize(mixed, schema, target, mode).unwrap()
    let csv = @io.encode_csv(result.table, schema).unwrap()
    let expected = "q,cat,s,note\n\"[0,2]\",east,A,r1\n\"[0,3]\",west,A,r2\n\"[0,2]\",east,A,r3\n\"[0,3]\",west,B,r4\n\"[0,2]\",east,B,r5\n\"[0,3]\",west,B,r6\n"
    assert_eq(@utf8.encode(csv), @utf8.encode(expected))
    let decoded = @io.decode_csv(csv, schema).unwrap()
    let checked = @mondrian.verify(mixed, decoded, schema, target).unwrap()
    assert_true((checked.ncp.unwrap() - 7.0 / 12.0).abs() < 1.0e-12)
    assert_eq(checked.dm, 18L)
    let result = @mondrian.anonymize(ties, schema, target, mode).unwrap()
    let csv = @io.encode_csv(result.table, schema).unwrap()
    let decoded = @io.decode_csv(csv, schema).unwrap()
    let checked = @mondrian.verify(ties, decoded, schema, target).unwrap()
    let strict = mode is Strict
    let left = if strict { "\"[0,2]\"" } else { "\"[0,1]\"" }
    let right = if strict { left } else { "\"[1,2]\"" }
    let expected = "q,cat,s,note\n\{left},a,A,r1\n\{left},a,B,r2\n\{left},a,A,r3\n\{right},a,B,r4\n\{right},a,A,r5\n\{right},a,B,r6\n"
    assert_eq(@utf8.encode(csv), @utf8.encode(expected))
    assert_true(
      (checked.ncp.unwrap() - (if strict { 0.5 } else { 0.25 })).abs() < 1.0e-12,
    )
    assert_eq(checked.dm, if strict { 36L } else { 18L })
  }
}

///|
test "R3 t zero blocks numeric cuts and size or entropy can be unsatisfiable" {
  let schema = @model.Schema::new([
    ("q", NumericQid(0)),
    ("s", OrderedNumeric(0)),
  ]).unwrap()
  let table : @model.RawTable = {
    header: ["q", "s"],
    rows: [["0", "0"], ["0", "0"], ["1", "100"], ["1", "100"]],
  }
  let permissive = @mondrian.anonymize(
    table,
    schema,
    @model.PrivacyTarget::new(2),
    Strict,
  ).unwrap()
  assert_eq(permissive.report.dm, 8L)
  let target = @model.PrivacyTarget::new(2, t_closeness=Some(0.0))
  let result = @mondrian.anonymize(table, schema, target, Strict).unwrap()
  assert_eq(result.report.dm, 16L)
  assert_eq(result.report.actual_t_closeness, Some(0.0))
  for
    impossible in [
      @model.PrivacyTarget::new(5, max_suppression=4),
      @model.PrivacyTarget::new(2, entropy_l=Some(2.1), max_suppression=2),
    ] {
    guard @mondrian.anonymize(table, schema, impossible, Strict)
      is Err(Unsatisfiable(_)) else {
      fail("infeasible target was accepted")
    }
  }
}

///|
test "R4 entropy suppression masks every retained field, preserves root and keeps the earliest budget" {
  let tree = hierarchy()
  let schema = mixed_schema(tree, CategoricalSensitive)
  let original : @model.RawTable = {
    header: ["id", "q", "cat", "s", "note"],
    rows: [
      ["1", "8", "*", "A", "n1"],
      ["2", "8", "*", "A", "n2"],
      ["3", "8", "*", "A", "n3"],
      ["4", "8", "*", "B", "n4"],
    ],
  }
  let zero = @model.PrivacyTarget::new(3, entropy_l=Some(1.85))
  guard @mondrian.anonymize(original, schema, zero, Strict)
    is Err(Unsatisfiable(_)) else {
    fail("zero budget accepted")
  }
  let one = @model.PrivacyTarget::new(
    3,
    entropy_l=Some(1.85),
    max_suppression=1,
  )
  let result = @mondrian.anonymize(original, schema, one, Strict).unwrap()
  assert_eq(result.table.rows[0], [
    Suppressed,
    Suppressed,
    Suppressed,
    Suppressed,
  ])
  assert_eq(result.table.rows[1], [
    NumRange(8L, 8L),
    CatNode(tree.root()),
    Raw("A"),
    Raw("n2"),
  ])
  assert_eq(result.report.suppressed, 1)
  assert_eq(result.report.dm, 13L)
  assert_eq(result.report.ncp, Some(0.625))
  assert_true(
    @mondrian.verify(original, result.table, schema, one).unwrap().compliant,
  )
  guard @mondrian.verify(original, result.table, schema, zero)
    is Err(PrivacyFailure(_)) else {
    fail("over-budget output verified")
  }
}

///|
test "R4 independent verifier rejects schema, row, domain and privacy tampering" {
  let tree = hierarchy()
  let schema = mixed_schema(tree, OrderedNumeric(0))
  let original : @model.RawTable = {
    header: ["cat", "id", "q", "s", "note"],
    rows: [["a", "1", "0", "001", "r1"], ["b", "2", "2", "2", "r2"]],
  }
  let target = @model.PrivacyTarget::new(
    2,
    distinct_l=Some(2),
    max_suppression=2,
  )
  let valid = @mondrian.anonymize(original, schema, target, Strict).unwrap().table
  for
    candidate in [
      @model.GenTable::{ header: valid.header, rows: [valid.rows[0]], },
      { header: ["q", "cat", "s", "note"], rows: valid.rows, },
      { header: ["cat", "q", "s", "id"], rows: valid.rows, },
    ] {
    guard @mondrian.verify(original, candidate, schema, target)
      is Err(InvalidCandidate(_)) else {
      fail("bad layout verified")
    }
  }
  for
    cell in [
      (2, @model.Raw("1")),
      (3, @model.Raw("new")),
      (1, @model.NumRange(-1L, 2L)),
      (1, @model.NumRange(2L, 0L)),
      (1, @model.NumRange(1L, 2L)),
      (1, @model.NumRange(0L, 3L)),
      (0, @model.CatNode(tree.node("west").unwrap())),
      (0, @model.CatNode(-1)),
      (0, @model.Suppressed),
    ] {
    let (col, value) = cell
    let row = valid.rows[0].copy()
    row[col] = value
    let candidate : @model.GenTable = {
      header: valid.header,
      rows: [row, valid.rows[1]],
    }
    guard @mondrian.verify(original, candidate, schema, target)
      is Err(InvalidCandidate(_)) else {
      fail("tampering verified")
    }
  }
  let root : @model.GenTable = {
    header: valid.header,
    rows: valid.rows.map(row => [CatNode(tree.root()), row[1], row[2], row[3]]),
  }
  assert_true(
    @mondrian.verify(original, root, schema, target).unwrap().compliant,
  )
  let split = @model.encode_original(original, schema).unwrap()
  guard @mondrian.verify(original, split, schema, target)
    is Err(PrivacyFailure(_)) else {
    fail("privacy violation verified")
  }
  let hidden = [@model.Suppressed, Suppressed, Suppressed, Suppressed]
  guard @mondrian.verify(
      original,
      { header: valid.header, rows: [hidden, hidden], },
      schema,
      target,
    )
    is Err(PrivacyFailure(_)) else {
    fail("all-suppressed candidate verified")
  }
}

///|
test "R2 LCA records join the first legal equal-size categorical bucket" {
  let tree = hierarchy()
  let schema = @model.Schema::new([
    ("cat", CategoricalQid(tree)),
    ("s", CategoricalSensitive),
  ]).unwrap()
  let original : @model.RawTable = {
    header: ["cat", "s"],
    rows: [
      ["c", "A"],
      ["a", "A"],
      ["d", "B"],
      ["b", "B"],
      ["west", "B"],
      ["east", "A"],
      ["*", "B"],
    ],
  }
  let target = @model.PrivacyTarget::new(3, distinct_l=Some(2))
  let result = @mondrian.anonymize(original, schema, target, Strict).unwrap()
  assert_eq(result.report.dm, 25L)
  let west = @model.CatNode(tree.node("west").unwrap())
  let root = @model.CatNode(tree.root())
  assert_eq(result.table.rows.map(row => row[0]), [
    west, root, west, root, west, root, root,
  ])
}

///|
test "R4 verifies a valid interval spanning the entire Int64 domain" {
  let schema = @model.Schema::new([("q", NumericQid(0))]).unwrap()
  let original : @model.RawTable = {
    header: ["q"],
    rows: [["-9223372036854775808"], ["9223372036854775807"]],
  }
  let target = @model.PrivacyTarget::new(2)
  let result = @mondrian.anonymize(original, schema, target, Relaxed).unwrap()
  let range = @model.NumRange(-9223372036854775807L - 1L, 9223372036854775807L)
  assert_eq(result.table.rows, [[range], [range]])
  let report = @mondrian.verify(original, result.table, schema, target).unwrap()
  assert_eq(report.ncp, Some(1.0))
  assert_eq(report.dm, 4L)
}

///|
test "R4 suppression uses canonical sensitive value and original row order for ties" {
  let schema = @model.Schema::new([
    ("q", NumericQid(0)),
    ("s", OrderedNumeric(0)),
  ]).unwrap()
  let original : @model.RawTable = {
    header: ["q", "s"],
    rows: [
      ["0", "10"],
      ["0", "+02"],
      ["0", "2"],
      ["0", "002"],
      ["0", "10"],
      ["0", "10"],
      ["0", "100"],
    ],
  }
  let target = @model.PrivacyTarget::new(
    6,
    entropy_l=Some(2.74),
    max_suppression=1,
  )
  let result = @mondrian.anonymize(original, schema, target, Strict).unwrap()
  assert_eq(result.report.suppressed, 1)
  assert_eq(result.table.rows[0], [NumRange(0L, 0L), Raw("10")])
  assert_eq(result.table.rows[1], [Suppressed, Suppressed])
  assert_eq(result.table.rows[3], [NumRange(0L, 0L), Raw("002")])
}

///|
test "Unicode QIDs and headers round trip from newline-less CRLF to LF without a sensitive column" {
  let document =
    #|{"columns":[{"name":"编号","role":"direct_id"},{"name":"年龄","role":"numeric_qid","decimals":0},{"name":"地区","role":"categorical_qid","parent":{"*":null,"东区":"*","西区":"*"}},{"name":"备注","role":"ignore"}]}
  let schema = @io.parse_schema(document).unwrap()
  let text = "编号,年龄,地区,备注\r\n1,20,东区,甲\r\n2,21,东区,乙\r\n3,40,西区,丙\r\n4,41,西区,丁"
  let original = @io.parse_original_csv(text).unwrap()
  let target = @model.PrivacyTarget::new(2)
  let result = @mondrian.anonymize(original, schema, target, Strict).unwrap()
  let canonical = @io.encode_csv(result.table, schema).unwrap()
  let expected = "年龄,地区,备注\n\"[20,21]\",东区,甲\n\"[20,21]\",东区,乙\n\"[40,41]\",西区,丙\n\"[40,41]\",西区,丁\n"
  assert_eq(@utf8.encode(canonical), @utf8.encode(expected))
  let table = @io.decode_csv(canonical, schema).unwrap()
  let verified = @mondrian.verify(original, table, schema, target).unwrap()
  let audited = @audit.audit(table, schema, target).unwrap()
  assert_true(verified.compliant && audited.compliant)
  assert_eq(verified.dm, audited.dm)
  assert_eq(verified.ncp, Some(1.0 / 42.0))
  assert_eq(audited.ncp, None)
}
