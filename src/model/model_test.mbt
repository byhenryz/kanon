///|
test "reserved suppression marker is distinct from the hierarchy root" {
  assert_eq(@model.suppression_marker, "__SUPPRESSED__")
}

///|
test "fixed point accepts both signed extremes and rejects overflow and extra precision" {
  assert_eq(
    @model.parse_fixed("-922337203685477.5808", 4),
    Ok(-9223372036854775807L - 1L),
  )
  assert_eq(
    @model.parse_fixed("922337203685477.5807", 4),
    Ok(9223372036854775807L),
  )
  assert_eq(
    @model.format_fixed(-9223372036854775807L - 1L, 4),
    "-922337203685477.5808",
  )
  assert_eq(@model.format_fixed(-2L, 4), "-0.0002")
  assert_eq(@model.parse_fixed("-001.2", 3), Ok(-1200L))
  assert_eq(@model.parse_fixed("-0.0", 1), Ok(0L))
  assert_eq(
    @model.span(-9223372036854775807L - 1L, 9223372036854775807L),
    18446744073709551615UL,
  )
  for
    text in [
      "922337203685477.5808", "-922337203685477.5809", "1.00000", "1e3", "NaN", "-",
      ".2", "2.", " 2", "",
    ] {
    guard @model.parse_fixed(text, 4) is Err(_) else { fail(text) }
  }
}

///|
test "hierarchy validates reachability and precomputes leaf counts and ancestry" {
  let tree = @model.Hierarchy::new([
    ("a", Some("west")),
    ("west", Some("*")),
    ("b", Some("west")),
    ("east", Some("*")),
    ("*", None),
  ]).unwrap()
  let a = tree.node("a").unwrap()
  let b = tree.node("b").unwrap()
  let west = tree.node("west").unwrap()
  assert_eq(tree.lca(a, b), west)
  assert_eq(tree.leaves(west), 2)
  assert_eq(tree.leaves(tree.root()), 3)
  assert_true(tree.is_ancestor(west, a))
  assert_true(tree.is_ancestor(a, a))
  assert_false(tree.is_ancestor(a, west))
  for
    nodes in [
      [("*", None), ("a", Some("b")), ("b", Some("a"))],
      [("*", None), ("a", Some("missing"))],
      [("*", None), ("other", None)],
      [("*", None), ("a", Some("*")), ("a", Some("*"))],
      [("*", None), ("__SUPPRESSED__", Some("*"))],
    ] {
    guard @model.Hierarchy::new(nodes) is Err(_) else {
      fail("invalid hierarchy accepted")
    }
  }
}

///|
test "raw projection preserves order and rejects invalid headers and records" {
  let tree = @model.Hierarchy::new([("*", None), ("a", Some("*"))]).unwrap()
  let schema = @model.Schema::new([
    ("id", DirectId),
    ("city", CategoricalQid(tree)),
    ("s", OrderedNumeric(2)),
    ("n", NumericQid(0)),
  ]).unwrap()
  let table : @model.RawTable = {
    header: ["n", "id", "s", "city"],
    rows: [["001", "id1", "1.2", "*"]],
  }
  let typed = @model.encode_original(table, schema).unwrap()
  assert_eq(typed.header, ["n", "s", "city"])
  assert_eq(typed.rows, [[NumRange(1L, 1L), Raw("1.2"), CatNode(tree.root())]])
  for
    bad_header in [
      ["n", "id", "s", "s"],
      ["n", "s", "city"],
      ["n", "id", "s", "unknown"],
    ] {
    guard @model.encode_original(
        { header: bad_header, rows: table.rows, },
        schema,
      )
      is Err(_) else {
      fail("invalid header accepted")
    }
  }
  for
    row in [
      ["1", "id1", "2", "unknown"],
      ["1", "__SUPPRESSED__", "2", "*"],
      ["1", "id1", "2.003", "*"],
      ["1", "id1", "2", ""],
      ["1", "id1", "2"],
    ] {
    guard @model.encode_original({ header: table.header, rows: [row], }, schema)
      is Err(_) else {
      fail("invalid row accepted")
    }
  }
}

///|
test "schema and privacy target reject invalid roles and thresholds" {
  for
    columns in [
      [("s", @model.Ignore)],
      [("n", @model.NumericQid(5))],
      [("n", @model.NumericQid(0)), ("n", @model.Ignore)],
      [
        ("n", @model.NumericQid(0)),
        ("s", @model.CategoricalSensitive),
        ("t", @model.OrderedNumeric(0)),
      ],
    ] {
    guard @model.Schema::new(columns) is Err(_) else {
      fail("invalid schema accepted")
    }
  }
  let schema = @model.Schema::new([("n", NumericQid(0))]).unwrap()
  for
    target in [
      @model.PrivacyTarget::new(0),
      @model.PrivacyTarget::new(1, distinct_l=Some(1)),
      @model.PrivacyTarget::new(1, entropy_l=Some(0.99)),
      @model.PrivacyTarget::new(1, t_closeness=Some(1.01)),
      @model.PrivacyTarget::new(1, max_suppression=-1),
    ] {
    guard target.validate(schema) is Err(_) else {
      fail("invalid target accepted")
    }
  }
}
