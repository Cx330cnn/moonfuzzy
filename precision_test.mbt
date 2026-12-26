///|
test "bisector compares equal masses before rounding separate trapezoids" {
  // Both triangles have area 3h, but their bases split as 1+5 and 3+3.
  for h in [0.1, 0.2, 0.3, 0.5, 0.7, 1.0] {
    let g = [0.0, h, 0.0, 0.0, h, 0.0]
    for
      axis in [
        [0.0, 1.0, 6.0, 94.0, 97.0, 100.0],
        [0.0, 3.0, 6.0, 94.0, 99.0, 100.0],
      ] {
      assert_eq(@moonfuzzy.defuzzify_bisector(axis, g).unwrap(), 6.0)
    }
  }
}

///|
test "bisector honors one representable step of unequal mass across a gap" {
  let x = [0.0, 1.0, 2.0, 98.0, 99.0, 100.0]
  let h = 0.5000000000000001
  let right = @moonfuzzy.defuzzify_bisector(x, [0.0, 0.5, 0.0, 0.0, h, 0.0]).unwrap()
  let left = @moonfuzzy.defuzzify_bisector(x, [0.0, h, 0.0, 0.0, 0.5, 0.0]).unwrap()
  assert_true(right >= 98.0 && right < 99.0)
  assert_true(left > 1.0 && left <= 2.0)
}

///|
fn twin_peaks() -> @moonfuzzy.LinguisticVariable {
  @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.triangle("L", 0.0, 1.0, 6.0).unwrap(),
    @moonfuzzy.triangle("R", 94.0, 97.0, 100.0).unwrap(),
  ]).unwrap()
}

///|
fn peak_controller(
  left : @moonfuzzy.Antecedent,
  right : @moonfuzzy.Antecedent,
  c : @moonfuzzy.Connective,
  w : Double,
  reverse : Bool,
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0.0, 2000.0, [
    @moonfuzzy.right_shoulder("full", 0.0, 1.0).unwrap(),
    @moonfuzzy.sigmoid("tail", 1.0, 0.0).unwrap(),
    @moonfuzzy.sigmoid("fast", 2.0, 0.0).unwrap(),
    @moonfuzzy.sigmoid("down", -1.0, 0.0).unwrap(),
  ]).unwrap()
  let l = @moonfuzzy.rule(left, @moonfuzzy.mamdani("y", "L"), w).unwrap()
  let r = @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "R"), w).unwrap()
  @moonfuzzy.system(
    [x],
    [twin_peaks()],
    if reverse {
      [r, l]
    } else {
      [l, r]
    },
    c,
  ).unwrap()
}

///|
test "bisector of disjoint linear ramps is independent of redundant grid knots" {
  let on = @moonfuzzy.is_set("x", "full")
  for h in [0.1, 0.2, 0.7, 1.0] {
    let m = peak_controller(on, on, @moonfuzzy.min_max_connective(), h, false)
    for n in [2, 3, 11, 51, 101, 201, 257, 312] {
      for
        a in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        let p = @moonfuzzy.product_implication()
        assert_eq(
          m.infer_mamdani_with([1.0], n, p, a, @moonfuzzy.Bisector).unwrap()[0],
          6.0,
        )
        assert_eq(
          m.infer_mamdani_trace([1.0], n, p, a, @moonfuzzy.Bisector).unwrap().outputs[0].crisp_value,
          6.0,
        )
      }
    }
  }
}

///|
test "sigmoid at 37 still has a representable shortfall from one" {
  let s = @moonfuzzy.sigmoid("s", 1.0, 0.0).unwrap()
  assert_eq(s.membership(37.0), 0.9999999999999999)
  assert_eq(s.membership(37.0), 1.0 - s.membership(-37.0))
}

///|
fn check_peak(
  m : @moonfuzzy.System,
  t : Double,
  expected : Double,
) -> Unit raise Error {
  for p in [@moonfuzzy.product_implication(), @moonfuzzy.minimum_implication()] {
    for
      a in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      let v = m
        .infer_mamdani_with([t], 11, p, a, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0]
      assert_eq(v, expected)
      assert_eq(
        m.infer_mamdani_trace([t], 11, p, a, @moonfuzzy.MeanOfMaximum).unwrap().outputs[0].crisp_value,
        v,
      )
    }
  }
}

///|
test "a rounded sigmoid firing cannot tie a genuinely saturated rule" {
  let on = @moonfuzzy.is_set("x", "full")
  let tail = @moonfuzzy.is_set("x", "tail")
  for reverse in [true, false] {
    let m = peak_controller(
      tail,
      on,
      @moonfuzzy.min_max_connective(),
      1.0,
      reverse,
    )
    for t in [30.0, 36.0, 37.0, 40.0, 50.0, 1000.0] {
      check_peak(m, t, 97.0)
    }
  }
}

///|
test "MOM distinguishes two rounded tails and preserves a genuine tie" {
  let tail = @moonfuzzy.is_set("x", "tail")
  let fast = @moonfuzzy.is_set("x", "fast")
  let down = @moonfuzzy.negate(@moonfuzzy.is_set("x", "down"))
  let c = @moonfuzzy.min_max_connective()
  for t in [40.0, 1000.0] {
    check_peak(peak_controller(down, fast, c, 1.0, false), t, 97.0)
    check_peak(peak_controller(fast, tail, c, 1.0, true), t, 1.0)
    check_peak(peak_controller(down, tail, c, 1.0, false), t, 49.0)
  }
}

///|
test "compound antecedents keep peak order through De Morgan and probability norms" {
  let a = @moonfuzzy.is_set("x", "tail")
  let b = @moonfuzzy.is_set("x", "fast")
  let on = @moonfuzzy.is_set("x", "full")
  for
    c in [
      @moonfuzzy.min_max_connective(),
      @moonfuzzy.product_probabilistic_connective(),
    ] {
    check_peak(
      peak_controller(@moonfuzzy.both(a, on), b, c, 1.0, false),
      50.0,
      97.0,
    )
    check_peak(
      peak_controller(a, @moonfuzzy.either(a, b), c, 1.0, false),
      50.0,
      97.0,
    )
    let via_not = @moonfuzzy.negate(
      @moonfuzzy.either(@moonfuzzy.negate(a), @moonfuzzy.negate(on)),
    )
    check_peak(peak_controller(via_not, on, c, 1.0, false), 50.0, 97.0)
  }
}

///|
test "equal nonunit rule weights do not erase a rounded antecedent difference" {
  let m = peak_controller(
    @moonfuzzy.is_set("x", "tail"),
    @moonfuzzy.is_set("x", "full"),
    @moonfuzzy.min_max_connective(),
    0.5,
    false,
  )
  check_peak(m, 50.0, 97.0)
}

///|
test "a rounded firing still clips increasing and decreasing sigmoid consequents" {
  let x = @moonfuzzy.variable("x", 0.0, 1000.0, [
    @moonfuzzy.sigmoid("s", 1.0, 0.0).unwrap(),
  ]).unwrap()
  let r = @moonfuzzy.rule(
    @moonfuzzy.is_set("x", "s"),
    @moonfuzzy.mamdani("y", "s"),
    1.0,
  ).unwrap()
  for slope in [1.0, -1.0] {
    let c = if slope > 0.0 { 0.0 } else { 100.0 }
    let y = @moonfuzzy.variable("y", 0.0, 100.0, [
      @moonfuzzy.sigmoid("s", slope, c).unwrap(),
    ]).unwrap()
    let m = @moonfuzzy.system([x], [y], [r], @moonfuzzy.min_max_connective()).unwrap()
    for t in [40.0, 50.0, 60.0, 100.0, 101.0, 1000.0] {
      // min(sigma(t), sigma(y)) has its plateau on [t,100] if t <= 100.
      let peak = if slope > 0.0 { 100.0 } else { 0.0 }
      let expected = if t >= 100.0 {
        peak
      } else {
        peak - slope * (100.0 - t) / 2.0
      }
      for
        a in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        let v = m
          .infer_mamdani_with(
            [t],
            3,
            @moonfuzzy.minimum_implication(),
            a,
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()[0]
        assert_eq(v, expected)
        assert_eq(
          m
          .infer_mamdani_with(
            [t],
            3,
            @moonfuzzy.product_implication(),
            a,
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()[0],
          peak,
        )
      }
    }
  }
}

///|
test "bisector rescales both dimensions of a subnormal rectangle" {
  let tiny = 1L.reinterpret_as_double()
  assert_eq(
    @moonfuzzy.defuzzify_bisector([0.0, 2.0 * tiny], [tiny, tiny]).unwrap(),
    tiny,
  )
}

///|
test "bisector balances clipped ramps like their equivalent trapezoids" {
  let x = @moonfuzzy.variable("x", 0.0, 100.0, [
    @moonfuzzy.right_shoulder("full", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "full")
  let inf = @moonfuzzy.min_max_connective()
  let prod = @moonfuzzy.product_implication()
  let clip = @moonfuzzy.minimum_implication()
  let mx = @moonfuzzy.maximum_aggregation()
  let pr = @moonfuzzy.probabilistic_aggregation()
  let l = @moonfuzzy.mamdani("y", "L")
  let r = @moonfuzzy.mamdani("y", "R")
  let y = @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.triangle("L", 0.0, 3.0, 6.0).unwrap(),
    @moonfuzzy.triangle("R", 94.0, 95.0, 100.0).unwrap(),
  ]).unwrap()
  let z = @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.trapezoid("L", 0.0, 1.5, 4.5, 6.0).unwrap(),
    @moonfuzzy.trapezoid("R", 94.0, 94.5, 97.5, 100.0).unwrap(),
  ]).unwrap()
  let rules = [
    @moonfuzzy.rule(on, l, 0.5).unwrap(),
    @moonfuzzy.rule(on, r, 0.5).unwrap(),
  ]
  let a = @moonfuzzy.system([x], [y], rules, inf).unwrap()
  let b = @moonfuzzy.system([x], [z], rules, inf).unwrap()
  for n in [201, 401, 801, 1601, 2, 11] {
    for agg in [mx, pr] {
      let t = a
        .infer_mamdani_trace([1.0], n, clip, agg, @moonfuzzy.Bisector)
        .unwrap()
      let u = b
        .infer_mamdani_trace([1.0], n, prod, agg, @moonfuzzy.Bisector)
        .unwrap()
      let s = t.outputs[0]
      let q = u.outputs[0]
      let same = s.axis == q.axis &&
        s.aggregate_grades == q.aggregate_grades &&
        t.contributions[0].implied_grades == u.contributions[0].implied_grades &&
        t.contributions[1].implied_grades == u.contributions[1].implied_grades
      let alt = a
        .infer_mamdani_with([1.0], n, clip, agg, @moonfuzzy.Bisector)
        .unwrap()[0]
      let other = b
        .infer_mamdani_with([1.0], n, prod, agg, @moonfuzzy.Bisector)
        .unwrap()[0]
      if n >= 201 {
        assert_true(same)
      }
      assert_eq(s.crisp_value, 6.0)
      assert_eq(q.crisp_value, 6.0)
      assert_eq(alt, 6.0)
      assert_eq(other, 6.0)
    }
  }
}

///|
test "probability union preserves strict peak order, mirror symmetry and ties" {
  let x = @moonfuzzy.variable("x", 0.0, 100.0, [
    @moonfuzzy.right_shoulder("full", 0.0, 1.0).unwrap(),
    @moonfuzzy.sigmoid("tail", 1.0, 0.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "full")
  let st = @moonfuzzy.is_set("x", "tail")
  let inf = @moonfuzzy.min_max_connective()
  let prod = @moonfuzzy.product_implication()
  let pr = @moonfuzzy.probabilistic_aggregation()
  let l = @moonfuzzy.mamdani("y", "L")
  let r = @moonfuzzy.mamdani("y", "R")
  let u = @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.triangle("L", 0.0, 2.0, 4.0).unwrap(),
    @moonfuzzy.triangle("R", 96.0, 98.0, 100.0).unwrap(),
  ]).unwrap()
  let first = @moonfuzzy.rule(st, l, 0.5).unwrap()
  let second = @moonfuzzy.rule(on, r, 0.5).unwrap()
  let third = @moonfuzzy.rule(on, l, 0.5).unwrap()
  let mirror = @moonfuzzy.rule(st, r, 0.5).unwrap()
  let strict = @moonfuzzy.rule(on, l, 0.49999999999999994).unwrap()
  let mut j = 0
  for
    rs in [
      [first, second, third, second],
      [second, third, second, first],
      [third, mirror, third, second],
      [third, second, third, second],
      [strict, second, third, second],
    ] {
    let sys = @moonfuzzy.system([x], [u], rs, inf).unwrap()
    let expected = [98.0, 98.0, 2.0, 50.0, 98.0][j]
    for v in [36.0, 50.0, 1000.0] {
      for p in [prod, @moonfuzzy.minimum_implication()] {
        for n in [2, 11, 101, 1001] {
          let t = sys
            .infer_mamdani_trace([v], n, p, pr, @moonfuzzy.MeanOfMaximum)
            .unwrap()
          assert_eq(t.outputs[0].crisp_value, expected)
          assert_eq(
            sys
            .infer_mamdani_with([v], n, p, pr, @moonfuzzy.MeanOfMaximum)
            .unwrap()[0],
            expected,
          )
        }
      }
    }
    j = j + 1
  }
}

///|
test "bisector ignores order and fully covered weaker ramps" {
  let x = @moonfuzzy.variable("x", 0.0, 1.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let y = @moonfuzzy.variable("y", 0.0, 100.0, [
    @moonfuzzy.triangle("L", 0.0, 3.0, 6.0).unwrap(),
    @moonfuzzy.triangle("D", 0.0, 3.0, 5.0).unwrap(),
    @moonfuzzy.triangle("R", 94.0, 97.0, 100.0).unwrap(),
  ]).unwrap()
  let min = @moonfuzzy.minimum_implication()
  let max = @moonfuzzy.maximum_aggregation()
  for (h, g) in [(0.5, 0.25), (1.0, 0.5), (0.75, 0.5), (0.3, 0.1)] {
    let a = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), h).unwrap()
    let b = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), h).unwrap()
    for name in ["L", "D"] {
      let w = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", name), g).unwrap()
      for rules in [[w, a, b], [b, a, w], [a, b]] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        for n in [2, 101, 1001] {
          let t = m
            .infer_mamdani_trace([1.0], n, min, max, @moonfuzzy.Bisector)
            .unwrap()
          assert_eq(t.outputs[0].crisp_value, 6.0)
          assert_eq(
            m
            .infer_mamdani_with([1.0], n, min, max, @moonfuzzy.Bisector)
            .unwrap()[0],
            6.0,
          )
        }
      }
    }
  }
}

///|
test "MOM retains true widths for translated, nearly point-sized plateaus" {
  let x = @moonfuzzy.variable("x", 0.0, 100.0, [
    @moonfuzzy.sigmoid("tail", 1.0, 0.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "tail")
  let a = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), 1.0).unwrap()
  let b = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), 1.0).unwrap()
  for (radius, expected) in [(2.0, 50.0), (1.0, 34.0)] {
    let y = @moonfuzzy.variable("y", 0.0, 100.0, [
      @moonfuzzy.triangle("L", 0.0, 2.0, 4.0).unwrap(),
      @moonfuzzy.triangle("R", 98.0 - radius, 98.0, 98.0 + radius).unwrap(),
    ]).unwrap()
    for rules in [[a, b], [b, a], [b, a, a, b]] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for value in [30.0, 32.0, 34.0, 36.0, 37.0, 38.0, 50.0] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          for n in [2, 101] {
            let result = m
              .infer_mamdani_with(
                [value],
                n,
                @moonfuzzy.minimum_implication(),
                agg,
                @moonfuzzy.MeanOfMaximum,
              )
              .unwrap()[0]
            assert_true((result - expected).abs() < 1.0e-10)
          }
        }
      }
    }
  }
}

///|
test "bisector assigns no fictitious area to vertical jumps" {
  let x = @moonfuzzy.variable("x", 0.0, 1.0, [
    @moonfuzzy.right_shoulder("on", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let a = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), 1.0).unwrap()
  let b = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), 1.0).unwrap()
  for k in [1.0, 3.0] {
    let y = @moonfuzzy.variable("y", 0.0, 100.0, [
      @moonfuzzy.triangle("L", 1.0, k, 3.0).unwrap(),
      @moonfuzzy.triangle("R", 91.0, 90.0 + k, 93.0).unwrap(),
    ]).unwrap()
    let m = @moonfuzzy.system([x], [y], [a, b], @moonfuzzy.min_max_connective()).unwrap()
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      for n in [2, 11, 101, 1001] {
        assert_eq(
          m
          .infer_mamdani_with(
            [1.0],
            n,
            @moonfuzzy.minimum_implication(),
            agg,
            @moonfuzzy.Bisector,
          )
          .unwrap()[0],
          3.0,
        )
      }
    }
  }
}
