///|
test "closed cuts retain a clipped boundary on both sides of zero" {
  let rising = @moonfuzzy.right_shoulder("up", -3.0, 7.0).unwrap()
  let falling = @moonfuzzy.left_shoulder("down", -7.0, 3.0).unwrap()
  assert_eq(rising.membership(0.0), 0.3)
  assert_true(
    rising.alpha_cut(0.3, -3.0, 0.0).unwrap() is Some((_, hi)) && hi == 0.0,
  )
  assert_true(
    falling.alpha_cut(0.3, 0.0, 3.0).unwrap() is Some((lo, _)) && lo == 0.0,
  )
  assert_eq(rising.alpha_cut(0.30000000000000004, -3.0, 0.0).unwrap(), None)
  assert_eq(falling.alpha_cut(0.30000000000000004, 0.0, 3.0).unwrap(), None)
}

///|
test "tiny positive ordinates preserve centroid and bisector after a zero segment" {
  let x = [0.0, 1.0, 2.0]
  for i in 1..<33 {
    let y = [0.0, 0.0, i.to_int64().reinterpret_as_double()]
    let c = @moonfuzzy.defuzzify_centroid(x, y).unwrap()
    assert_true((c - 5.0 / 3.0).abs() < 1.0e-12)
    assert_eq(@moonfuzzy.defuzzify_bisector(x, y).unwrap(), 1.5)
  }
  assert_true(
    @moonfuzzy.defuzzify_bisector(x, [0.0, 0.0, 0.0])
    is Err(@moonfuzzy.ZeroArea),
  )
}

///|
test "a narrow positive axis does not lose its first moment" {
  let x = [0.0, 1.0e-200, 2.0e-200]
  let c = @moonfuzzy.defuzzify_centroid(x, [0.0, 1.0, 0.0]).unwrap()
  assert_true((c / 1.0e-200 - 1.0).abs() < 1.0e-12)
}

///|
fn stable_sugeno(
  terms : Array[(@moonfuzzy.Consequent, Double)],
) -> @moonfuzzy.System {
  let make_input = name => {
    @moonfuzzy.variable(name, 0.0, 2.0, [
      @moonfuzzy.singleton("on", 1.0).unwrap(),
    ]).unwrap()
  }
  let y = @moonfuzzy.variable("y", 0.0, 2.0, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  @moonfuzzy.system(
    [make_input("x"), make_input("z")],
    [y],
    terms.map(t => @moonfuzzy.rule(on, t.0, t.1).unwrap()),
    @moonfuzzy.min_max_connective(),
  ).unwrap()
}

///|
test "positive subnormal weights are not a zero output or a dead rule" {
  let w = 1L.reinterpret_as_double()
  let c = @moonfuzzy.sugeno_constant("y", 0.5)
  let l = @moonfuzzy.sugeno_linear("y", 0.0, [0.5, 0.25])
  let m = stable_sugeno([(c, w), (l, 2.0 * w)])
  assert_eq(stable_sugeno([(c, w)]).infer_sugeno([1.0, 1.0]).unwrap(), [0.5])
  assert_eq(m.infer_sugeno([1.0, 1.0]).unwrap(), [2.0 / 3.0])
  assert_true(m.infer_sugeno([0.0, 1.0]) is Err(@moonfuzzy.NoFiredRule(_)))
}

///|
test "a small Sugeno term survives cancellation of opposite rules" {
  for
    order in [
      [1.0e16, 1.0, -1.0e16],
      [1.0e16, -1.0e16, 1.0],
      [1.0, 1.0e16, -1.0e16],
    ] {
    let m = stable_sugeno(
      order.map(v => (@moonfuzzy.sugeno_constant("y", v), 1.0)),
    )
    assert_eq(m.infer_sugeno([1.0, 1.0]).unwrap(), [1.0 / 3.0])
  }
}

///|
test "linear consequent and contribution agree after cancellation" {
  let m = stable_sugeno([
    (@moonfuzzy.sugeno_linear("y", 1.0, [1.0e16, -1.0e16]), 0.5),
  ])
  assert_eq(m.infer_sugeno([1.0, 1.0]).unwrap(), [1.0])
  let row = m.sugeno_contributions("y", [1.0, 1.0]).unwrap()[0]
  assert_eq(row.consequent_value, 1.0)
  assert_eq(row.weighted_value, 0.5)
}

///|
test "sampled Jaccard is dimensionless even at the ends of the exponent range" {
  let full = @moonfuzzy.right_shoulder("full", -2.0, -1.0).unwrap()
  let none = @moonfuzzy.left_shoulder("empty", -2.0, -1.0).unwrap()
  for span in [1L.reinterpret_as_double(), 1.0, 1.0e308] {
    let ramp = @moonfuzzy.right_shoulder("ramp", 0.0, span).unwrap()
    assert_eq(@moonfuzzy.fuzzy_jaccard(ramp, ramp, 0.0, span, 2).unwrap(), 1.0)
    assert_eq(@moonfuzzy.fuzzy_jaccard(full, ramp, 0.0, span, 2).unwrap(), 0.5)
    assert_true(
      @moonfuzzy.fuzzy_jaccard(none, none, 0.0, span, 2)
      is Err(@moonfuzzy.NoMembershipArea),
    )
  }
}

///|
test "finite area of a full-height segment is the axis width" {
  let one = @moonfuzzy.right_shoulder("full", -2.0, -1.0).unwrap()
  for span in [1L.reinterpret_as_double(), 1.0, 1.0e308] {
    let curve = @moonfuzzy.sample_set(one, 0.0, span, 2).unwrap()
    assert_eq(curve.area().unwrap(), span)
  }
}

///|
test "zero padding cannot erase a local centroid or dilute the maximum" {
  for span in [1.0e150, 1.0e200, 1.0e308] {
    let axis = [-span, 0.0, 1.0, 2.0, span]
    let grades = [0.0, 0.0, 1.0, 0.0, 0.0]
    assert_eq(@moonfuzzy.defuzzify_centroid(axis, grades).unwrap(), 1.0)
    assert_eq(@moonfuzzy.defuzzify_bisector(axis, grades).unwrap(), 1.0)
  }
  assert_eq(
    @moonfuzzy.defuzzify_mean_of_maximum([-1.0e16, 1.0, 1.0e16], [1.0, 1.0, 1.0]).unwrap(),
    1.0 / 3.0,
  )
}

///|
test "closed nonlinear cuts include the exact attainable endpoint but not the next level" {
  for i in 1..<64 {
    let x = i.to_double() / 10.0
    for
      (s, edge) in [
        (@moonfuzzy.gaussian("g", 0.0, 1.0).unwrap(), -x),
        (@moonfuzzy.sigmoid("s", 1.0, 0.0).unwrap(), x),
        (@moonfuzzy.sigmoid("s", 1.0, 0.0).unwrap(), -x),
      ] {
      let grade = s.membership(edge)
      let above = (grade.reinterpret_as_int64() + 1L).reinterpret_as_double()
      assert_true(
        s.alpha_cut(grade, -10.0, edge).unwrap() is Some((_, hi)) && hi == edge,
      )
      assert_eq(s.alpha_cut(above, -10.0, edge).unwrap(), None)
    }
  }
}

///|
test "finite opposite coordinates do not overflow before scaling or inversion" {
  let g = @moonfuzzy.gaussian("g", -1.0e308, 1.0e308).unwrap()
  let s = @moonfuzzy.sigmoid("s", 1.0e-308, -1.0e308).unwrap()
  assert_true((g.membership(1.0e308) - 0.1353352832366127).abs() < 1.0e-14)
  assert_true((s.membership(1.0e308) - 0.8807970779778823).abs() < 1.0e-14)
  let (_, hi) = g.alpha_cut(0.1353352832366127, 0.0, 1.5e308).unwrap().unwrap()
  let (lo, _) = s.alpha_cut(0.8807970779778823, 0.0, 1.5e308).unwrap().unwrap()
  assert_true(
    (hi / 1.0e308 - 1.0).abs() < 1.0e-14 && (lo / 1.0e308 - 1.0).abs() < 1.0e-14,
  )
}

///|
test "finite weighted averages survive overflow of partial sums and reject unrepresentable outputs" {
  let c = @moonfuzzy.sugeno_constant("y", 1.0e308)
  assert_eq(
    stable_sugeno([(c, 1.0), (c, 1.0)]).infer_sugeno([1.0, 1.0]).unwrap(),
    [1.0e308],
  )
  let l = @moonfuzzy.sugeno_linear("y", 1.0e308, [1.0e308, -1.0e308])
  assert_eq(stable_sugeno([(l, 1.0)]).infer_sugeno([1.0, 1.0]).unwrap(), [
    1.0e308,
  ])
  let bad = stable_sugeno([
    (@moonfuzzy.sugeno_linear("y", 0.0, [0.0, 1.0e308]), 1.0),
  ])
  assert_true(bad.infer_sugeno([1.0, 2.0]) is Err(_))
  assert_true(bad.sugeno_contributions("y", [1.0, 2.0]) is Err(_))
  assert_eq(bad.infer_sugeno([1.0, 1.0]).unwrap(), [1.0e308])
}

///|
test "positive subnormal rule scaling preserves relative strength at partial activation" {
  let x = @moonfuzzy.variable("x", 0.0, 1.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let w = 1L.reinterpret_as_double()
  let a = @moonfuzzy.rule(on, @moonfuzzy.sugeno_constant("y", 1.0), w).unwrap()
  let b = @moonfuzzy.rule(on, @moonfuzzy.sugeno_constant("y", 7.0), w * 2.0).unwrap()
  let m = @moonfuzzy.system([x], [y], [a, b], @moonfuzzy.min_max_connective()).unwrap()
  for v in [0.125, 0.5, 1.0] {
    assert_true((m.infer_sugeno([v]).unwrap()[0] - 5.0).abs() < 1.0e-13)
  }
  assert_true(m.infer_sugeno([0.0]) is Err(@moonfuzzy.NoFiredRule(_)))
}

///|
test "deep binary antecedents preserve De Morgan polarity and validation order without VM recursion" {
  let x = @moonfuzzy.variable("x", 0.0, 1.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 2.0, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let mut expr = on
  for _ in 0..<10000 {
    expr = @moonfuzzy.both(expr, on)
  }
  let r = @moonfuzzy.rule(
    @moonfuzzy.negate(expr),
    @moonfuzzy.sugeno_constant("y", 1.5),
    1.0,
  ).unwrap()
  let m = @moonfuzzy.system([x], [y], [r], @moonfuzzy.min_max_connective()).unwrap()
  assert_eq(m.activations([0.25]).unwrap()[0].weighted_grade, 0.75)
  assert_eq(m.infer_sugeno([0.25]).unwrap(), [1.5])
  let invalid = @moonfuzzy.either(expr, @moonfuzzy.is_set("missing", "on"))
  let bad = @moonfuzzy.rule(invalid, @moonfuzzy.sugeno_constant("y", 1.0), 1.0).unwrap()
  assert_true(
    @moonfuzzy.system([x], [y], [bad], @moonfuzzy.min_max_connective())
    is Err(@moonfuzzy.MissingInput("missing")),
  )
}

///|
test "subnormal segment areas are accumulated before rounding to the public unit" {
  let w = 1L.reinterpret_as_double()
  let t = @moonfuzzy.triangle("up", 0.0, w, 2.0 * w).unwrap()
  let curve = @moonfuzzy.sample_set(t, 0.0, 2.0 * w, 3).unwrap()
  assert_eq(curve.area().unwrap(), w)
}

///|
test "a zero density gap cannot move a bisector to its far edge by summation error" {
  for n in [12, 24, 64, 120, 199] {
    let axis = [0.0]
    let grades = [0.0]
    for j in 1..<(n + 1) {
      axis.push(j.to_double())
      grades.push(0.1)
    }
    axis.push(n.to_double() + 1.0)
    grades.push(0.0)
    for j in 0..<(n + 2) {
      axis.push(10000.0 - axis[n + 1 - j])
      grades.push(grades[n + 1 - j])
    }
    let p = @moonfuzzy.defuzzify_bisector(axis, grades).unwrap()
    assert_true((p - n.to_double() - 1.0).abs() < 1.0e-10)
  }
}

///|
test "isolated controller maxima keep small coordinates between opposite extremes" {
  let sets = [-1.0e16, 1.0, 1.0e16].map(v => {
    @moonfuzzy.singleton(v.to_string(), v).unwrap()
  })
  let m = maxima_model(-1.0e16, 1.0e16, sets, 1.0)
  assert_eq(
    maxima_value(
      m,
      2,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.maximum_aggregation(),
    ),
    1.0 / 3.0,
  )
}

///|
test "Mamdani cannot lose a positive activation while forming the weighted grade" {
  let w = 1L.reinterpret_as_double()
  let model = numeric_system(false, w)
  for n in [2, 3, 17] {
    let c = model.infer_mamdani([1.0], n).unwrap()[0]
    assert_true((c - 5.0).abs() < 1.0e-12)
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      let trace = model
        .infer_mamdani_trace(
          [1.0],
          n,
          @moonfuzzy.product_implication(),
          agg,
          @moonfuzzy.SampledCentroid,
        )
        .unwrap()
      assert_true((trace.outputs[0].crisp_value - 5.0).abs() < 1.0e-12)
    }
  }
  assert_true(model.infer_mamdani([0.0], 2) is Err(@moonfuzzy.NoFiredRule(_)))
}

///|
test "a subnormal Sugeno constant survives an ordinary non-unit weight" {
  let w = 1L.reinterpret_as_double()
  for strength in [0.1, 0.5, 0.9, 1.0] {
    let m = stable_sugeno([(@moonfuzzy.sugeno_constant("y", w), strength)])
    assert_eq(m.infer_sugeno([1.0, 1.0]).unwrap(), [w])
  }
}

///|
test "a rounded zero firing strength is not an inactive linear or constant term" {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 2.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let w = 1L.reinterpret_as_double()
  let zero = @moonfuzzy.rule(on, @moonfuzzy.sugeno_constant("y", 0.0), 1.0).unwrap()
  let build = fn(c) {
    @moonfuzzy.system(
      [x],
      [y],
      [zero, @moonfuzzy.rule(on, c, w).unwrap()],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
  }
  let bad = build(@moonfuzzy.sugeno_linear("y", 1.0e308, [1.0e308]))
  assert_true(
    bad.infer_sugeno([1.0]) is Err(@moonfuzzy.ValueOutsideDomain("y")),
  )
  assert_true(
    bad.sugeno_contributions("y", [1.0])
    is Err(@moonfuzzy.ValueOutsideDomain("y")),
  )
  for
    c in [
      @moonfuzzy.sugeno_constant("y", 1.0e308),
      @moonfuzzy.sugeno_linear("y", 0.0, [1.0e308]),
    ] {
    let m = build(c)
    let expected = w * 1.0e308
    assert_eq(m.infer_sugeno([1.0]).unwrap(), [expected])
    assert_eq(
      m.sugeno_contributions("y", [1.0]).unwrap()[1].weighted_value,
      expected * 0.5,
    )
    assert_eq(
      m.sugeno_contributions("y", [0.0]).unwrap()[1].weighted_value,
      0.0,
    )
  }
}

///|
test "overflowing products cancel without erasing ordinary affine terms or bias" {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.singleton("on", 1.0).unwrap(),
  ]).unwrap()
  let v = name => @moonfuzzy.variable(name, 0.0, 1.0e308, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let inputs = [x, v("a"), v("b"), v("c")]
  let tiny = 1L.reinterpret_as_double()
  for
    (coeff, values, expected) in [
      ([1.0, 1.0, -1.0], [1.0e308, 1.0e308, 1.0e308], 1.0e308),
      ([1.0e308, -1.0e308, 1.0e-40], [2.0, 2.0, 1.0e40], 2.0),
      ([1.0e308, 1.0e-40, -1.0e308], [1.0e308, 1.0e40, 1.0e308], 2.0),
      ([-1.0, tiny, tiny], [1.0, 0.5, 0.5], tiny),
    ] {
    let rule = @moonfuzzy.rule(
      on,
      @moonfuzzy.sugeno_linear("y", 1.0, [0.0] + coeff),
      1.0,
    ).unwrap()
    let model = @moonfuzzy.system(
      inputs,
      [v("y")],
      [rule],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    let row = [1.0] + values
    assert_eq(model.infer_sugeno(row).unwrap(), [expected])
    assert_eq(
      model.sugeno_contributions("y", row).unwrap()[0].consequent_value,
      expected,
    )
  }
}

///|
test "positive averages stay inside the active consequent range at both finite limits" {
  for value in [1.7976931348623157e308, -1.7976931348623157e308] {
    let c = @moonfuzzy.sugeno_constant("y", value)
    for i in 1..<101 {
      let model = stable_sugeno([
        (c, 0.75),
        (c, 0.2),
        (c, i.to_double() / 100.0),
        (@moonfuzzy.sugeno_constant("y", -value), 0.0),
      ])
      assert_eq(model.infer_sugeno([1.0, 1.0]).unwrap(), [value])
    }
  }
}

///|
test "cancelling huge rules keep the contribution of a subnormal rule across permutations" {
  let large = @moonfuzzy.sugeno_constant("y", 1.0e308)
  let neg = @moonfuzzy.sugeno_constant("y", -1.0e308)
  let small = @moonfuzzy.sugeno_constant("y", 3L.reinterpret_as_double())
  for terms in [[large, neg, small], [large, small, neg], [small, neg, large]] {
    let model = stable_sugeno(terms.map(t => (t, 1.0)))
    assert_eq(model.infer_sugeno([1.0, 1.0]).unwrap(), [
      1L.reinterpret_as_double(),
    ])
  }
}

///|
test "normalization before dividing by small activations preserves a large mixed average" {
  for w in [1.0e-110, 1.0e-100, 1.0e-95, 1.0e-40, 1.0] {
    let model = stable_sugeno([
      (@moonfuzzy.sugeno_constant("y", 1.0e200), w),
      (@moonfuzzy.sugeno_constant("y", 0.0), w),
    ])
    assert_eq(model.infer_sugeno([1.0, 1.0]).unwrap(), [5.0e199])
  }
}
