test "reserved suppression marker is distinct from the hierarchy root" {
  assert_eq(@model.suppression_marker, "__SUPPRESSED__")
}
