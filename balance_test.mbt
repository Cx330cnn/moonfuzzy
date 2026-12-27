///|
fn floor_controller(
  bg : @moonfuzzy.Antecedent,
  floor : Double,
  l : Double,
  r : Double,
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("temp", 0.0, 100.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 1.0).unwrap(),
    @moonfuzzy.gaussian("cold", 0.0, 4.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.trapezoid("L", 10.0, 10.0, 20.0, 20.0).unwrap(),
    @moonfuzzy.trapezoid("R", 80.0, 80.0, 90.0, 90.0).unwrap(),
    @moonfuzzy.trapezoid("base", 0.0, 0.0, 100.0, 100.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("temp", "on")
  @moonfuzzy.system(
    [x],
    [y],
    [
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), l).unwrap(),
      @moonfuzzy.rule(bg, @moonfuzzy.mamdani("y", "base"), floor).unwrap(),
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), r).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
}

///|
fn floor_median(sys : @moonfuzzy.System, n : Int32) -> Double {
  sys
  .infer_mamdani_with(
    [35.0],
    n,
    @moonfuzzy.minimum_implication(),
    @moonfuzzy.probabilistic_aggregation(),
    @moonfuzzy.Bisector,
  )
  .unwrap()[0]
}

///|
test "positive Gaussian floor between equal rectangles has a unique bisector" {
  let sys = floor_controller(@moonfuzzy.is_set("temp", "cold"), 1.0, 1.0, 1.0)
  for n in [1001, 101, 2] {
    assert_true((floor_median(sys, n) - 50.0).abs() < 1.0e-9)
  }
}

///|
test "exact binary floor preserves symmetry in the trace" {
  let sys = floor_controller(
    @moonfuzzy.is_set("temp", "on"),
    2.220446049250313e-16,
    1.0,
    1.0,
  )
  for n in [101, 1001, 2] {
    let trace = sys
      .infer_mamdani_trace(
        [35.0],
        n,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.probabilistic_aggregation(),
        @moonfuzzy.Bisector,
      )
      .unwrap()
    assert_true((trace.outputs[0].crisp_value - 50.0).abs() < 1.0e-9)
  }
}

///|
test "ordinary floor still has a unique median" {
  let m = floor_controller(@moonfuzzy.is_set("temp", "on"), 0.125, 1.0, 1.0)
  assert_true((floor_median(m, 101) - 50.0).abs() < 1.0e-9)
}

///|
test "zero floor keeps the earliest half-area location" {
  let m = floor_controller(@moonfuzzy.is_set("temp", "on"), 0.0, 1.0, 1.0)
  assert_eq(floor_median(m, 101), 20.0)
}

///|
test "one ulp changes the answer in opposite directions" {
  let on = @moonfuzzy.is_set("temp", "on")
  let left = floor_controller(
    on, 2.220446049250313e-16, 1.0, 0.9999999999999999,
  )
  let right = floor_controller(
    on, 2.220446049250313e-16, 0.9999999999999999, 1.0,
  )
  // The height difference after union is (1-floor)*2^-53. Divide the extra
  // area by 2*floor: shift = 2.5*(1-floor), so never force a tie.
  assert_true((floor_median(left, 101) - 47.5).abs() < 1.0e-9)
  assert_true((floor_median(right, 101) - 52.5).abs() < 1.0e-9)
}

///|
fn weighted_model(
  a : Double,
  b : Double,
  sets : Array[@moonfuzzy.FuzzySet],
  ws : Array[Double],
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.singleton("on", 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", a, b, sets).unwrap()
  let rules = sets.mapi((i, s) => {
    @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "on"),
      @moonfuzzy.mamdani("y", s.name),
      ws[i],
    ).unwrap()
  })
  @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
}

///|
test "a weak positive valley survives ramps and vertical walls" {
  for (a, b, c, d, w) in [(2.0, 5.0, 5.0, 9.0, 0.25), (3.0, 7.0, 7.0, 7.0, 0.3)] {
    let m = weighted_model(
      0,
      100,
      [
        @moonfuzzy.trapezoid("L", a, b, c, d).unwrap(),
        @moonfuzzy.trapezoid("R", 100 - d, 100 - c, 100 - b, 100 - a).unwrap(),
        @moonfuzzy.trapezoid("floor", 0, 0, 100, 100).unwrap(),
      ],
      [w, w, 1.0e-20],
    )
    for n in [2, 251] {
      let v = m
        .infer_mamdani_with(
          [1],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.Bisector,
        )
        .unwrap()[0]
      assert_true((v - 50).abs() < 1.0e-8)
    }
  }
}

///|
test "clipped closed cut must retain the attained grid threshold" {
  let rise = @moonfuzzy.right_shoulder("r", -1, 2).unwrap()
  let x = @moonfuzzy.sample_set(rise, 0, 1, 4).unwrap().axis[2]
  let h = rise.membership(x)
  assert_eq(x, 2.0 / 3.0)
  assert_eq(h, 5.0 / 9.0)
  let a = @moonfuzzy.sample_set(rise, -1, x, 2).unwrap().alpha_cut(h).unwrap()
  assert_eq(a, Some((x, x)))
  let above = (h.reinterpret_as_int64() + 1L).reinterpret_as_double()
  assert_eq(rise.alpha_cut(above, -1, x).unwrap(), None)
  let got = rise.alpha_cut(h, -1, x).unwrap()
  assert_eq(got, Some((x, x)))
}

///|
test "Sugeno opposite weighted products preserve residual and its sign" {
  let x = @moonfuzzy.variable("x", 0, 2, [@moonfuzzy.singleton("t", 1).unwrap()]).unwrap()
  let y = @moonfuzzy.variable("y", -100000001, 100000001, []).unwrap()
  let t = @moonfuzzy.is_set("x", "t")
  let n = 100000000.0
  let d = 134217728.0
  for scale in [1.0, 67108864.0] {
    let p = @moonfuzzy.rule(
      t,
      @moonfuzzy.sugeno_constant("y", (n - 1) * scale),
      (n + 1) / d,
    ).unwrap()
    let q = @moonfuzzy.rule(
      t,
      @moonfuzzy.sugeno_constant("y", -n * scale),
      n / d,
    ).unwrap()
    let r = @moonfuzzy.rule(
      t,
      @moonfuzzy.sugeno_constant("y", 0.5 * scale / d),
      1,
    ).unwrap()
    let expected = -0.5 * scale / (2 * n + 1 + d)
    let m = @moonfuzzy.system(
      [x],
      [y],
      [p, q, r],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    let terms = m.sugeno_contributions("y", [1]).unwrap()
    assert_eq(terms.map(a => a.firing_strength), [(n + 1) / d, n / d, 1])
    let got = m.infer_sugeno([1]).unwrap()[0]
    let batch = m.infer_sugeno_batch([[1]]).unwrap()[0][0]
    let rev = @moonfuzzy.system(
        [x],
        [y],
        [r, q, p],
        @moonfuzzy.min_max_connective(),
      )
      .unwrap()
      .infer_sugeno([1])
      .unwrap()[0]
    assert_true(
      (got / expected - 1).abs() < 1.0e-12 &&
      (batch / expected - 1).abs() < 1.0e-12 &&
      (rev / expected - 1).abs() < 1.0e-12,
    )
  }
}

///|
test "equal peaks by OR decomposition" {
  let x = @moonfuzzy.variable("x", 0, 2, [
    @moonfuzzy.sigmoid("s", -0.5, 0).unwrap(),
    @moonfuzzy.gaussian("g", 0, 1).unwrap(),
  ]).unwrap()
  let s = @moonfuzzy.is_set("x", "s")
  let g = @moonfuzzy.is_set("x", "g")
  let expanded = @moonfuzzy.either(@moonfuzzy.both(g, g), s)
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.gaussian("l", -1, 1).unwrap(),
    @moonfuzzy.gaussian("r", 11, 1).unwrap(),
  ]).unwrap()
  // With t = exp(-1/2), t*t + (1-t*t)*t/(1+t) = t.
  for a in [g, expanded] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
        @moonfuzzy.rule(g, @moonfuzzy.mamdani("y", "r"), 1).unwrap(),
      ],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for n in [2, 101, 1001] {
      let t = m
        .infer_mamdani_trace(
          [1],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()
      let out = t.outputs[0]
      let v = out.crisp_value
      assert_true((v - 5).abs() < 1.0e-10)
      assert_true(out.axis[1] > 1.0e-5)
    }
  }
}

///|
test "mirrored sigmoid landmarks on and off the base grid" {
  for k in [6.0] {
    let w = 0.7
    let m = weighted_model(
      0.0,
      10.0,
      [
        @moonfuzzy.sigmoid("a", -k, 2).unwrap(),
        @moonfuzzy.sigmoid("b", k, 8).unwrap(),
        @moonfuzzy.triangle("c", 0, 2, 4).unwrap(),
        @moonfuzzy.triangle("d", 6, 8, 10).unwrap(),
      ],
      [w, w, 0.8, 0.8],
    )
    for n in [2, 61, 101, 121, 1001] {
      let t = m
        .infer_mamdani_trace(
          [1],
          n,
          @moonfuzzy.product_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap().outputs[0]
      let v = t.crisp_value
      assert_true((v - 5).abs() < 1.0e-10)
    }
  }
}

///|
test "translation and scaling of narrow plateaus preserve both kinds of median" {
  for
    (o, a, b, c, d) in [
      (10000.0, 10004.2, 10004.3, 10089.0, 10089.1),
      (0.0, 4.0, 4.001, 89.0, 89.001),
    ] {
    for bg in [0.0, 1.0e-18, 1.0e-14] {
      let m = weighted_model(
        o,
        o + 120,
        [
          @moonfuzzy.trapezoid("L", a, a, b, b).unwrap(),
          @moonfuzzy.trapezoid("R", c, c, d, d).unwrap(),
          @moonfuzzy.trapezoid("floor", o, o, o + 120, o + 120).unwrap(),
        ],
        [1, 1, bg],
      )
      for n in [2, 101] {
        let v = m
          .infer_mamdani_with(
            [1],
            n,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.Bisector,
          )
          .unwrap()[0]
        let expected = if bg == 0.0 { b } else { o + 60 }
        assert_true((v - expected).abs() < 1.0e-9)
      }
    }
  }
}

///|
test "a coincident sigmoid landmark does not displace a minimum cut" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.gaussian("g", 1, 1).unwrap(),
    @moonfuzzy.sigmoid("s", -0.5, 0).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "s")
  let b = @moonfuzzy.is_set("x", "g")
  let other = @moonfuzzy.both(@moonfuzzy.both(b, b), @moonfuzzy.negate(a))

  for sigma in [0.25, 0.42, 0.49] {
    let sets = [
      @moonfuzzy.sigmoid("A", -3 / sigma, 2).unwrap(),
      @moonfuzzy.sigmoid("B", 3 / sigma, 8).unwrap(),
    ]
    let y = @moonfuzzy.variable("y", 0, 10, sets).unwrap()
    for w in [1.0] {
      for n in [2, 41] {
        for
          (l, r, side) in [
            (w, w, 0),
            (w, w * 0.9999999999999999, -1),
            (w * 0.9999999999999999, w, 1),
          ] {
          let m = @moonfuzzy.system(
            [x],
            [y],
            [
              @moonfuzzy.rule(other, @moonfuzzy.mamdani("y", "A"), l).unwrap(),
              @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "B"), r).unwrap(),
            ],
            @moonfuzzy.product_probabilistic_connective(),
          ).unwrap()
          let out = m
            .infer_mamdani_with(
              [2],
              n,
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.probabilistic_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          if side == 0 {
            assert_true((out - 5).abs() < 1.0e-7)
          } else {
            assert_true((out - 5) * side.to_double() > 0)
          }
        }
      }
    }
  }
}

///|
test "nested cancellation in a linear consequent keeps the small residual" {
  let on = @moonfuzzy.singleton("on", 1.0).unwrap()
  let vars = ["a", "b", "c", "d", "e"].map(name => {
    @moonfuzzy.variable(name, 0.0, 2.0, [on]).unwrap()
  })
  let active = @moonfuzzy.is_set("a", "on")
  let y = @moonfuzzy.variable("y", -2.0, 2.0, []).unwrap()
  let input = [1.0, 1.0, 1.0, 1.0, 1.0]
  for t in [18014398509481984.0, 1.0e150] {
    for residual in [1.0, -1.0] {
      for
        coeffs in [
          [t * t, t, residual, -t, -t * t],
          [t * t, -t * t, t, -t, residual],
        ] {
        let rule = @moonfuzzy.rule(
          active,
          @moonfuzzy.sugeno_linear("y", 0.0, coeffs),
          1.0,
        ).unwrap()
        let model = @moonfuzzy.system(
          vars,
          [y],
          [rule],
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        let detail = model.sugeno_contributions("y", input).unwrap()[0]
        assert_eq(model.infer_sugeno(input).unwrap()[0], residual)
        assert_eq(model.infer_sugeno_batch([input]).unwrap()[0][0], residual)
        assert_eq(detail.consequent_value, residual)
        assert_eq(detail.weighted_value, residual)
      }
    }
  }
}

///|
test "Sugeno cancellation reconstructs the full weighted premise" {
  // (1/d) * (d/base) = 1/base exactly, even when 1/d is not a Double.
  let k = 4503599627370496.0
  let y = @moonfuzzy.variable("y", -k, k, []).unwrap()
  let a = @moonfuzzy.is_set("x", "r")
  let b = @moonfuzzy.is_set("x", "t")
  for (d, base) in [(3.0, 4.0), (5.0, 8.0), (7.0, 8.0), (9.0, 16.0)] {
    let x = @moonfuzzy.variable("x", 0.0, base, [
      @moonfuzzy.right_shoulder("r", 0.0, d).unwrap(),
      @moonfuzzy.triangle("t", 0.0, base, 2.0 * base).unwrap(),
    ]).unwrap()
    let pos = @moonfuzzy.rule(a, @moonfuzzy.sugeno_constant("y", k), d / base).unwrap()
    let neg = @moonfuzzy.rule(b, @moonfuzzy.sugeno_constant("y", -k), 1.0).unwrap()
    for
      conn in [
        @moonfuzzy.min_max_connective(),
        @moonfuzzy.product_probabilistic_connective(),
      ] {
      for residual in [0.0, 0.125, -0.125] {
        let small = @moonfuzzy.rule(
          b,
          @moonfuzzy.sugeno_constant("y", residual),
          1.0,
        ).unwrap()
        for
          rules in (if residual == 0.0 {
            [[pos, neg], [neg, pos]]
          } else {
            [[pos, neg, small], [small, neg, pos]]
          }) {
          let model = @moonfuzzy.system([x], [y], rules, conn).unwrap()
          let trace = model.sugeno_contributions("y", [1.0]).unwrap()
          for item in trace {
            assert_eq(item.firing_strength, 1.0 / base)
            assert_eq(item.weighted_value, item.consequent_value / base)
          }
          let expected = residual / 3.0
          assert_eq(model.infer_sugeno([1.0]).unwrap()[0], expected)
          assert_eq(model.infer_sugeno_batch([[1.0]]).unwrap()[0][0], expected)
        }
      }
    }
  }
}
