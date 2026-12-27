///|
struct Rng {
  mut state : UInt32
}

///|
fn Rng::pick(self : Rng, limit : Int32) -> Int32 {
  self.state = self.state * 1664525U + 1013904223U
  ((self.state >> 8) % limit.reinterpret_as_uint()).reinterpret_as_int()
}

// Enumerate subsets directly. This oracle uses only the frozen single-class
// conditions and never calls the production histogram or partition code.

///|
fn minimum_removed(
  sensitive : Array[Int32],
  target : @model.PrivacyTarget,
) -> Int32? {
  let size = sensitive.length()
  let mut best = size
  for mask in 1..<(1 << size) {
    let histogram = [0, 0, 0, 0]
    let mut kept = 0
    for row, value in sensitive {
      if ((mask >> row) & 1) == 1 {
        kept += 1
        histogram[value] += 1
      }
    }
    let removed = size - kept
    if kept < target.k || removed > target.max_suppression || removed >= best {
      continue
    }
    let mut kinds = 0
    let mut entropy = 0.0
    for count in histogram {
      if count > 0 {
        kinds += 1
        let probability = count.to_double() / kept.to_double()
        entropy -= probability * @math.ln(probability)
      }
    }
    if target.distinct_l is Some(minimum) && kinds < minimum {
      continue
    }
    if target.entropy_l is Some(minimum) &&
      entropy < @math.ln(minimum) - 1.0e-12 {
      continue
    }
    best = removed
  }
  if best == size {
    None
  } else {
    Some(best)
  }
}

///|
test "R5 300 seeded mixed tables agree with exhaustive suppression and independent row checks" {
  let random = { state: 0x8C61D279U, }
  let tree = hierarchy()
  let names = ["*", "east", "west", "a", "b", "c", "d"]
  let branch = ["*", "east", "west", "east", "east", "west", "west"]
  let numeric_labels = ["-8", "0", "3", "100"]
  let text_labels = ["A", "B", "C", "D"]
  let mut ok = 0
  let mut no_solution = 0
  let mut suppressed_positive = 0
  for case_id in 0..<300 {
    let ordered = case_id % 2 == 0
    let role = if ordered {
      @model.OrderedNumeric(0)
    } else {
      @model.CategoricalSensitive
    }
    let mode = if case_id % 4 < 2 {
      @mondrian.Strict
    } else {
      @mondrian.Relaxed
    }
    let schema = mixed_schema(tree, role)
    let size = 1 + random.pick(10)
    let values = Array::makei(size, _ => random.pick(9).min(3))
    let numbers = Array::makei(size, _ => random.pick(9) - 4)
    let categories = Array::makei(size, _ => random.pick(names.length()))
    let rows = Array::makei(size, row => {
      let label = if ordered {
        numeric_labels[values[row]]
      } else {
        text_labels[values[row]]
      }
      [
        "id\{row}",
        numbers[row].to_string(),
        names[categories[row]],
        label,
        "note\{row}",
      ]
    })
    let original : @model.RawTable = {
      header: ["id", "q", "cat", "s", "note"],
      rows,
    }
    let target = @model.PrivacyTarget::new(
      1 + random.pick(7),
      distinct_l=if random.pick(2) == 0 {
        None
      } else {
        Some(1 + random.pick(4))
      },
      entropy_l=if random.pick(3) == 0 {
        None
      } else {
        Some([1.3, 1.6, 1.85, 2.1, 2.6][random.pick(5)])
      },
      t_closeness=[None, Some(0.0), Some(0.15), Some(0.5)][random.pick(4)],
      max_suppression=random.pick(6),
    )
    let expected = minimum_removed(values, target)
    match @mondrian.anonymize(original, schema, target, mode) {
      Ok(result) => {
        ok += 1
        let count = result.report.suppressed
        if count > 0 {
          suppressed_positive += 1
        }
        assert_eq(Some(count), expected)
        assert_eq(result.table.header, ["q", "cat", "s", "note"])
        let verified = @mondrian.verify(original, result.table, schema, target).unwrap()
        assert_eq(verified.dm, result.report.dm)
        assert_eq(verified.ncp, result.report.ncp)
        for row, cells in result.table.rows {
          if cells[0] is Suppressed {
            assert_eq(cells, [Suppressed, Suppressed, Suppressed, Suppressed])
          } else {
            let n = numbers[row].to_int64()
            guard cells[0] is NumRange(lo, hi) && lo <= n && n <= hi else {
              fail("invalid numeric interval in case \{case_id}, row \{row}")
            }
            guard cells[1] is CatNode(node) else { fail("missing category") }
            let output = tree.name(node).unwrap()
            let cat = categories[row]
            assert_true(
              output == "*" || output == branch[cat] || output == names[cat],
            )
            assert_eq(cells[2], Raw(rows[row][3]))
            assert_eq(cells[3], Raw(rows[row][4]))
          }
        }
      }
      Err(Unsatisfiable(_)) => {
        no_solution += 1
        assert_eq(expected, None)
      }
      Err(InvalidInput(msg)) =>
        fail("unexpected input error in case \{case_id}: \{msg}")
    }
  }
  assert_true(ok > 0 && no_solution > 0 && suppressed_positive > 0)
  assert_eq(ok + no_solution, 300)
  println(
    "R5: \{ok} verified, \{no_solution} infeasible, \{suppressed_positive} successful with suppression",
  )
}
