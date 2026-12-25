///|
fn numeric_system(invert : Bool, weight : Double) -> @moonfuzzy.System {
  let a = @moonfuzzy.triangle("A", 0.0, 4.0, 10.0).unwrap()
  let b = @moonfuzzy.right_shoulder("B", 0.0, 10.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [a, b]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.triangle("mid", 0.0, 5.0, 10.0).unwrap(),
  ]).unwrap()
  let op = @moonfuzzy.either(
    @moonfuzzy.is_set("x", "A"),
    @moonfuzzy.is_set("x", "B"),
  )
  let gate = if invert { @moonfuzzy.negate(op) } else { op }
  @moonfuzzy.system(
    [x],
    [y],
    [
      @moonfuzzy.rule(gate, @moonfuzzy.sugeno_constant("y", 8.0), weight).unwrap(),
      @moonfuzzy.rule(gate, @moonfuzzy.mamdani("y", "mid"), weight).unwrap(),
    ],
    @moonfuzzy.product_probabilistic_connective(),
  ).unwrap()
}

///|
test "an OR containing true saturates exactly on either side" {
  for i in 0..<101 {
    let b = i.to_double() / 100.0
    assert_eq(@moonfuzzy.or_probabilistic(1.0, b), 1.0)
    assert_eq(@moonfuzzy.or_probabilistic(b, 1.0), 1.0)
  }
}

///|
test "NOT of saturated OR must not fire Sugeno" {
  assert_true(
    numeric_system(true, 1.0).infer_sugeno([4.0])
    is Err(@moonfuzzy.NoFiredRule("y")),
  )
}

///|
test "NOT of saturated OR must stop the Mamdani batch" {
  assert_true(
    numeric_system(true, 1.0).infer_mamdani_batch([[3.0], [4.0]], 101)
    is Err(@moonfuzzy.NoFiredRule("y")),
  )
}

///|
test "saturated OR is covered at the maximum threshold" {
  assert_eq(
    numeric_system(false, 1.0).coverage([[4.0]], 1.0).unwrap().covered_samples,
    1,
  )
}

///|
test "probability aggregation must retain a full plateau under MOM" {
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [
    @moonfuzzy.triangle("on", 0.0, 4.0, 10.0).unwrap(),
  ]).unwrap()
  let op = @moonfuzzy.is_set("x", "on")
  let rect = @moonfuzzy.trapezoid("all", 0.0, 0.0, 10.0, 10.0).unwrap()
  let left = @moonfuzzy.left_shoulder("L", 5.0, 6.0).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [rect, left]).unwrap()
  let sys = @moonfuzzy.system(
    [x],
    [y],
    [
      @moonfuzzy.rule(op, @moonfuzzy.mamdani("y", "all"), 1.0).unwrap(),
      @moonfuzzy.rule(op, @moonfuzzy.mamdani("y", "L"), 0.4).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  let out = sys
    .infer_mamdani_with(
      [4.0],
      101,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.MeanOfMaximum,
    )
    .unwrap()[0]
  assert_true((out - 5.0).abs() < 1.0e-12)
}

///|
test "exact closed half-height endpoint survives clipping" {
  let t = @moonfuzzy.triangle("t", -5.0, 1.4, 3.0).unwrap()
  assert_eq(t.membership(-1.8), 0.5)
  assert_true(t.alpha_cut(0.5, -5.0, -1.8).unwrap() == Some((-1.8, -1.8)))
}

///|
test "interpolation preserves an actual nonzero Gaussian knot" {
  let t = @moonfuzzy.gaussian("t", 0.0, 1.0).unwrap()
  let curve = @moonfuzzy.sample_set(t, 0.0, 9.0, 2).unwrap()
  assert_true(curve.grades[1] > 0.0)
  assert_eq(
    curve.membership_at(curve.axis[1]).unwrap().unwrap(),
    curve.grades[1],
  )
}

///|
test "control: positive but tiny weights must remain active" {
  let m = numeric_system(false, 1.0e-18)
  assert_eq(m.infer_sugeno([4.0]).unwrap()[0], 8.0)
  assert_true((m.infer_mamdani([4.0], 101).unwrap()[0] - 5.0).abs() < 1.0e-12)
}

///|
test "control: no stale state after error and true zero stays zero" {
  let m = numeric_system(false, 1.0)
  assert_true(
    m.infer_sugeno_batch([[4.0], []]) is Err(@moonfuzzy.InputCount(1, 0)),
  )
  assert_true(m.infer_mamdani([0.0], 2) is Err(@moonfuzzy.NoFiredRule("y")))
  assert_eq(m.infer_sugeno([4.0]).unwrap()[0], 8.0)
  assert_true((m.infer_mamdani([4.0], 2).unwrap()[0] - 5.0).abs() < 1.0e-12)
}

///|
test "control: multiple outputs, linear and constant, repeated batch and diagnostics" {
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [
    @moonfuzzy.triangle("on", 0.0, 4.0, 10.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let z = @moonfuzzy.variable("z", 0.0, 20.0, []).unwrap()
  let op = @moonfuzzy.is_set("x", "on")
  let sys = @moonfuzzy.system(
    [x],
    [y, z],
    [
      @moonfuzzy.rule(op, @moonfuzzy.sugeno_linear("z", 2.0, [3.0]), 0.5).unwrap(),
      @moonfuzzy.rule(op, @moonfuzzy.sugeno_constant("y", 5.0), 1.0).unwrap(),
      @moonfuzzy.rule(op, @moonfuzzy.sugeno_constant("y", 9.0), 1.0).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  assert_eq(sys.infer_sugeno_batch([[4.0], [2.0], [4.0]]).unwrap(), [
    [7.0, 14.0],
    [7.0, 8.0],
    [7.0, 14.0],
  ])
  assert_eq(
    sys.sugeno_contributions("z", [2.0]).unwrap()[0].weighted_value,
    2.0,
  )
}

///|
test "polygon touching domain only at a vertical edge has no area at any offset" {
  for b in [-10.0, 0.0, 1.0, 10.0, 100.0] {
    let m = sampling_model(
      @moonfuzzy.triangle("t", b, b, b + 1.0).unwrap(),
      b - 10.0,
      b,
    )
    let n = sampling_model(
      @moonfuzzy.trapezoid("t", b - 2.0, b - 1.0, b, b).unwrap(),
      b,
      b + 10.0,
    )
    for model in [m, n] {
      assert_true(
        model.infer_mamdani([1.0], 101) is Err(@moonfuzzy.NoMembershipArea),
      )
      assert_eq(
        model
        .infer_mamdani_with(
          [1.0],
          2,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0],
        b,
      )
    }
  }
}

///|
test "negation retains representable sigmoid and Gaussian complements" {
  let s = @moonfuzzy.sigmoid("s", 4.0, 0.0).unwrap()
  let g = @moonfuzzy.gaussian("g", 0.0, 1.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [s, g]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  for
    (name, v, want) in [
      ("s", 10.0, 4.248354255291589e-18),
      ("g", 1.0e-9, 5.0e-19),
    ] {
    let a = @moonfuzzy.is_set("x", name)
    let op = @moonfuzzy.negate(@moonfuzzy.either(a, a))
    let m = @moonfuzzy.system(
      [x],
      [y],
      [@moonfuzzy.rule(op, @moonfuzzy.sugeno_constant("y", 8.0), 1.0).unwrap()],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    assert_true(
      (m.activations([v]).unwrap()[0].weighted_grade / want - 1.0).abs() <
      1.0e-12,
    )
    assert_eq(m.infer_sugeno([v]).unwrap()[0], 8.0)
  }
}

///|
test "a dominated rule adding many knots cannot shift a constant maximum" {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.trapezoid("all", 0.0, 0.0, 10.0, 10.0).unwrap(),
    @moonfuzzy.gaussian("tiny", 1.0, 0.02).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  for weight in [0.0, 1.0e-8, 0.25] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "all"), 1.0).unwrap(),
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "tiny"), weight).unwrap(),
      ],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    let trace = m
      .infer_mamdani_trace(
        [1.0],
        11,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap().outputs[0]
    assert_true(trace.aggregate_grades.iter().all(g => g == 1.0))
    assert_eq(trace.crisp_value, 5.0)
  }
}

///|
test "invalid resolution rejected even without rows" {
  let m = numeric_system(false, 1.0)
  assert_true(m.infer_mamdani_batch([], 1) is Err(@moonfuzzy.InvalidResolution))
  assert_true(m.infer_mamdani_batch([], 2) is Ok([]))
}

///|
test "an inactive overflowing linear consequent contributes exactly zero" {
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [
    @moonfuzzy.triangle("on", 0.0, 4.0, 10.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let m = @moonfuzzy.system(
    [x],
    [y],
    [
      @moonfuzzy.rule(on, @moonfuzzy.sugeno_constant("y", 8.0), 1.0).unwrap(),
      @moonfuzzy.rule(on, @moonfuzzy.sugeno_linear("y", 0.0, [1.0e308]), 0.0).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  assert_eq(m.infer_sugeno([4.0]).unwrap()[0], 8.0)
  assert_eq(m.sugeno_contributions("y", [4.0]).unwrap()[1].weighted_value, 0.0)
}

///|
test "a quarter-height cut includes the exact representable touching endpoint" {
  let a = @moonfuzzy.right_shoulder("a", -8.5, 9.6).unwrap()
  assert_eq(a.alpha_cut(0.25, -8.5, -3.975).unwrap(), Some((-3.975, -3.975)))
  assert_true(a.alpha_cut(0.25, -8.5, -3.9750000000000005).unwrap() is None)
}

///|
test "logit at the last representable alpha below one" {
  for slope in [1.0, -1.0] {
    let a = @moonfuzzy.sigmoid("a", slope, 0.0).unwrap()
    let (lo, hi) = a
      .alpha_cut(0.9999999999999999, -40.0, 40.0)
      .unwrap()
      .unwrap()
    let boundary = if slope > 0.0 { lo } else { -hi }
    // log(2^53 - 1)
    assert_true((boundary - 36.7368005696771).abs() < 1.0e-12)
    assert_true(a.alpha_cut(1.0, -40.0, 40.0).unwrap() is None)
  }
}

///|
test "minimum implication locates both ends of the maximum plateau on coarse grids" {
  let m = sampling_model(
    @moonfuzzy.triangle("asymmetric", 0.0, 2.0, 10.0).unwrap(),
    0.0,
    10.0,
  )
  for n in [2, 3, 11, 50] {
    let trace = m
      .infer_mamdani_trace(
        [0.5],
        n,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap().outputs[0]
    // At height 1/2 the maximum is attained on [1, 6].
    assert_true((trace.crisp_value - 3.5).abs() < 1.0e-12)
  }
}

///|
test "Gini must preserve representable minority mass and stay normalized" {
  let a = @moonfuzzy.singleton("one", 0.0).unwrap()
  let b = @moonfuzzy.sigmoid("tiny", 4.0, 10.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 10.0, [a, b]).unwrap()
  // For two labels the normalized Gini equals 4*p*q.
  let u = x.classify(0.0).unwrap().ambiguity
  assert_true((u / 1.6993417021166356e-17 - 1.0).abs() < 1.0e-12)
}

///|
test "probability union stays inside mathematical bounds even around half-ulp" {
  for
    a in [
      0.0, 1.0e-18, 1.0e-16, 1.0e-15, 0.1, 0.25, 0.6, 0.9999999999999999, 1.0,
    ] {
    for
      b in [
        0.0, 1.0e-18, 1.0e-16, 1.0e-15, 0.01, 0.5, 0.9, 0.9999999999999999, 1.0,
      ] {
      let v = @moonfuzzy.or_probabilistic(a, b)
      assert_true(v >= a && v >= b && v <= 1.0)
      assert_eq(v, @moonfuzzy.or_probabilistic(b, a))
    }
  }
}
