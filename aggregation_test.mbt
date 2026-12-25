///|
fn union_model(
  left : @moonfuzzy.FuzzySet,
  right : @moonfuzzy.FuzzySet,
  weights : Array[(String, Double)],
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.singleton("on", 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [left, right]).unwrap()
  let rules = weights.map(pair => {
    @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "on"),
      @moonfuzzy.mamdani("y", pair.0),
      pair.1,
    ).unwrap()
  })
  @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
}

///|
test "permuting subset of rules cannot remove a tied probability peak" {
  let l = @moonfuzzy.triangle("l", 0.0, 2.0, 4.0).unwrap()
  let r = @moonfuzzy.triangle("r", 6.0, 8.0, 10.0).unwrap()
  let order = [
    ("l", 0.1),
    ("l", 0.2),
    ("l", 0.4),
    ("r", 0.4),
    ("r", 0.2),
    ("r", 0.1),
  ]
  let m = union_model(l, r, order)
  for
    imp in [@moonfuzzy.product_implication(), @moonfuzzy.minimum_implication()] {
    let t = m
      .infer_mamdani_trace(
        [1.0],
        11,
        imp,
        @moonfuzzy.probabilistic_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap()
    let out = t.outputs[0]
    assert_true((out.crisp_value - 5.0).abs() < 1.0e-12)
    // Each peak has height 1 - (1-.1)(1-.2)(1-.4), regardless of rule order.
    for i in 0..<out.axis.length() {
      if out.axis[i] == 2.0 || out.axis[i] == 8.0 {
        assert_true((out.aggregate_grades[i] - 0.568).abs() < 1.0e-15)
      }
    }
    assert_eq(t.contributions.length(), order.length())
    for i in 0..<order.length() {
      assert_eq(t.contributions[i].rule_index, i)
      assert_eq(t.contributions[i].firing_strength, order[i].1)
    }
  }
}

///|
test "disjoint partially active probability peaks do not gain a spurious plateau" {
  let r = @moonfuzzy.triangle("r", 6.0, 8.0, 10.0).unwrap()
  for i in 1..<40 {
    let peak = i.to_double() / 10.0
    let l = @moonfuzzy.triangle("l", 0.0, peak, 4.0).unwrap()
    let m = union_model(l, r, [("l", 0.5), ("r", 0.5)])
    for n in [11, 101, 501] {
      let y = m
        .infer_mamdani_with(
          [1.0],
          n,
          @moonfuzzy.product_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_true((y - (peak + 8.0) / 2.0).abs() < 1.0e-12)
    }
  }
}

///|
test "overlap can beat both individual peaks under probability sum" {
  // Two coincident rules give 1 - (1 - 0.4)^2 = 0.64, beating the isolated 0.5.
  let l = @moonfuzzy.triangle("l", 0.0, 2.0, 4.0).unwrap()
  let r = @moonfuzzy.triangle("r", 6.0, 8.0, 10.0).unwrap()
  let m = union_model(l, r, [("l", 0.5), ("r", 0.4), ("r", 0.4)])
  let y = m
    .infer_mamdani_with(
      [1.0],
      11,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.MeanOfMaximum,
    )
    .unwrap()[0]
  assert_eq(y, 8.0)
}

///|
test "attained membership one outranks a rounded sigmoid in both label APIs" {
  let v = @moonfuzzy.variable("x", 0.0, 100.0, [
    @moonfuzzy.sigmoid("tail", 1.0, 0.0).unwrap(),
    @moonfuzzy.right_shoulder("full", 0.0, 1.0).unwrap(),
    @moonfuzzy.singleton("point", 50.0).unwrap(),
  ]).unwrap()
  assert_eq(v.classify(50.0).unwrap().labels.join(","), "full,point")
  assert_eq(v.maximizers(50.0).join(","), "full,point")
}

///|
test "distinct monotone tails do not tie even when direct complements underflow" {
  for sign in [-1.0, 1.0] {
    let v = @moonfuzzy.variable("x", -100.0, 100.0, [
      @moonfuzzy.sigmoid("a", sign * 10.0, 0.0).unwrap(),
      @moonfuzzy.sigmoid("b", sign * 9.0, 0.0).unwrap(),
      @moonfuzzy.sigmoid("c", sign * 10.0, 0.0).unwrap(),
    ]).unwrap()
    assert_eq(v.maximizers(sign * 100.0).join(","), "a,c")
    assert_eq(v.classify(sign * 100.0).unwrap().labels.join(","), "a,c")
    assert_eq(v.maximizers(0.0).join(","), "a,b,c")
  }
}

///|
test "repeated consequents preserve point peaks and intersect their clipped plateaus" {
  let l = @moonfuzzy.triangle("l", 0.0, 0.3, 4.0).unwrap()
  let r = @moonfuzzy.triangle("r", 6.0, 8.0, 10.0).unwrap()
  let m = union_model(l, r, [("l", 0.5), ("l", 0.25), ("r", 0.25), ("r", 0.5)])
  // Both peaks have height 0.625. With minimum implication their 0.5 cuts
  // are [0.15, 2.15] and [7, 9], equal widths with midpoints 1.15 and 8.
  for
    (imp, expected) in [
      (@moonfuzzy.product_implication(), 4.15),
      (@moonfuzzy.minimum_implication(), 4.575),
    ] {
    for n in [2, 11, 101, 201, 501] {
      let y = m
        .infer_mamdani_with(
          [1.0],
          n,
          imp,
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_true((y - expected).abs() < 1.0e-12)
    }
  }
}

///|
test "overlapping distinct gaussian peaks can have a winning sample between their centers" {
  let l = @moonfuzzy.gaussian("l", 4.0, 2.0).unwrap()
  let r = @moonfuzzy.gaussian("r", 6.0, 2.0).unwrap()
  let m = union_model(l, r, [("l", 0.25), ("r", 0.25)])
  let out = m
    .infer_mamdani_trace(
      [1.0],
      11,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.MeanOfMaximum,
    )
    .unwrap().outputs[0]
  assert_eq(out.crisp_value, 5.0)
  assert_true(out.aggregate_grades[5] > out.aggregate_grades[4])
  assert_true(out.aggregate_grades[5] > out.aggregate_grades[6])
}
