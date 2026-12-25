///|
fn maxima_model(
  lo : Double,
  hi : Double,
  sets : Array[@moonfuzzy.FuzzySet],
  w : Double,
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.singleton("on", 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", lo, hi, sets).unwrap()
  let rules = sets.map(set => {
    @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "on"),
      @moonfuzzy.mamdani("y", set.name),
      w,
    ).unwrap()
  })
  @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
}

///|
fn maxima_value(
  m : @moonfuzzy.System,
  n : Int32,
  imp : @moonfuzzy.Implication,
  agg : @moonfuzzy.Aggregation,
) -> Double {
  m.infer_mamdani_with([1.0], n, imp, agg, @moonfuzzy.MeanOfMaximum).unwrap()[0]
}

///|
test "MOM does not promote an adjacent rounded grade to a plateau" {
  let b = @moonfuzzy.triangle("b", 0.0, 8.0, 10.0).unwrap()
  for i in 1..<50 {
    let peak = i.to_double() / 10.0
    let a = @moonfuzzy.triangle("a", 0.0, peak, 10.0).unwrap()
    let expected = (peak + 8.0) * 0.5
    let m = maxima_model(0.0, 10.0, [a, b], 1.0)
    let scaled = maxima_model(0.0, 10.0, [b, a], 0.5)
    for n in [51, 101, 201, 501, 1001] {
      let agg = @moonfuzzy.maximum_aggregation()
      assert_true(
        (maxima_value(m, n, @moonfuzzy.minimum_implication(), agg) - expected).abs() <
        1.0e-12,
      )
      assert_true(
        (maxima_value(scaled, n, @moonfuzzy.product_implication(), agg) -
        expected).abs() <
        1.0e-12,
      )
    }
  }
}

///|
test "adjacent isolated peaks stay distinct and identical peaks count once" {
  let sets = [
    @moonfuzzy.triangle("a", 0.0, 2.0, 10.0).unwrap(),
    @moonfuzzy.triangle("b", 0.0, 3.0, 10.0).unwrap(),
    @moonfuzzy.triangle("c", 0.0, 8.0, 10.0).unwrap(),
    @moonfuzzy.singleton("d", 8.0).unwrap(),
  ]
  let m = maxima_model(0.0, 10.0, sets, 1.0)
  for n in [2, 11, 101] {
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      let y = maxima_value(m, n, @moonfuzzy.minimum_implication(), agg)
      assert_true((y - 13.0 / 3.0).abs() < 1.0e-12)
    }
  }
}

///|
test "MOM measures the union of overlapping intervals not their multiplicities" {
  let a = @moonfuzzy.trapezoid("a", 0.0, 1.0, 4.0, 5.0).unwrap()
  let b = @moonfuzzy.trapezoid("b", 2.0, 3.0, 5.0, 6.0).unwrap()
  let c = @moonfuzzy.trapezoid("c", 7.0, 8.0, 10.0, 10.0).unwrap()
  let m = maxima_model(0.0, 10.0, [c, b, a], 1.0)
  // [1,5] union [8,10]: (4*3 + 2*9)/6.
  assert_eq(
    maxima_value(
      m,
      2,
      @moonfuzzy.product_implication(),
      @moonfuzzy.maximum_aggregation(),
    ),
    5.0,
  )
}

///|
test "a positive cut never includes a zero foot on either side of the domain" {
  let a = @moonfuzzy.triangle("a", 1.0, 2.0, 3.0).unwrap()
  let b = @moonfuzzy.trapezoid("b", 1.0, 1.5, 2.5, 3.0).unwrap()
  let l = @moonfuzzy.left_shoulder("l", 2.0, 3.0).unwrap()
  let r = @moonfuzzy.right_shoulder("r", 1.0, 2.0).unwrap()
  for w in [1.0e-16, 1.0e-18] {
    for (lo, hi, sets) in [(0.0, 1.0, [a, b, r]), (3.0, 4.0, [a, b, l])] {
      for set in sets {
        assert_eq(set.alpha_cut(w, lo, hi).unwrap(), None)
        let m = maxima_model(lo, hi, [set], w)
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          assert_true(
            m.infer_mamdani_with(
              [1.0],
              101,
              @moonfuzzy.minimum_implication(),
              agg,
              @moonfuzzy.MeanOfMaximum,
            )
            is Err(@moonfuzzy.NoMembershipArea),
          )
        }
      }
    }
  }
}

///|
test "tiny cut leaves the two feet at zero in the public contribution trace" {
  let a = @moonfuzzy.triangle("a", 1.0, 2.0, 3.0).unwrap()
  let m = maxima_model(0.0, 4.0, [a], 1.0e-18)
  let t = m
    .infer_mamdani_trace(
      [1.0],
      5,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.MeanOfMaximum,
    )
    .unwrap()
  let o = t.outputs[0]
  for i in 0..<o.axis.length() {
    let expected = @moonfuzzy.and_min(1.0e-18, a.membership(o.axis[i]))
    assert_eq(t.contributions[0].implied_grades[i], expected)
    assert_eq(o.aggregate_grades[i], expected)
  }
  let vertical = @moonfuzzy.triangle("v", 1.0, 1.0, 2.0).unwrap()
  assert_eq(vertical.alpha_cut(1.0e-18, 0.0, 1.0).unwrap(), Some((1.0, 1.0)))
}

///|
test "a saturated but monotonic sigmoid has only one maximizer unless clipped" {
  for direction in [1.0, -1.0] {
    let s = @moonfuzzy.sigmoid("s", direction, 0.0).unwrap()
    let m = maxima_model(-100.0, 100.0, [s], 1.0)
    let capped = maxima_model(-100.0, 100.0, [s], 0.5)
    for n in [2, 11, 201, 1001] {
      for
        agg in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        let min = @moonfuzzy.minimum_implication()
        assert_eq(maxima_value(m, n, min, agg), direction * 100.0)
        assert_eq(maxima_value(capped, n, min, agg), direction * 50.0)
        assert_eq(
          maxima_value(capped, n, @moonfuzzy.product_implication(), agg),
          direction * 100.0,
        )
      }
    }
  }
}

///|
test "a rounded sigmoid tail cannot displace a true full peak" {
  let a = @moonfuzzy.sigmoid("s", 1.0, 0.0).unwrap()
  let b = @moonfuzzy.triangle("t", 0.0, 5.0, 10.0).unwrap()
  let m = maxima_model(0.0, 100.0, [a, b], 1.0)
  for
    agg in [
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.probabilistic_aggregation(),
    ] {
    assert_eq(maxima_value(m, 101, @moonfuzzy.product_implication(), agg), 5.0)
  }
}

///|
test "probability union of two increasing tails remains increasing after saturation" {
  for slope in [1.0, 5.0, 10.0] {
    let a = @moonfuzzy.sigmoid("a", slope, 0.0).unwrap()
    let b = @moonfuzzy.sigmoid("b", slope, 1.0).unwrap()
    let m = maxima_model(0.0, 100.0, [a, b], 1.0)
    assert_eq(
      maxima_value(
        m,
        101,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.probabilistic_aggregation(),
      ),
      100.0,
    )
  }
}

///|
test "a unit peak wins even when a sigmoid complement underflows" {
  let a = @moonfuzzy.sigmoid("a", 10.0, 0.0).unwrap()
  let b = @moonfuzzy.triangle("t", 0.0, 5.0, 10.0).unwrap()
  let m = maxima_model(0.0, 100.0, [a, b], 1.0)
  for
    agg in [
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.probabilistic_aggregation(),
    ] {
    assert_eq(maxima_value(m, 101, @moonfuzzy.minimum_implication(), agg), 5.0)
  }
}
