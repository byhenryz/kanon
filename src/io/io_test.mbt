///|
fn example_schema() -> @model.Schema {
  @io.parse_schema(
    "{\"columns\":[{\"name\":\"id\",\"role\":\"direct_id\"},{\"name\":\"q\",\"role\":\"numeric_qid\",\"decimals\":2},{\"name\":\"cat\",\"role\":\"categorical_qid\",\"parent\":{\"leaf\":\"*\",\"*\":null}},{\"name\":\"s\",\"role\":\"ordered_numeric\",\"decimals\":1},{\"name\":\"note\",\"role\":\"ignore\"}]}",
  ).unwrap()
}

///|
test "CSV round trip normalizes quoted ranges, spacing and line endings" {
  let schema = example_schema()
  let csv = "q,cat,s,note\r\n\"[-0.5,  +2.00]\",*,1.0,中文😀\r\n\"[2,2]\",leaf,+1,exact\r\n__SUPPRESSED__,__SUPPRESSED__,__SUPPRESSED__,__SUPPRESSED__"
  let table = @io.decode_csv(csv, schema).unwrap()
  let canonical = "q,cat,s,note\n\"[-0.50,2.00]\",*,1.0,中文😀\n2.00,leaf,+1,exact\n__SUPPRESSED__,__SUPPRESSED__,__SUPPRESSED__,__SUPPRESSED__\n"
  assert_eq(@io.encode_csv(table, schema).unwrap(), canonical)
  assert_eq(@io.decode_csv(canonical, schema).unwrap().rows, table.rows)
  let raw = @io.parse_original_csv("id,q,cat,s,note\r\n1,00.5,*,1,原样").unwrap()
  assert_eq(raw.rows, [["1", "00.5", "*", "1", "原样"]])
}

///|
test "CSV syntax and invalid candidate contents have distinct error classes" {
  let schema = example_schema()
  for
    row in [
      "\"[0,1],*,1,ok", "\"[0,1]\"x,*,1,ok", "[0,1],*,1,ok", "\"[0,\t1]\",*,1,ok",
      "\"0\",*,1,ok", "1,\"*\",1,ok", "1,*,1,", "1,*,1,ok\r", "1,*,1,ok\n\n", "1,*,1",
      "", "1,*,\"[0,1]\",ok", "1,*,1,a\"b",
    ] {
    guard @io.decode_csv("q,cat,s,note\n" + row, schema) is Err(CsvSyntax(_)) else {
      fail("accepted bad CSV: " + row)
    }
  }
  for
    row in [
      "\"[-9223372036854775809,1]\",*,1,ok", "\"[2,1]\",*,1,ok", "1,unknown,1,ok",
      "1,*,1.01,ok", "1,*,1,__SUPPRESSED__",
    ] {
    let table = @io.decode_csv("q,cat,s,note\n" + row, schema)
    if row.has_suffix("__SUPPRESSED__") {
      assert_true(table is Ok(_))
    } else {
      assert_true(table is Err(InvalidData(_)))
    }
  }
  assert_true(@io.parse_original_csv("id,q\n1,\"[0,1]\"") is Err(CsvSyntax(_)))
  assert_true(
    @io.decode_csv("q,cat,s,other\n1,*,1,a", schema) is Err(InvalidData(_)),
  )
}

///|
test "Schema rejects invalid roles, duplicate columns, decimals and broken trees" {
  for
    document in [
      "{\"columns\":[{\"name\":\"q\",\"role\":\"ignore\",\"r\\u006fle\":\"numeric_qid\",\"decimals\":0}]}",
      "{\"columns\":[{\"name\":\"q\",\"role\":\"categorical_qid\",\"parent\":{\"*\":null,\"a\":\"b\",\"a\":\"*\"}}]}",
      "{}", "{", "{\"columns\":[{\"name\":\"q\",\"role\":\"numeric_qid\",\"decimals\":1.5}]}",
      "{\"columns\":[{\"name\":\"q\",\"role\":\"numeric_qid\"}]}", "{\"columns\":[{\"name\":\"q\",\"role\":\"numeric_qid\",\"decimals\":0},{\"name\":\"q\",\"role\":\"ignore\"}]}",
      "{\"columns\":[{\"name\":\"q\",\"role\":\"categorical_qid\",\"parent\":{\"*\":null,\"a\":\"b\",\"b\":\"a\"}}]}",
      "{\"columns\":[{\"name\":\"q\",\"role\":\"categorical_qid\",\"parent\":{\"*\":null,\"a\":\"b\"}}]}",
      "{\"columns\":[{\"name\":\"q\",\"role\":\"numeric_qid\",\"decimals\":0},{\"name\":\"u\",\"role\":\"typo\"}]}",
    ] {
    assert_true(@io.parse_schema(document) is Err(_))
  }
}

///|
test "reports expose exact integer counts, nullable metrics and structured violations" {
  let schema = example_schema()
  let table = @io.decode_csv("q,cat,s,note\n1,*,1,test\n", schema).unwrap()
  let report = @audit.audit(
    table,
    schema,
    @model.PrivacyTarget::new(2, distinct_l=Some(2)),
  ).unwrap()
  guard @json.parse(@io.format_report(report, json=true)) is Object(json) else {
    fail("expected JSON object")
  }
  assert_eq(json.get("ncp"), Some(Json::null()))
  assert_eq(json.get("actual_k"), Some(Json::number(1.0)))
  assert_eq(json.get("dm"), Some(Json::number(1.0)))
  guard json.get("violations") is Some(Array([Object(first)])) else {
    fail("expected one violation")
  }
  assert_eq(
    first.get("constraints"),
    Some(Json::array([Json::string("k"), Json::string("distinct_l")])),
  )
  assert_true(@io.format_report(report).contains("compliant=false"))
}

///|
test "Schema duplicate keys are detected after Unicode unescaping within each object" {
  let first =
    #|{"name":"年龄","role":"numeric_qid","decimals":0}
  let second =
    #|{"name":"地区","role":"categorical_qid","parent":{"*":null,"东区":"*"}}
  let valid = "{\"columns\":[" + first + "," + second + "]}"
  assert_true(@io.parse_schema(valid) is Ok(_))
  let duplicate_root =
    #|{"columns":[],"col\u0075mns":[
  assert_true(
    @io.parse_schema(duplicate_root + first + "," + second + "]}") is Err(_),
  )
  let duplicate_node =
    #|{"columns":[{"name":"地区","role":"categorical_qid","parent":{"*":null,"东区":"*","\u4e1c区":"*"}}]}
  assert_true(@io.parse_schema(duplicate_node) is Err(_))
}
