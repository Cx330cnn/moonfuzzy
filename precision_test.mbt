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

///|
test "bisector integrates both exposed slopes at a shared peak regardless of labels" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let mx = @moonfuzzy.maximum_aggregation()
  let model = (a : String, b : String) => {
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.triangle(a, 0, 3, 6).unwrap(),
      @moonfuzzy.triangle(b, 1, 3, 7).unwrap(),
      @moonfuzzy.triangle("R", 93, 96, 100).unwrap(),
    ]).unwrap()
    let rules = [a, b, "R"].map(s => {
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s), 1).unwrap()
    })
    @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
  }
  let base = model("A", "B")
  let renamed = model("Z", "B")
  // The envelope (0,3,7) and its translate each have area 7/2.
  for
    imp in [@moonfuzzy.minimum_implication(), @moonfuzzy.product_implication()] {
    for n in [2, 11, 21, 51, 101, 201, 401, 1001] {
      let first = base
        .infer_mamdani_trace([1], n, imp, mx, @moonfuzzy.Bisector)
        .unwrap()
      let next = renamed
        .infer_mamdani_trace([1], n, imp, mx, @moonfuzzy.Bisector)
        .unwrap()
      assert_true(first.outputs[0].axis == next.outputs[0].axis)
      assert_true(
        first.outputs[0].aggregate_grades == next.outputs[0].aggregate_grades,
      )
      for i in 0..<3 {
        assert_true(
          first.contributions[i].implied_grades ==
          next.contributions[i].implied_grades,
        )
      }
      assert_eq(first.outputs[0].crisp_value, 7.0)
      assert_eq(next.outputs[0].crisp_value, 7.0)
      assert_eq(
        renamed
        .infer_mamdani_with([1], n, imp, mx, @moonfuzzy.Bisector)
        .unwrap()[0],
        7.0,
      )
    }
  }
}

///|
test "bisector is invariant under equivalent decompositions of a triangular envelope" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let mx = @moonfuzzy.maximum_aggregation()
  for (a, b) in [(4.0, 2.0), (5.0, 1.0), (3.0, 3.0)] {
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.triangle("left", 0, 3, a).unwrap(),
      @moonfuzzy.triangle("right", b, 3, 6).unwrap(),
      @moonfuzzy.triangle("other", 94, 97, 100).unwrap(),
    ]).unwrap()
    for h in [1.0, 0.5, 0.3] {
      let rules = ["left", "right", "other"].map(s => {
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s), h).unwrap()
      })
      for order in [rules, [rules[2], rules[1], rules[0]]] {
        let model = @moonfuzzy.system(
          [x],
          [y],
          order,
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        for
          imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for n in [2, 101, 401] {
            assert_eq(
              model
              .infer_mamdani_with([1], n, imp, mx, @moonfuzzy.Bisector)
              .unwrap()[0],
              6.0,
            )
          }
        }
      }
    }
  }
}

///|
fn check_mom_at(
  model : @moonfuzzy.System,
  x : Double,
  n : Int32,
  expected : Double,
) -> Unit raise {
  for
    imp in [@moonfuzzy.product_implication(), @moonfuzzy.minimum_implication()] {
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      let v = model
        .infer_mamdani_with([x], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0]
      let tr = model
        .infer_mamdani_trace([x], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()
      assert_eq(v, tr.outputs[0].crisp_value)
      assert_true((v - expected).abs() < 1.0e-12)
    }
  }
}

///|
test "mirror shoulders meeting the domain at the firing level keep equal peak weights" {
  let on = @moonfuzzy.is_set("x", "on")
  let rules = ["L", "R"].map(s => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s), 1).unwrap()
  })
  for (a, b) in [(1.0, 3.0), (2.0, 3.0), (3.0, 7.0), (4.0, 7.0)] {
    let x = @moonfuzzy.variable("x", 0, b, [
      @moonfuzzy.right_shoulder("on", 0, b).unwrap(),
    ]).unwrap()
    for d in [0.0, 3.0, -5.0, -10.0] {
      let y = @moonfuzzy.variable("y", d, d + 10, [
        @moonfuzzy.left_shoulder("L", d + a - b, d + a).unwrap(),
        @moonfuzzy.right_shoulder("R", d + 10 - a, d + 10 - a + b).unwrap(),
      ]).unwrap()
      let model = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 101, 1001] {
        check_mom_at(model, a, n, d + 5)
      }
    }
  }
}

///|
test "integer parameters, regrouping three product-AND clauses must retain equal heights" {
  let x = @moonfuzzy.variable("x", 0.0, 5.0, [
    @moonfuzzy.right_shoulder("A", 1.0, 4.0).unwrap(),
    @moonfuzzy.right_shoulder("B", 0.0, 4.0).unwrap(),
    @moonfuzzy.right_shoulder("C", 0.0, 5.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.triangle("L", 0.0, 2.0, 4.0).unwrap(),
    @moonfuzzy.triangle("R", 6.0, 8.0, 10.0).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "A")
  let b = @moonfuzzy.is_set("x", "B")
  let c = @moonfuzzy.is_set("x", "C")
  let p = @moonfuzzy.both(@moonfuzzy.both(a, b), c)
  let q = @moonfuzzy.both(a, @moonfuzzy.both(b, c))
  let r = @moonfuzzy.both(c, @moonfuzzy.both(b, a))
  let u = @moonfuzzy.either(@moonfuzzy.either(a, b), c)
  let v = @moonfuzzy.either(b, @moonfuzzy.either(c, a))
  for
    (lhs, rhs) in [
      (p, q),
      (q, p),
      (p, r),
      (u, v),
      (@moonfuzzy.negate(u), @moonfuzzy.negate(v)),
    ] {
    let rules = [
      @moonfuzzy.rule(lhs, @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
      @moonfuzzy.rule(rhs, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
    ]
    let model = @moonfuzzy.system(
      [x],
      [y],
      rules,
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    let act = model.activations([3]).unwrap()
    assert_eq(act[0].weighted_grade, act[1].weighted_grade)
    check_mom_at(model, 3, 101, 5)
  }
}

///|
test "product-AND folding a constant half into rule weight preserves peak order" {
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.triangle("L", 0.0, 2.0, 4.0).unwrap(),
    @moonfuzzy.triangle("R", 6.0, 8.0, 10.0).unwrap(),
  ]).unwrap()
  for slope in [30.0, 37.0, 38.0, 40.0] {
    let x = @moonfuzzy.variable("x", 0.0, 2.0, [
      @moonfuzzy.sigmoid("tail", slope, 0.0).unwrap(),
      @moonfuzzy.right_shoulder("half", 0.0, 2.0).unwrap(),
    ]).unwrap()
    let tail = @moonfuzzy.is_set("x", "tail")
    let half = @moonfuzzy.is_set("x", "half")
    let left = @moonfuzzy.mamdani("y", "L")
    let right = @moonfuzzy.rule(half, @moonfuzzy.mamdani("y", "R"), 1.0).unwrap()
    let lhs = @moonfuzzy.rule(@moonfuzzy.both(tail, half), left, 1.0).unwrap()
    let rhs = @moonfuzzy.rule(tail, left, 0.5).unwrap()
    let conn = @moonfuzzy.product_probabilistic_connective()
    let a = @moonfuzzy.system([x], [y], [lhs, right], conn).unwrap()
    let b = @moonfuzzy.system([x], [y], [rhs, right], conn).unwrap()
    check_mom_at(a, 1, 101, 8)
    check_mom_at(b, 1, 101, 8)
  }
}

///|
test "a saturated probabilistic union preserves the bisector across vertical edges" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.trapezoid("L", 0, 0, 6, 6).unwrap(),
    @moonfuzzy.trapezoid("R", 90, 90, 96, 96).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let l = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), 1).unwrap()
  let r = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), 1).unwrap()
  let weak = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), 0.25).unwrap()
  let evaluate = (rules : Array[@moonfuzzy.Rule]) => {
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    m
    .infer_mamdani_trace(
      [1],
      101,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.Bisector,
    )
    .unwrap().outputs[0]
  }
  let a = evaluate([l, r])
  let b = evaluate([l, r, weak])
  assert_true(a.axis == b.axis && a.aggregate_grades == b.aggregate_grades)
  assert_eq(a.crisp_value, 6.0)
  assert_eq(b.crisp_value, a.crisp_value)
}

///|
test "bisector of identical stairs above a nonzero baseline translates with the domain" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let pos = (t : Double, n : Int32, agg : @moonfuzzy.Aggregation) => {
    let rect = (s : String, a : Double, b : Double) => {
      @moonfuzzy.trapezoid(s, t + a, t + a, t + b, t + b).unwrap()
    }
    let y = @moonfuzzy.variable("y", t, t + 100, [
      rect("L", 0, 6),
      rect("H", 2, 4),
      rect("R", 90, 96),
      rect("J", 92, 94),
    ]).unwrap()
    let rules = [("L", 0.25), ("H", 1.0), ("R", 0.25), ("J", 1.0)].map(p => {
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("y", p.0),
        p.1,
      ).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    m
    .infer_mamdani_with(
      [1],
      n,
      @moonfuzzy.minimum_implication(),
      agg,
      @moonfuzzy.Bisector,
    )
    .unwrap()[0] -
    t
  }
  for t in [0.0, 128.0, -100.0] {
    for n in [2, 11, 101, 1001] {
      assert_eq(pos(t, n, @moonfuzzy.maximum_aggregation()), 6.0)
      assert_eq(pos(t, n, @moonfuzzy.probabilistic_aggregation()), 6.0)
    }
  }
}

///|
test "an exposed ramp ends at its actual height underneath a vertical step" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("a", 0, 5, 8).unwrap(),
    @moonfuzzy.trapezoid("b", 3, 3, 5, 5).unwrap(),
    @moonfuzzy.triangle("c", 90, 95, 98).unwrap(),
    @moonfuzzy.trapezoid("d", 93, 93, 95, 95).unwrap(),
  ]).unwrap()
  let rules = ["a", "b", "c", "d"].map(s => {
    @moonfuzzy.rule(@moonfuzzy.is_set("x", "on"), @moonfuzzy.mamdani("y", s), 1).unwrap()
  })
  let model = @moonfuzzy.system(
    [x],
    [y],
    rules,
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  for
    agg in [
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.probabilistic_aggregation(),
    ] {
    for n in [2, 101, 1001] {
      assert_eq(
        model
        .infer_mamdani_with(
          [1],
          n,
          @moonfuzzy.minimum_implication(),
          agg,
          @moonfuzzy.Bisector,
        )
        .unwrap()[0],
        8.0,
      )
    }
  }
}

///|
test "neutral terms and an equivalent rule weight preserve product peak ties" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 10).unwrap(),
    @moonfuzzy.right_shoulder("b", -1, 9).unwrap(),
    @moonfuzzy.right_shoulder("c", -2, 8).unwrap(),
    @moonfuzzy.right_shoulder("z", 1, 2).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.triangle("l", 0, 2, 4).unwrap(),
    @moonfuzzy.triangle("r", 6, 8, 10).unwrap(),
  ]).unwrap()
  let ab = @moonfuzzy.both(
    @moonfuzzy.is_set("x", "a"),
    @moonfuzzy.is_set("x", "b"),
  )
  let c = @moonfuzzy.is_set("x", "c")
  let z = @moonfuzzy.is_set("x", "z")
  let abc = @moonfuzzy.both(ab, c)
  let neutral = @moonfuzzy.both(@moonfuzzy.either(ab, z), c)
  for (front, w) in [(neutral, 1.0), (ab, 0.3)] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(abc, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
        @moonfuzzy.rule(front, @moonfuzzy.mamdani("y", "r"), w).unwrap(),
      ],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    let act = m.activations([1]).unwrap()
    assert_eq(act[0].weighted_grade, act[1].weighted_grade)
    check_mom_at(m, 1, 101, 5)
  }
}

///|
// Both lobes have the same base width and are translations of each other.
// With an affine ramp t and a constant floor w, S(t,w)=w+(1-w)t.
fn floor_model(
  left : Double,
  right : Double,
  peak : Double,
  extra : Bool,
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 0, 2, 6).unwrap(),
    @moonfuzzy.triangle("R", 94, 96, 100).unwrap(),
    @moonfuzzy.trapezoid("A", 0, 0, 6, 6).unwrap(),
    @moonfuzzy.trapezoid("B", 94, 94, 100, 100).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let weights = [("L", peak), ("B", right), ("A", left), ("R", peak)]
  if extra {
    weights.push(("B", 0.5))
    weights.push(("A", 0.5))
  }
  let rules = weights.map(pair => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", pair.0), pair.1).unwrap()
  })
  @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
}

///|
test "probability sum keeps straight ramps above constant floors independent of the grid" {
  let agg = @moonfuzzy.probabilistic_aggregation()
  for w in [0.125, 0.3, 0.5, 0.8] {
    for peak in [1.0, 0.4, 0.625] {
      let model = floor_model(w, w, peak, false)
      for
        imp in [
          @moonfuzzy.product_implication(),
          @moonfuzzy.minimum_implication(),
        ] {
        for n in [2, 31, 101, 128, 501] {
          let trace = model
            .infer_mamdani_trace([1], n, imp, agg, @moonfuzzy.Bisector)
            .unwrap()
          assert_eq(trace.outputs[0].crisp_value, 6.0)
          assert_eq(
            model
            .infer_mamdani_with([1], n, imp, agg, @moonfuzzy.Bisector)
            .unwrap()[0],
            6.0,
          )
        }
      }
    }
  }
}

///|
test "bisector preserves a strict floor difference even when a second floor rounds it away" {
  let agg = @moonfuzzy.probabilistic_aggregation()
  for extra in [true, false] {
    for w in [0.5000000000000001, 0.49999999999999994] {
      let m = floor_model(0.5, w, 1, extra)
      for n in [2, 31, 501] {
        let y = m
          .infer_mamdani_with(
            [1],
            n,
            @moonfuzzy.product_implication(),
            agg,
            @moonfuzzy.Bisector,
          )
          .unwrap()[0]
        assert_true(if w > 0.5 { y >= 94.0 } else { y <= 6.0 })
      }
    }
  }
}

///|
test "two varying factors keep the intermediate samples of a curved probability sum" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 1, [
    @moonfuzzy.right_shoulder("up", 0, 1).unwrap(),
  ]).unwrap()
  let r = @moonfuzzy.rule(
    @moonfuzzy.is_set("x", "on"),
    @moonfuzzy.mamdani("y", "up"),
    1,
  ).unwrap()
  let model = @moonfuzzy.system(
    [x],
    [y],
    [r, r],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  let output = model
    .infer_mamdani_trace(
      [1],
      3,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.Bisector,
    )
    .unwrap().outputs[0]
  // Sampled areas are 3/16 and 7/16; the midpoint mass is 2/7 of the way into segment two.
  assert_true(output.aggregate_grades == [0.0, 0.75, 1.0])
  assert_true((output.crisp_value - 9.0 / 14.0).abs() < 1.0e-14)
}

///|
/// Direct public API. No inference, integration or weighted-output calls.
fn coverage_model(
  v : @moonfuzzy.LinguisticVariable,
  a : @moonfuzzy.Antecedent,
) -> @moonfuzzy.System {
  let y = @moonfuzzy.variable("out", 0.0, 1.0, []).unwrap()
  let r = @moonfuzzy.rule(a, @moonfuzzy.sugeno_constant("out", 0.0), 1.0).unwrap()
  @moonfuzzy.system(
    [v],
    [y],
    [r],
    @moonfuzzy.product_probabilistic_connective(),
  ).unwrap()
}

///|
test "centered singleton pH 7, sampled cut, area, gaps and self similarity" {
  let s = @moonfuzzy.singleton("neutral", 7.0).unwrap()
  let c = @moonfuzzy.sample_set(s, 0.0, 14.0, 101).unwrap()
  let cut = c.alpha_cut(0.5).unwrap()
  let area = c.area().unwrap()
  let grid_at_7 = c.membership_at(7.0).unwrap().unwrap()
  let v = @moonfuzzy.variable("pH", 0.0, 14.0, [s]).unwrap()
  let gaps = v.partition_gaps(101, 0.5).unwrap()
  let j = @moonfuzzy.fuzzy_jaccard(s, s, 0.0, 14.0, 101)
  let ctrl = @moonfuzzy.sample_set(s, 0.0, 14.0, 15).unwrap()
  let low = @moonfuzzy.left_shoulder("low", 0.0, 14.0).unwrap()
  let lg = @moonfuzzy.variable("pH", 0.0, 14.0, [low])
    .unwrap()
    .partition_gaps(101, 0.5)
    .unwrap()
  assert_eq(ctrl.grades[7], 1.0)
  assert_eq(c.grades[50], 1.0)
  assert_eq(grid_at_7, 1.0)
  assert_true((area - 0.14).abs() < 1.0e-12)
  assert_eq(cut, Some((7.0, 7.0)))
  assert_eq(gaps.map(g => g.sample_count), [50, 50])
  assert_eq(lg.map(g => g.sample_count), [50])
  assert_true(j is Ok(1.0))
}

///|
test "exactly three quarters at one quarter of a falling shoulder" {
  let l = @moonfuzzy.left_shoulder("L", 0.0, 2.8).unwrap()
  let r = @moonfuzzy.right_shoulder("R", 0.0, 2.8).unwrap()
  let b = @moonfuzzy.right_shoulder("B", -0.8, 1.2).unwrap()
  let t = @moonfuzzy.triangle("T", 0.0, 0.0, 2.8).unwrap()
  let trap = @moonfuzzy.trapezoid("Z", -1.0, 0.0, 0.0, 2.8).unwrap()
  let clip = l.alpha_cut(0.75, 0.7, 2.8).unwrap()
  let full = l.alpha_cut(0.75, 0.0, 2.8).unwrap()
  let c = @moonfuzzy.sample_set(l, 0.0, 2.8, 5).unwrap()
  let scut = c.alpha_cut(0.75).unwrap()
  let gaps = @moonfuzzy.variable("x", 0.0, 2.8, [l])
    .unwrap()
    .partition_gaps(5, 0.75)
    .unwrap()
  let v = @moonfuzzy.variable("x", -1.0, 2.8, [l, b]).unwrap()
  let labels = v.classify(0.7).unwrap().labels
  let winners = v.maximizers(0.7)
  let m = coverage_model(
    @moonfuzzy.variable("x", 0.0, 2.8, [r]).unwrap(),
    @moonfuzzy.negate(@moonfuzzy.is_set("x", "R")),
  )
  let act = m.activations([0.7]).unwrap()[0].antecedent_grade
  let cv = m.coverage([[0.7]], 0.75).unwrap()
  assert_eq(full, Some((0.0, 0.7)))
  for shape in [l, t, trap] {
    assert_eq(shape.membership(0.7), 0.75)
  }
  assert_eq(act, 0.75)
  assert_eq(c.axis[1], 0.7)
  assert_eq(clip, Some((0.7, 0.7)))
  assert_eq(scut, Some((0.0, 0.7)))
  assert_eq(gaps.map(g => g.sample_count), [3])
  assert_eq(labels, ["L", "B"])
  assert_eq(winners, ["L", "B"])
  assert_eq(cv.covered_samples, 1)
}

///|
test "same zero endpoint must survive widening the query domain" {
  let up = @moonfuzzy.right_shoulder("up", -3.0, 7.0).unwrap()
  let dn = @moonfuzzy.left_shoulder("dn", -7.0, 3.0).unwrap()
  let edge = up.alpha_cut(0.3, -3.0, 0.0).unwrap()
  let (a, b) = up.alpha_cut(0.3, -3.0, 7.0).unwrap().unwrap()
  let (c, d) = dn.alpha_cut(0.3, -7.0, 3.0).unwrap().unwrap()
  let includes = a <= 0.0 && 0.0 <= b
  let mirror = c <= 0.0 && 0.0 <= d
  assert_true(up.membership(0.0) >= 0.3)
  assert_true(edge is Some((lo, hi)) && lo <= 0.0 && hi >= 0.0)
  assert_true(includes && mirror)
}

///|
test "integer ramps lead to threshold one half" {
  let a = @moonfuzzy.right_shoulder("A", 5.0, 16.0).unwrap()
  let b = @moonfuzzy.right_shoulder("B", 0.0, 12.0).unwrap()
  let v = @moonfuzzy.variable("x", 0.0, 16.0, [a, b]).unwrap()
  let op = @moonfuzzy.both(
    @moonfuzzy.is_set("x", "A"),
    @moonfuzzy.is_set("x", "B"),
  )
  let m = coverage_model(v, op)
  let act = m.activations([11.0]).unwrap()[0]
  let cv = m.coverage([[11.0]], 0.5).unwrap()
  let all = m.coverage([[10.0], [11.0], [12.0]], 0.5).unwrap()
  let not_m = coverage_model(v, @moonfuzzy.negate(op))
  let inverse = not_m.activations([11.0]).unwrap()[0]
  assert_eq(act.weighted_grade, 0.5)
  assert_eq(inverse.weighted_grade, 0.5)
  assert_eq(
    m.coverage([[11.0]], 0.5000000000000001).unwrap().covered_samples,
    0,
  )
  assert_eq(cv.covered_samples, 1)
  assert_eq(all.uncovered_indices, [0])
}

///|
fn gap_system(
  sets : Array[@moonfuzzy.FuzzySet],
  weights : Array[Double],
) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, sets).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let rules = sets.mapi((i, s) => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s.name), weights[i]).unwrap()
  })
  @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
}

///|
test "equal sampled envelopes include an exactly sampled intersection at one third" {
  // At x=15 each side is 1/3. Subtracting the shared triangle from
  // the two areas gives 9+9-1=17, exactly the right lobe's area.
  let model = gap_system(
    [
      @moonfuzzy.triangle("l", 0, 9, 18).unwrap(),
      @moonfuzzy.triangle("m", 12, 21, 30).unwrap(),
      @moonfuzzy.triangle("r", 60, 77, 94).unwrap(),
    ],
    [1, 1, 1],
  )
  for n in [21, 41, 101, 201] {
    for
      imp in [
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.product_implication(),
      ] {
      assert_eq(
        model
        .infer_mamdani_with(
          [1],
          n,
          imp,
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.Bisector,
        )
        .unwrap()[0],
        30.0,
      )
    }
  }
}

///|
test "a fractional height on the output boundary balances exactly without erasing actual weight differences" {
  let shapes = [
    @moonfuzzy.left_shoulder("L", -6, 3).unwrap(),
    @moonfuzzy.right_shoulder("R", 98, 102).unwrap(),
  ]
  for
    weights in [
      [1.0, 1.0],
      [0.9999999999999999, 1.0],
      [1.0, 0.9999999999999999],
    ] {
    let m = gap_system(shapes, weights)
    for n in [2, 21, 101] {
      for
        agg in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        let out = m
          .infer_mamdani_trace(
            [1],
            n,
            @moonfuzzy.product_implication(),
            agg,
            @moonfuzzy.Bisector,
          )
          .unwrap().outputs[0]
        if weights[0] == weights[1] {
          assert_eq(out.crisp_value, 3.0)
        } else if weights[0] < weights[1] {
          assert_true(out.crisp_value >= 98.0)
        } else {
          assert_true(out.crisp_value <= 3.0)
        }
      }
    }
  }
}

///|
fn split_rules(flip : Bool, d : Double, w : Double) -> @moonfuzzy.System {
  let x = @moonfuzzy.variable("x", 0, 9, [
    @moonfuzzy.right_shoulder("a", 0, d).unwrap(),
    @moonfuzzy.right_shoulder("b", 0, 4).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.trapezoid("L", 8, 8, 12, 12).unwrap(),
    @moonfuzzy.trapezoid("R", 88, 88, 92, 92).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "a")
  let b = @moonfuzzy.is_set("x", "b")
  let (single, split) = if flip { ("R", "L") } else { ("L", "R") }
  let rs = [
    @moonfuzzy.rule(@moonfuzzy.either(a, b), @moonfuzzy.mamdani("y", single), w).unwrap(),
    @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", split), 1).unwrap(),
    @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", split), 1).unwrap(),
  ]
  @moonfuzzy.system([x], [y], rs, @moonfuzzy.product_probabilistic_connective()).unwrap()
}

///|
test "a probabilistic OR and separate rules have the same winning plateaus" {
  for d in [3.0, 5.0, 7.0, 9.0] {
    for flip in [false, true] {
      for w in [1.0, 0.9999999999999999] {
        let m = split_rules(flip, d, w)
        let expected = if w == 1.0 { 50.0 } else if flip { 10.0 } else { 90.0 }
        for n in [2, 101, 1001] {
          for
            imp in [
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.product_implication(),
            ] {
            let agg = @moonfuzzy.probabilistic_aggregation()
            assert_eq(
              m
              .infer_mamdani_with([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap()[0],
              expected,
            )
            assert_eq(
              m
              .infer_mamdani_trace([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap().outputs[0].crisp_value,
              expected,
            )
          }
        }
      }
    }
  }
}

///|
test "splitting an OR over two identical rectangles preserves bisector mass" {
  for d in [3.0, 5.0, 7.0, 9.0] {
    for flip in [false, true] {
      for w in [1.0, 0.9999999999999999] {
        let m = split_rules(flip, d, w)
        for n in [2, 101, 1001] {
          for
            imp in [
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.product_implication(),
            ] {
            let agg = @moonfuzzy.probabilistic_aggregation()
            let v = m
              .infer_mamdani_with([1], n, imp, agg, @moonfuzzy.Bisector)
              .unwrap()[0]
            if w == 1.0 {
              assert_eq(v, 12.0)
            } else if flip {
              assert_true(v <= 12.0)
            } else {
              assert_true(v >= 88.0)
            }
          }
        }
      }
    }
  }
}

///|
test "a clipped ramp exactly meeting its domain edge contributes a point, not a width" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 3).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "a")
  let rules = ["L", "R"].map(s => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s), 1).unwrap()
  })
  for k in [1.0, 2.0, 4.0] {
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.triangle("L", -5, -2, 1).unwrap(),
      @moonfuzzy.triangle("R", 100 - k, 100 + 2 * k, 100 + 5 * k).unwrap(),
    ]).unwrap()
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    for n in [2, 101] {
      check_mom_at(m, 1, n, 50)
    }
  }
}

///|
test "two pairs of clipped ramps meet at isolated points independent of width" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 3).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "a")
  let sets = [
    @moonfuzzy.triangle("a", 6, 8, 11).unwrap(),
    @moonfuzzy.triangle("b", 9, 12, 14).unwrap(),
    @moonfuzzy.triangle("c", 82, 86, 92).unwrap(),
    @moonfuzzy.triangle("d", 88, 94, 98).unwrap(),
  ]
  let y = @moonfuzzy.variable("y", 0, 100, sets).unwrap()
  let rules = sets.map(s => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", s.name), 1).unwrap()
  })
  let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
  for n in [2, 101, 1001] {
    assert_eq(
      m
      .infer_mamdani_with(
        [1],
        n,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.probabilistic_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap()[0],
      50.0,
    )
  }
}

///|
test "folding a ramp into its weight does not drop an activation below coverage" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.right_shoulder("high", 0, 10).unwrap(),
  ]).unwrap()
  let xs = ["u", "v", "w"].map(name => {
    @moonfuzzy.variable(name, 0, 10, [
      @moonfuzzy.right_shoulder("t", 0, 10).unwrap(),
    ]).unwrap()
  })
  let ab = @moonfuzzy.both(
    @moonfuzzy.is_set("u", "t"),
    @moonfuzzy.is_set("v", "t"),
  )
  let abc = @moonfuzzy.both(ab, @moonfuzzy.is_set("w", "t"))
  let output = @moonfuzzy.sugeno_constant("x", 10.0)
  let m = @moonfuzzy.system(
    xs,
    [x],
    [
      @moonfuzzy.rule(abc, output, 1).unwrap(),
      @moonfuzzy.rule(ab, output, 0.3).unwrap(),
    ],
    @moonfuzzy.product_probabilistic_connective(),
  ).unwrap()
  for i in 0..<11 {
    for j in 0..<11 {
      let a = m.activations([i.to_double(), j.to_double(), 3]).unwrap()
      assert_eq(a[0].weighted_grade, a[1].weighted_grade)
    }
  }
  assert_eq(m.activations([1, 7, 3]).unwrap()[1].weighted_grade, 0.021)
  let unit = ["u", "v", "w"].map(name => {
    @moonfuzzy.variable(name, 0, 1, [
      @moonfuzzy.right_shoulder("t", 0, 1).unwrap(),
    ]).unwrap()
  })
  let scaled = @moonfuzzy.system(
    unit,
    [x],
    m.rules,
    @moonfuzzy.product_probabilistic_connective(),
  ).unwrap()
  let act = scaled.activations([0.1, 0.7, 0.3]).unwrap()
  assert_eq(act[0].weighted_grade, act[1].weighted_grade)
  assert_eq(act[0].weighted_grade, 0.021)
  assert_eq(
    scaled.coverage([[0.1, 0.7, 0.3]], 0.021).unwrap().covered_samples,
    1,
  )
}

///|
test "idempotent connectives preserve the weighted quotient and its threshold" {
  let x = @moonfuzzy.variable("x", 0, 32, [
    @moonfuzzy.right_shoulder("A", 0, 22).unwrap(),
    @moonfuzzy.right_shoulder("B", 0, 32).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 0, 10, 20).unwrap(),
    @moonfuzzy.triangle("R", 80, 90, 100).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "A")
  for
    ant in [
      a,
      @moonfuzzy.both(a, a),
      @moonfuzzy.either(a, a),
      @moonfuzzy.either(a, @moonfuzzy.both(a, a)),
    ] {
    let r = @moonfuzzy.rule(ant, @moonfuzzy.mamdani("y", "L"), 0.6875).unwrap()
    let peer = @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "B"),
      @moonfuzzy.mamdani("y", "R"),
      1,
    ).unwrap()
    let m = @moonfuzzy.system([x], [y], [r], @moonfuzzy.min_max_connective()).unwrap()
    assert_eq(m.activations([15]).unwrap()[0].weighted_grade, 0.46875)
    assert_eq(m.coverage([[15]], 0.46875).unwrap().covered_samples, 1)
    assert_eq(
      m.coverage([[15]], 0.46875000000000006).unwrap().covered_samples,
      0,
    )
    let p = @moonfuzzy.system(
      [x],
      [y],
      [r, peer],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for
      imp in [
        @moonfuzzy.product_implication(),
        @moonfuzzy.minimum_implication(),
      ] {
      assert_eq(
        p
        .infer_mamdani_with(
          [15],
          101,
          imp,
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0],
        50.0,
      )
    }
  }
}

///|
test "product implication preserves equal endpoint heights in trace and MOM" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("a", 0, 1).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "a")
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.left_shoulder("L", -7, 15).unwrap(),
    @moonfuzzy.right_shoulder("R", 85, 117).unwrap(),
  ]).unwrap()
  // 11/16 * 15/22 = 15/32. A different final bit must still win.
  for
    (w, expected) in [
      (0.6875, 50.0),
      (0.6875000000000001, 0.0),
      (0.6874999999999999, 100.0),
    ] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "L"), w).unwrap(),
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
      ],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      for n in [2, 101] {
        let t = m
          .infer_mamdani_trace(
            [1],
            n,
            @moonfuzzy.product_implication(),
            agg,
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap().outputs[0]
        assert_eq(t.crisp_value, expected)
        if expected == 50.0 {
          assert_eq(t.aggregate_grades[0], 0.46875)
        }
      }
    }
  }
}

///|
test "a closed analytic cut is clipped from the same boundary in every domain" {
  for (a, b, h, x) in [(0.0, 25.0, 0.28, 7.0), (0.1, 4.2, 0.3, 1.33)] {
    let s = @moonfuzzy.right_shoulder("r", a, b).unwrap()
    assert_eq(s.alpha_cut(h, a, x).unwrap(), Some((x, x)))
    assert_eq(s.alpha_cut(h, a, b).unwrap(), Some((x, b)))
    assert_eq(
      @moonfuzzy.left_shoulder("l", -b, -a)
      .unwrap()
      .alpha_cut(h, -b, -a)
      .unwrap(),
      Some((-b, -x)),
    )
  }
  let s = @moonfuzzy.sigmoid("r", 0.5, 0).unwrap()
  let h = 0.9999999999999999
  let (boundary, _) = s.alpha_cut(h, 0, 80).unwrap().unwrap()
  assert_true((boundary - 73.4736011393542).abs() < 1.0e-12)
  // The rounded grade at 73 equals h, but the analytic curve is below h.
  assert_eq(s.alpha_cut(h, 0, 73).unwrap(), None)
  assert_eq(s.alpha_cut(h, 0, 74).unwrap(), Some((boundary, 74.0)))
}

///|
test "quarter positions on a symmetric grid survive a unit interval round trip" {
  for (u, at) in [(0.25, -0.05), (0.75, 0.05)] {
    let q = @moonfuzzy.singleton("s", at).unwrap()
    let v = @moonfuzzy.variable("x", -0.1, 0.1, [q]).unwrap()
    let x = v.denormalize(u).unwrap()
    assert_eq(v.normalize(at).unwrap(), u)
    assert_eq(x, at)
    assert_eq(q.membership(x), 1.0)
    assert_eq(
      @moonfuzzy.sample_set(q, -0.1, 0.1, 5).unwrap().axis[(4.0 * u).to_int()],
      x,
    )
  }
}

///|
test "fully active nonlinear and linear premises keep identical scales in gap and peak decisions" {
  let x = @moonfuzzy.variable("x", 0, 50, [
    @moonfuzzy.gaussian("g", 25, 4).unwrap(),
    @moonfuzzy.right_shoulder("r", 10, 20).unwrap(),
    @moonfuzzy.sigmoid("s", 1, 25).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "r")
  let bell = @moonfuzzy.is_set("x", "g")
  let low = @moonfuzzy.mamdani("y", "L")
  let high = @moonfuzzy.mamdani("y", "R")
  for
    ant in [
      bell,
      @moonfuzzy.either(on, @moonfuzzy.is_set("x", "s")),
      @moonfuzzy.both(on, bell),
    ] {
    let l = @moonfuzzy.rule(ant, low, 0.3).unwrap()
    let m = @moonfuzzy.system(
      [x],
      [y],
      [l, @moonfuzzy.rule(on, high, 0.3).unwrap()],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    let p = @moonfuzzy.system(
      [x],
      [y],
      [
        l,
        @moonfuzzy.rule(ant, high, 0.125).unwrap(),
        @moonfuzzy.rule(ant, high, 0.2).unwrap(),
      ],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for n in [2, 11, 101] {
      for
        imp in [
          @moonfuzzy.product_implication(),
          @moonfuzzy.minimum_implication(),
        ] {
        assert_eq(
          m
          .infer_mamdani_with(
            [25],
            n,
            imp,
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.Bisector,
          )
          .unwrap()[0],
          30.0,
        )
      }
      assert_eq(
        p
        .infer_mamdani_with(
          [25],
          n,
          @moonfuzzy.product_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0],
        50.0,
      )
    }
  }
}

///|
test "changing units or negating a complementary ramp preserves tied peaks and masses" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("l", 4, 10, 16).unwrap(),
    @moonfuzzy.triangle("r", 84, 90, 96).unwrap(),
  ]).unwrap()
  for d in [1.0, 3.0, 10.0, 100.0] {
    let x = @moonfuzzy.variable("x", 0, d, [
      @moonfuzzy.left_shoulder("a", 0, d).unwrap(),
      @moonfuzzy.right_shoulder("b", 0, d).unwrap(),
      @moonfuzzy.left_shoulder("on", d, d + 1).unwrap(),
    ]).unwrap()
    for
      a in [
        @moonfuzzy.is_set("x", "a"),
        @moonfuzzy.negate(@moonfuzzy.is_set("x", "b")),
      ] {
      for i in 1..<10 {
        let v = d * i.to_double() / 10.0
        let w = (10 - i).to_double() / 10.0
        let rules = [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "on"),
            @moonfuzzy.mamdani("y", "r"),
            w,
          ).unwrap(),
        ]
        let s = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        let g = s.activations([v]).unwrap()[0].weighted_grade
        for
          imp in [
            @moonfuzzy.product_implication(),
            @moonfuzzy.minimum_implication(),
          ] {
          let mom = s
            .infer_mamdani_with(
              [v],
              11,
              imp,
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          let bis = s
            .infer_mamdani_with(
              [v],
              11,
              imp,
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.Bisector,
            )
            .unwrap()[0]
          assert_eq(g, w)
          assert_true((mom - 50.0).abs() < 1.0e-8)
          assert_true((bis - 16.0).abs() < 1.0e-6)
        }
      }
    }
  }
}

///|
test "linear closed cuts retain the exact integer contact in clipped and wider domains" {
  for width in [23.0, 29.0, 35.0, 47.0] {
    let up = @moonfuzzy.right_shoulder("up", 0, width).unwrap()
    let dn = @moonfuzzy.left_shoulder("dn", -width, 0).unwrap()
    for i in 1..<width.to_int() {
      let x = i.to_double()
      let h = x / width
      assert_eq(up.membership(x), h)
      assert_eq(up.alpha_cut(h, 0, x).unwrap(), Some((x, x)))
      assert_eq(dn.alpha_cut(h, -x, 0).unwrap(), Some((-x, -x)))
      assert_eq(up.alpha_cut(h, 0, width).unwrap(), Some((x, width)))
      assert_eq(dn.alpha_cut(h, -width, 0).unwrap(), Some((-width, -x)))
      assert_eq(up.alpha_cut(h, 0, x - 0.01).unwrap(), None)
    }
  }
}

///|
test "decimal output coordinates retain equal mass without hiding a real change in width" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.left_shoulder("on", 1, 2).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "on")
  for d in [1.0, 10.0, 100.0] {
    for w in [0.1, 0.5, 1.0] {
      let y = @moonfuzzy.variable("y", 0, 100 / d, [
        @moonfuzzy.triangle("l", 7 / d, 10 / d, 13 / d).unwrap(),
        @moonfuzzy.triangle("r", 87 / d, 90 / d, 93 / d).unwrap(),
      ]).unwrap()
      let s = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), w).unwrap(),
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "r"), w).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.product_implication(),
          @moonfuzzy.minimum_implication(),
        ] {
        for n in [2, 11, 101] {
          let bis = s
            .infer_mamdani_with(
              [0],
              n,
              imp,
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.Bisector,
            )
            .unwrap()[0] *
            d
          assert_true((bis - 13.0).abs() < 1.0e-7)
        }
      }
    }
  }
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.triangle("l", 0.7, 1, 1.3).unwrap(),
    @moonfuzzy.triangle("r", 8.7, 9, 9.300000000000002).unwrap(),
  ]).unwrap()
  let s = @moonfuzzy.system(
    [x],
    [y],
    [
      @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
      @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "r"), 1).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  assert_true(
    s
    .infer_mamdani_with(
      [0],
      11,
      @moonfuzzy.product_implication(),
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.Bisector,
    )
    .unwrap()[0] >=
    8.7,
  )
}

///|
test "mirror shoulders touch half activation at two isolated decimal boundaries" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 1, [
    @moonfuzzy.left_shoulder("low", -0.4, 0.4).unwrap(),
    @moonfuzzy.right_shoulder("high", 0.6, 1.4).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  for (v, w) in [(0.49, 1.0), (0.5, 1.0), (0.51, 1.0), (1.0, 0.5)] {
    let l = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "low"), w).unwrap()
    let r = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "high"), w).unwrap()
    for rules in [[l, r], [r, l]] {
      let s = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 11, 101] {
        let tr = s
          .infer_mamdani_trace(
            [v],
            n,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()
        assert_true((tr.outputs[0].crisp_value - 0.5).abs() < 1.0e-10)
      }
    }
  }
}

///|
test "same decimal shoulder as antecedent and consequent gives identical endpoint heights" {
  let shoulder = @moonfuzzy.left_shoulder("s", -0.1, 3).unwrap()
  let x = @moonfuzzy.variable("x", 0, 3, [
    shoulder,
    @moonfuzzy.left_shoulder("on", 3, 4).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    shoulder,
    @moonfuzzy.right_shoulder("r", 97, 100).unwrap(),
    @moonfuzzy.left_shoulder("base", 100, 101).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let l = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "s"), 1).unwrap()
  let r = @moonfuzzy.rule(
    @moonfuzzy.is_set("x", "s"),
    @moonfuzzy.mamdani("y", "r"),
    1,
  ).unwrap()
  let b = @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "base"), 0.25).unwrap()
  let m = @moonfuzzy.system([x], [y], [l, r], @moonfuzzy.min_max_connective()).unwrap()
  let p = @moonfuzzy.system(
    [x],
    [y],
    [l, r, b],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  for n in [2, 101] {
    assert_eq(
      m
      .infer_mamdani_with(
        [0],
        n,
        @moonfuzzy.product_implication(),
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.Bisector,
      )
      .unwrap()[0],
      3.0,
    )
    assert_eq(
      p
      .infer_mamdani_with(
        [0],
        n,
        @moonfuzzy.product_implication(),
        @moonfuzzy.probabilistic_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap()[0],
      50.0,
    )
  }
}

///|
test "a rising shoulder cannot lose coverage when the reading increases by one step" {
  let a = 0.3
  let b = 0.1 + 0.2
  assert_true(b > a)
  for (lo, hi) in [(-1.64, 2.24), (-8.2, 8.8)] {
    let up = @moonfuzzy.right_shoulder("up", lo, hi).unwrap()
    let down = @moonfuzzy.left_shoulder("dn", lo, hi).unwrap()
    let x = @moonfuzzy.variable("x", lo, hi, [up, down]).unwrap()
    let cv = coverage_model(x, @moonfuzzy.is_set("x", "up"))
      .coverage([[a], [b]], 0.5)
      .unwrap()
    assert_eq(cv.covered_samples, 2)
    assert_true(up.membership(a) <= up.membership(b))
    assert_true(down.membership(a) >= down.membership(b))
    assert_eq(up.alpha_cut(0.5, lo, b).unwrap(), Some((a, b)))
  }
}

///|
test "reclipping a returned boundary keeps the closed contact" {
  for
    shape in [
      @moonfuzzy.right_shoulder("r", 0.1, 4.2).unwrap(),
      @moonfuzzy.sigmoid("s", 0.5, 0).unwrap(),
      @moonfuzzy.gaussian("g", 3, 1.2).unwrap(),
    ] {
    for i in 1..<100 {
      let h = i.to_double() / 100.0
      let (lo, _) = shape.alpha_cut(h, -20, 20).unwrap().unwrap()
      assert_eq(shape.alpha_cut(h, -20, lo).unwrap(), Some((lo, lo)))
    }
  }
}

///|
test "closed cuts remain nested across adjacent thresholds on each ramp direction" {
  for
    (a, b, x, h) in [
      (0.8, 1.1, 0.95, 0.5),
      (1.1, 2.2, 1.65, 0.5),
      (0.1, 0.2, 0.12, 0.2),
      (-1.65, 7.35, -1.56, 0.01),
    ] {
    let up = @moonfuzzy.right_shoulder("r", a, b).unwrap()
    let down = @moonfuzzy.left_shoulder("l", -b, -a).unwrap()
    assert_eq(up.membership(x), h)
    let lower = (h.reinterpret_as_int64() - 1L).reinterpret_as_double()
    let higher = (h.reinterpret_as_int64() + 1L).reinterpret_as_double()
    for k in [lower, h] {
      let (lo, _) = up.alpha_cut(k, a, b).unwrap().unwrap()
      assert_true(lo <= x)
      assert_eq(up.alpha_cut(k, a, x).unwrap(), Some((lo, x)))
      assert_eq(down.alpha_cut(k, -x, -a).unwrap(), Some((-x, -lo)))
    }
    assert_eq(up.alpha_cut(higher, a, x).unwrap(), None)
    assert_eq(down.alpha_cut(higher, -x, -a).unwrap(), None)
  }
}

///|
test "translated analytic curves keep both returned endpoints near cancellation" {
  for
    shape in [
      @moonfuzzy.gaussian("g", 0.4, 0.15).unwrap(),
      @moonfuzzy.gaussian("g", 3.5, 1.8).unwrap(),
      @moonfuzzy.gaussian("g", -0.4, 0.15).unwrap(),
      @moonfuzzy.sigmoid("s", 1.3, 1.07).unwrap(),
      @moonfuzzy.sigmoid("s", -1.3, -1.07).unwrap(),
    ] {
    for i in 1..<100 {
      let h = i.to_double() / 100.0
      let (lo, hi) = shape.alpha_cut(h, -20, 20).unwrap().unwrap()
      if lo > -20 {
        assert_true(shape.membership(lo) >= h)
        assert_eq(shape.alpha_cut(h, -20, lo).unwrap(), Some((lo, lo)))
      }
      if hi < 20 {
        assert_true(shape.membership(hi) >= h)
        assert_eq(shape.alpha_cut(h, hi, 20).unwrap(), Some((hi, hi)))
      }
    }
  }
}

///|
test "analytic one-third contacts survive translation, unit changes and sampling" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 3).unwrap(),
  ]).unwrap()
  let q = @moonfuzzy.is_set("x", "a")
  for
    (mid, scale, offset) in [
      (2.0, 1.0, 0.0),
      (2.0, 10.0, 0.0),
      (2.0, 0.1, 0.0),
      (2.0, 1.0, 7.0),
      (50.0, 1.0, 0.0),
    ] {
    let p = z => if scale == 10.0 { z / 10.0 } else { offset + z * scale }
    let t = mid / 2.0 + 1.0
    let y = @moonfuzzy.variable("y", p(0), p(2 * mid), [
      @moonfuzzy.left_shoulder("l", p(0), p(t)).unwrap(),
      @moonfuzzy.triangle("m", p(1), p(mid), p(2 * mid - 1)).unwrap(),
      @moonfuzzy.right_shoulder("r", p(2 * mid - t), p(2 * mid)).unwrap(),
    ]).unwrap()
    let rules = ["l", "m", "r"].map(s => {
      @moonfuzzy.rule(q, @moonfuzzy.mamdani("y", s), 1).unwrap()
    })
    let model = @moonfuzzy.system(
      [x],
      [y],
      rules,
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    let imp = @moonfuzzy.minimum_implication()
    let agg = @moonfuzzy.probabilistic_aggregation()
    for n in [2, 4, 31, 101] {
      let z = model
        .infer_mamdani_with([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0]
      let trace = model
        .infer_mamdani_trace([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap().outputs[0]
      // 3/10 is the declared decimal contact. 3*0.1 is its successor:
      // the right contact then has positive width, unlike the left one.
      let expected = if scale == 0.1 { 0.8 / 3.0 } else { p(mid) }
      assert_true((z - expected).abs() < 1.0e-12)
      assert_eq(trace.crisp_value, z)
    }
  }
}

///|
test "a mirrored sigmoid half-cut has two isolated peaks, not a rounded plateau" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let rules = ["l", "r"].map(name => {
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", name), 1).unwrap()
  })
  let imp = @moonfuzzy.minimum_implication()
  let agg = @moonfuzzy.maximum_aggregation()
  for a in [0.0, -1.0, 1.0, 15.0] {
    for slope in [0.05, 0.5, 2.0] {
      let left = @moonfuzzy.sigmoid("l", -slope, a).unwrap()
      let right = @moonfuzzy.sigmoid("r", slope, a + 1).unwrap()
      let y = @moonfuzzy.variable("y", a, a + 1, [left, right]).unwrap()
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for h in [0.5, 0.49, 0.51, 1.0, 0.49999999999999994] {
        for n in [2, 101] {
          let z = m
            .infer_mamdani_with([h], n, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap()[0]
          assert_true((z - (a + 0.5)).abs() < 1.0e-11)
          assert_eq(
            m
            .infer_mamdani_trace([h], n, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap().outputs[0].crisp_value,
            z,
          )
        }
      }
      assert_eq(left.alpha_cut(0.5, a, a + 1).unwrap(), Some((a, a)))
      assert_eq(right.alpha_cut(0.5, a, a + 1).unwrap(), Some((a + 1, a + 1)))
    }
  }
}

///|
test "lowering a nonlinear threshold cannot remove an existing zero contact" {
  for direction in [-1.0, 1.0] {
    for
      s in [
        @moonfuzzy.gaussian("g", direction * 1.3, 1.1).unwrap(),
        @moonfuzzy.sigmoid("s", direction * 0.35, direction * 1.6).unwrap(),
        @moonfuzzy.gaussian("g", direction * 1.8, 0.75).unwrap(),
        @moonfuzzy.sigmoid("s", direction * 1.1, direction * 1.9).unwrap(),
      ] {
      let h = s.membership(0)
      let a = if direction > 0 { -1.0 } else { 0.0 }
      let mut previous = 0.0
      for i in 0..<8 {
        let t = (h.reinterpret_as_int64() - i.to_int64()).reinterpret_as_double()
        let cut = s.alpha_cut(t, a, a + 1).unwrap()
        guard cut is Some((l, r)) else { fail("lost zero contact") }
        assert_true(l <= 0 && r >= 0)
        guard s.alpha_cut(t, -4, 4).unwrap() is Some((lo, hi)) else {
          fail("lost wide cut")
        }
        let edge = if direction > 0 { lo } else { -hi }
        assert_true(edge <= previous)
        previous = edge
      }
    }
  }
}

///|
test "a decimal midpoint survives denormalization, coverage and a controller grid" {
  for
    (a, b, v) in [
      (0.1, 0.7, 0.4),
      (-0.7, -0.1, -0.4),
      (0.8, 1.1, 0.95),
      (1, 7, 4),
      (8, 11, 9.5),
    ] {
    let l = @moonfuzzy.left_shoulder("l", a, b).unwrap()
    let r = @moonfuzzy.right_shoulder("r", a, b).unwrap()
    let x = @moonfuzzy.variable("x", a, b, [l, r]).unwrap()
    let w = x.denormalize(x.normalize(v).unwrap()).unwrap()
    assert_eq(w, v)
    assert_eq(x.classify(w).unwrap().labels, ["l", "r"])
    assert_eq(
      @moonfuzzy.variable("x", a, b, [r])
      .unwrap()
      .partition_gaps(3, 0.5)
      .unwrap()
      .length(),
      1,
    )
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.triangle("l", 0, 10, 20).unwrap(),
      @moonfuzzy.triangle("r", 80, 90, 100).unwrap(),
    ]).unwrap()
    let rules = ["l", "r"].map(n => {
      @moonfuzzy.rule(@moonfuzzy.is_set("x", n), @moonfuzzy.mamdani("y", n), 1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    assert_eq(
      m
      .infer_mamdani_with(
        [w],
        11,
        @moonfuzzy.product_implication(),
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.MeanOfMaximum,
      )
      .unwrap()[0],
      50,
    )
  }
}

///|
test "equal probability peaks with an exact firing but nonbinary consequent grades" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.left_shoulder("base", 3, 5).unwrap(),
    @moonfuzzy.left_shoulder("l", -7, 3).unwrap(),
    @moonfuzzy.right_shoulder("r", 87, 107).unwrap(),
    @moonfuzzy.triangle("mid", 40, 50, 60).unwrap(),
  ]).unwrap()
  let agg = @moonfuzzy.probabilistic_aggregation()
  for w in [0.0, 0.125, 0.1, 0.25] {
    let rules = [("base", 0.5), ("l", 1.0), ("r", 1.0), ("mid", w)].map(p => {
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", p.0), p.1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    for
      imp in [
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.product_implication(),
      ] {
      for n in [2, 11, 101] {
        assert_eq(
          m
          .infer_mamdani_with([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0],
          50,
        )
        assert_eq(
          m
          .infer_mamdani_trace([1], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap().outputs[0].crisp_value,
          50,
        )
      }
    }
  }
}

///|
test "recurring normalized fractions keep a short grid coordinate and its singleton" {
  for
    (a, b, p) in [
      (-1.0, 2.0, 0.0),
      (-2, 1, 0),
      (-3, 3, 1),
      (0, 23, 7),
      (-0.3, 0.3, 0.1),
      (-0.01, 0.02, 0),
    ] {
    let q = @moonfuzzy.singleton("point", p).unwrap()
    let v = @moonfuzzy.variable("x", a, b, [q]).unwrap()
    let u = v.normalize(p).unwrap()
    let back = v.denormalize(u).unwrap()
    assert_eq(back, p)
    assert_eq(q.membership(back), 1)
    for step in [-1L, 1L] {
      let adjacent = (u.reinterpret_as_int64() + step).reinterpret_as_double()
      assert_eq(q.membership(v.denormalize(adjacent).unwrap()), 0)
    }
  }
}

///|
test "minimum clipping at a nonlinear boundary maximum leaves only isolated peaks" {
  for d in [0.25, 0.375, 0.5, 1.0, -0.25, -0.375] {
    let x = @moonfuzzy.variable("x", -1, 1, [
      @moonfuzzy.sigmoid("on", -1, -d).unwrap(),
    ]).unwrap()
    let on = @moonfuzzy.is_set("x", "on")
    let rules = ["l", "r"].map(n => {
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", n), 1).unwrap()
    })
    for (a, b) in [(1.0, 4.0), (4, 1), (1, 2)] {
      let y = @moonfuzzy.variable("y", 0, 1, [
        @moonfuzzy.sigmoid("l", -1 / a, -a * d).unwrap(),
        @moonfuzzy.sigmoid("r", 1 / b, 1 + b * d).unwrap(),
      ]).unwrap()
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 101] {
        let imp = @moonfuzzy.minimum_implication()
        let agg = @moonfuzzy.maximum_aggregation()
        for v in [0.0, -0.125] {
          assert_eq(
            m
            .infer_mamdani_with([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap()[0],
            0.5,
          )
          assert_eq(
            m
            .infer_mamdani_trace([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap().outputs[0].crisp_value,
            0.5,
          )
        }
        // A weaker activation really makes two plateaus, in width ratio a:b.
        let z = m
          .infer_mamdani_with([0.0625], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0]
        let expected = (a * a * 0.03125 + b * (1 - b * 0.03125)) / (a + b)
        assert_true((z - expected).abs() < 1.0e-11)
      }
    }
  }
}

///|
test "nonzero nonlinear contacts stay nested across adjacent thresholds and reflected domains" {
  for sign in [1.0, -1.0] {
    for
      (s, p) in [
        (@moonfuzzy.gaussian("g", sign * 0.6, 0.6).unwrap(), -0.0125),
        (
          @moonfuzzy.sigmoid("s", sign * 1.7, sign * 0.7).unwrap(),
          0.010000000000000288,
        ),
      ] {
      let h = s.membership(p * sign)
      let (a, b) = if sign > 0 { (-1.0, p) } else { (-p, 1.0) }
      let mut prev = p
      for i in 0..<12 {
        let t = (h.reinterpret_as_int64() - i.to_int64()).reinterpret_as_double()
        guard s.alpha_cut(t, a, b).unwrap() is Some((l, r)) else {
          fail("lost nonzero contact")
        }
        guard s.alpha_cut(t, -4, 4).unwrap() is Some((lo, hi)) else {
          fail("lost broad cut")
        }
        let edge = if sign > 0 { lo } else { -hi }
        assert_true(edge <= prev)
        assert_eq(if sign > 0 { l } else { -r }, edge)
        prev = edge
      }
    }
  }
}

///|
test "only actual probability contributors can carry a saturated shortfall into peak selection" {
  let x = @moonfuzzy.variable("x", 0, 100, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
    @moonfuzzy.right_shoulder("u", 0, 100).unwrap(),
    @moonfuzzy.sigmoid("hot", 1, 0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.left_shoulder("base", 3, 5).unwrap(),
    @moonfuzzy.left_shoulder("l", -7, 3).unwrap(),
    @moonfuzzy.right_shoulder("r", 87, 107).unwrap(),
    @moonfuzzy.triangle("mid", 40, 50, 60).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let u = @moonfuzzy.is_set("x", "u")
  let mut many = u
  for _ in 1..<9 {
    many = @moonfuzzy.either(many, u)
  }
  let warm = @moonfuzzy.is_set("x", "hot")
  let agg = @moonfuzzy.probabilistic_aggregation()
  for
    (trigger, v) in [
      (warm, 40.0),
      (warm, 50),
      (many, 98),
      (many, 99),
      (many, 100),
    ] {
    for
      (left, right, remote, prod, expected) in [
        (trigger, on, on, false, 50.0),
        (on, on, trigger, true, 50),
        (on, on, trigger, false, 50),
        (on, trigger, on, true, if v == 100.0 { 50.0 } else { 0.0 }),
        (trigger, on, on, true, if v == 100.0 { 50.0 } else { 100.0 }),
      ] {
      let rules = [
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "base"), 0.5).unwrap(),
        @moonfuzzy.rule(left, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
        @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "r"), 1).unwrap(),
        @moonfuzzy.rule(remote, @moonfuzzy.mamdani("y", "mid"), 0.25).unwrap(),
      ]
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      let imp = if prod {
        @moonfuzzy.product_implication()
      } else {
        @moonfuzzy.minimum_implication()
      }
      for n in [2, 101] {
        assert_eq(
          m
          .infer_mamdani_with([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0],
          expected,
        )
        assert_eq(
          m
          .infer_mamdani_trace([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap().outputs[0].crisp_value,
          expected,
        )
      }
    }
  }
}

///|
test "MOM keeps a real near-saturated cut distinct from touching two equal sigmoid tips" {
  let x = @moonfuzzy.variable("T", 0, 50, [
    @moonfuzzy.sigmoid("hot", 1, 0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("T", "hot")
  for z in [16.0, 24, 30, 32, 34, 35, 36, 37, 38, 40] {
    let y = @moonfuzzy.variable("fan", 0, 100, [
      @moonfuzzy.sigmoid("l", -1, z).unwrap(),
      @moonfuzzy.sigmoid("r", 0.5, 100 - 2 * z).unwrap(),
    ]).unwrap()
    let rules = ["l", "r"].map(n => {
      @moonfuzzy.rule(on, @moonfuzzy.mamdani("fan", n), 1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    for d in [0.125, 0.0, -0.125] {
      // Equal logit cuts give widths d and 2d. At contact only two points remain.
      let want = if d > 0 { (200.0 - 1.5 * d) / 3.0 } else { 50.0 }
      for n in [2, 101] {
        let imp = @moonfuzzy.minimum_implication()
        let agg = @moonfuzzy.maximum_aggregation()
        let a = m
          .infer_mamdani_with([z - d], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0]
        let b = m
          .infer_mamdani_trace([z - d], n, imp, agg, @moonfuzzy.MeanOfMaximum)
          .unwrap().outputs[0].crisp_value
        assert_true(
          (a - want).abs() < 1.0e-9 && b == a,
          msg="z=\{z} d=\{d} actual=\{a} expected=\{want}",
        )
      }
    }
  }
}

///|
test "MOM orders near-saturated but distinct peaks, with matched and reversed controls" {
  let on = @moonfuzzy.is_set("x", "on")
  for z in [34.0, 35, 36, 37, 38, 40] {
    for d in [0.125, -0.125, 0.0] {
      let x = @moonfuzzy.variable("x", 0, 50, [
        @moonfuzzy.sigmoid("a", 1, 0).unwrap(),
        @moonfuzzy.sigmoid("b", 1, d).unwrap(),
        @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
      ]).unwrap()
      let r = @moonfuzzy.is_set("x", "b")
      let l = @moonfuzzy.is_set("x", "a")
      for external in [false, true] {
        let y = if external {
          @moonfuzzy.variable("y", 0, 100, [
            @moonfuzzy.sigmoid("l", -1, z).unwrap(),
            @moonfuzzy.sigmoid("r", 1, 100 - z + d).unwrap(),
          ]).unwrap()
        } else {
          @moonfuzzy.variable("y", 0, 100, [
            @moonfuzzy.triangle("l", 0, 0, 5).unwrap(),
            @moonfuzzy.triangle("r", 95, 100, 100).unwrap(),
          ]).unwrap()
        }
        let rules = [
          @moonfuzzy.rule(
            if external {
              on
            } else {
              l
            },
            @moonfuzzy.mamdani("y", "l"),
            1,
          ).unwrap(),
          @moonfuzzy.rule(
            if external {
              on
            } else {
              r
            },
            @moonfuzzy.mamdani("y", "r"),
            1,
          ).unwrap(),
        ]
        let m = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        let want = if d > 0 { 0.0 } else if d < 0 { 100.0 } else { 50.0 }
        for
          i, imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for
            j, agg in [
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.probabilistic_aggregation(),
            ] {
            let a = m
              .infer_mamdani_with([z], 101, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap()[0]
            assert_true(
              (a - want).abs() < 1.0e-9,
              msg="z=\{z} d=\{d} imp=\{i} agg=\{j} output=\{external} got=\{a} expected=\{want}",
            )
          }
        }
      }
    }
  }
}

///|
test "near-unit antecedent order survives rule weights and both implication methods" {
  for
    (sensor, a, b) in [
      (@moonfuzzy.sigmoid("s", 1, 0).unwrap(), 34.875, 35.0),
      (@moonfuzzy.gaussian("s", 0, 1).unwrap(), 2.25e-8, 2.0e-8),
    ] {
    let x = @moonfuzzy.variable("a", 0, 60, [sensor]).unwrap()
    let y = @moonfuzzy.variable("b", 0, 60, [sensor]).unwrap()
    let out = @moonfuzzy.variable("fan", 0, 100, [
      @moonfuzzy.triangle("l", 10, 20, 30).unwrap(),
      @moonfuzzy.triangle("r", 70, 80, 90).unwrap(),
    ]).unwrap()
    for w in [0.6, 1.0] {
      let left = @moonfuzzy.rule(
        @moonfuzzy.is_set("a", "s"),
        @moonfuzzy.mamdani("fan", "l"),
        w,
      ).unwrap()
      let right = @moonfuzzy.rule(
        @moonfuzzy.is_set("b", "s"),
        @moonfuzzy.mamdani("fan", "r"),
        w,
      ).unwrap()
      let m = @moonfuzzy.system(
        [x, y],
        [out],
        [left, right],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for (v, expected) in [([a, b], 80.0), ([b, a], 20.0), ([b, b], 50.0)] {
        for
          i, imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for
            j, agg in [
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.probabilistic_aggregation(),
            ] {
            let answer = m
              .infer_mamdani_trace(v, 2, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap().outputs[0].crisp_value
            assert_true(
              (answer - expected).abs() < 1.0e-9,
              msg="a=\{a} i=\{i} j=\{j} w=\{w} got=\{answer} expected=\{expected}",
            )
          }
        }
      }
    }
  }
}

///|
test "a common probability contribution cannot break a dyadic tie across differently split rules" {
  let x = @moonfuzzy.variable("x", 0, 100, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
    @moonfuzzy.sigmoid("hot", 1, 0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.left_shoulder("base", 3, 5).unwrap(),
    @moonfuzzy.left_shoulder("l", -1, 3).unwrap(),
    @moonfuzzy.right_shoulder("r", 93, 101).unwrap(),
    @moonfuzzy.left_shoulder("common", 100, 110).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  for w in [1.0, 0.9, 0.90625, 0.9999999999999999] {
    for (base, want) in [(0.5, 50.0), (0.49, 100), (0.51, 0)] {
      let rules = [
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "base"), base).unwrap(),
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "l"), 1).unwrap(),
        @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "r"), 1).unwrap(),
        @moonfuzzy.rule(
          @moonfuzzy.is_set("x", "hot"),
          @moonfuzzy.mamdani("y", "common"),
          w,
        ).unwrap(),
      ]
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for v in [1.0, 35, 40, 50, 90] {
        for
          imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for n in [2, 101] {
            let agg = @moonfuzzy.probabilistic_aggregation()
            assert_eq(
              m
              .infer_mamdani_with([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap()[0],
              want,
            )
            assert_eq(
              m
              .infer_mamdani_trace([v], n, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap().outputs[0].crisp_value,
              want,
            )
          }
        }
      }
    }
  }
}

///|
test "equivalent scaled ramps use the same unrounded cap on both sides of a MOM tie" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("lo", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("hi", 70, 80, 90).unwrap(),
  ]).unwrap()
  for unit in [1.0, 100.0] {
    for k in [2.0, 4.0] {
      let x = @moonfuzzy.variable("x", 0, 2000 * k / unit, [
        @moonfuzzy.right_shoulder("a", 0, 2000 / unit).unwrap(),
        @moonfuzzy.right_shoulder("b", 0, 2000 * k / unit).unwrap(),
      ]).unwrap()
      for (factor, expected) in [(1.0, 50.0), (0.99, 80), (1.01, 20)] {
        let rules = [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "a"),
            @moonfuzzy.mamdani("y", "lo"),
            factor / k,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "b"),
            @moonfuzzy.mamdani("y", "hi"),
            1,
          ).unwrap(),
        ]
        let m = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        for
          imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for
            agg in [
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.probabilistic_aggregation(),
            ] {
            for v in [1998.0, 1999, 2000] {
              let a = m
                .infer_mamdani_with(
                  [v / unit],
                  2,
                  imp,
                  agg,
                  @moonfuzzy.MeanOfMaximum,
                )
                .unwrap()[0]
              let b = m
                .infer_mamdani_trace(
                  [v / unit],
                  101,
                  imp,
                  agg,
                  @moonfuzzy.MeanOfMaximum,
                )
                .unwrap().outputs[0].crisp_value
              assert_true(
                (a - expected).abs() < 1.0e-10 && (b - expected).abs() < 1.0e-10,
                msg="v=\{v} got=\{a} expected=\{expected}",
              )
            }
          }
        }
      }
    }
  }
}

///|
test "exchanging the weight and a near-unit ramp preserves a true tie" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("ramp", 0, 1).unwrap(),
    @moonfuzzy.right_shoulder("on", 0, 0.5).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 0, 10, 20).unwrap(),
    @moonfuzzy.triangle("R", 80, 90, 100).unwrap(),
  ]).unwrap()
  for t in [0.9, 0.999, 0.9995, 0.9999, 0.99999, 1.0] {
    for (l, r) in [("L", "R"), ("R", "L")] {
      let rules = [
        @moonfuzzy.rule(
          @moonfuzzy.is_set("x", "ramp"),
          @moonfuzzy.mamdani("y", l),
          1,
        ).unwrap(),
        @moonfuzzy.rule(
          @moonfuzzy.is_set("x", "on"),
          @moonfuzzy.mamdani("y", r),
          t,
        ).unwrap(),
      ]
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.product_implication(),
        ] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          for n in [2, 101] {
            let a = m
              .infer_mamdani_with([t], n, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap()[0]
            assert_true((a - 50.0).abs() < 1.0e-9, msg="t=\{t} got=\{a}")
          }
        }
      }
    }
  }
}

///|
test "one shoulder in both premise and consequent has the same peak" {
  let s = @moonfuzzy.left_shoulder("s", -1, 1999).unwrap()
  let x = @moonfuzzy.variable("x", 0, 1999, [
    s,
    @moonfuzzy.left_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 5000, [
    s,
    @moonfuzzy.right_shoulder("r", 3001, 5000).unwrap(),
  ]).unwrap()
  let rules = [
    @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "on"),
      @moonfuzzy.mamdani("y", "s"),
      1,
    ).unwrap(),
    @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "s"),
      @moonfuzzy.mamdani("y", "r"),
      1,
    ).unwrap(),
  ]
  let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
  let u = @moonfuzzy.product_implication()
  for
    a in [
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.probabilistic_aggregation(),
    ] {
    for n in [2, 11, 101] {
      let v = m
        .infer_mamdani_with([0.0], n, u, a, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0]
      let t = m
        .infer_mamdani_trace([0.0], n, u, a, @moonfuzzy.MeanOfMaximum)
        .unwrap().outputs[0]
      let b = m.infer_mamdani_with([0.0], n, u, a, @moonfuzzy.Bisector).unwrap()[0]
      assert_eq(v, 2500.0)
      assert_eq(t.crisp_value, v)
      assert_eq(b, 1999.0)
    }
  }
}

///|
test "a saturated common rule preserves equal decomposed probabilities" {
  let x = @moonfuzzy.variable("x", 0, 2000, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
    @moonfuzzy.sigmoid("hot", 1, 0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.left_shoulder("base", 1, 3).unwrap(),
    @moonfuzzy.left_shoulder("left", -1, 1).unwrap(),
    @moonfuzzy.right_shoulder("right", 97, 101).unwrap(),
    @moonfuzzy.left_shoulder("common", 100, 110).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  let hot = @moonfuzzy.is_set("x", "hot")
  let rules = [
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "base"), 0.5).unwrap(),
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "left"), 1).unwrap(),
    @moonfuzzy.rule(on, @moonfuzzy.mamdani("y", "right"), 1).unwrap(),
    @moonfuzzy.rule(hot, @moonfuzzy.mamdani("y", "common"), 1).unwrap(),
  ]
  let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
  let a = @moonfuzzy.probabilistic_aggregation()
  for u in [@moonfuzzy.minimum_implication(), @moonfuzzy.product_implication()] {
    for n in [2, 11, 101] {
      for v in [1.0, 35.0, 40.0, 50.0, 744.0, 746.0, 1000.0] {
        let z = m
          .infer_mamdani_with([v], n, u, a, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0]
        let t = m
          .infer_mamdani_trace([v], n, u, a, @moonfuzzy.MeanOfMaximum)
          .unwrap().outputs[0]
        assert_eq(z, 50.0, msg="input=\{v} got=\{z}")
        assert_eq(t.crisp_value, z)
      }
    }
  }
}

///|
test "a saturated OR weighted by one half equals the same OR times a half premise" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 0, 10, 20).unwrap(),
    @moonfuzzy.triangle("R", 80, 90, 100).unwrap(),
  ]).unwrap()
  for (d, k) in [(10.0, 2), (1000.0, 6), (10000.0, 5), (1000000.0, 3)] {
    let x = @moonfuzzy.variable("x", -d, 1, [
      @moonfuzzy.right_shoulder("a", 1 - d, 1).unwrap(),
      @moonfuzzy.right_shoulder("half", -1, 1).unwrap(),
      @moonfuzzy.sigmoid("hot", 1, -50).unwrap(),
    ]).unwrap()
    let a = @moonfuzzy.is_set("x", "a")
    let mut p = a
    for _ in 1..<k {
      p = @moonfuzzy.either(p, a)
    }
    for prem in [p, @moonfuzzy.is_set("x", "hot")] {
      let q = @moonfuzzy.both(prem, @moonfuzzy.is_set("x", "half"))
      for (w, expected) in [(0.49, 90.0), (0.5, 50.0), (0.51, 10.0)] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          [
            @moonfuzzy.rule(prem, @moonfuzzy.mamdani("y", "L"), w).unwrap(),
            @moonfuzzy.rule(q, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
          ],
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for
          imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          for
            agg in [
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.probabilistic_aggregation(),
            ] {
            let z = m
              .infer_mamdani_with([0], 2, imp, agg, @moonfuzzy.MeanOfMaximum)
              .unwrap()[0]
            assert_true(
              (z - expected).abs() < 1.0e-9,
              msg="d=\{d} w=\{w} got=\{z} expected=\{expected}",
            )
          }
        }
      }
    }
  }
}

///|
test "merging or splitting a probability union preserves saturated competing peaks" {
  let x = @moonfuzzy.variable("x", 0, 1000, [
    @moonfuzzy.sigmoid("hot", 1, 0).unwrap(),
    @moonfuzzy.sigmoid("warm", 1, 1).unwrap(),
  ]).unwrap()
  let rh = @moonfuzzy.variable("rh", 0, 100, [
    @moonfuzzy.right_shoulder("wet", 0, 100).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "hot")
  for b in [@moonfuzzy.is_set("rh", "wet"), @moonfuzzy.is_set("x", "warm")] {
    for (left, right) in [("L", "R"), ("R", "L")] {
      let m = @moonfuzzy.system(
        [x, rh],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.either(a, b),
            @moonfuzzy.mamdani("y", left),
            1,
          ).unwrap(),
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", right), 1).unwrap(),
          @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", right), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for v in [1.0, 20.0, 35.0, 36.0, 40.0, 50.0, 744.0, 746.0, 1000.0] {
        for r in [25.0, 50.0] {
          for n in [2, 101] {
            let z = m
              .infer_mamdani_with(
                [v, r],
                n,
                @moonfuzzy.product_implication(),
                @moonfuzzy.probabilistic_aggregation(),
                @moonfuzzy.MeanOfMaximum,
              )
              .unwrap()[0]
            assert_eq(z, 50.0, msg="input=\{v} rh=\{r} got=\{z}")
          }
        }
      }
    }
  }
}

///|
test "folding two neighboring near-unit OR terms preserves an equal weighted peak" {
  let x = @moonfuzzy.variable("x", 0, 10000, [
    @moonfuzzy.right_shoulder("p", 9900, 10000).unwrap(),
    @moonfuzzy.right_shoulder("q", 0, 10000).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let q = @moonfuzzy.is_set("x", "q")
  for k in [3, 4, 5, 6] {
    let mut l = p
    let mut r = q
    for _ in 1..<(2 * k) {
      l = @moonfuzzy.either(l, p)
    }
    for _ in 1..<k {
      r = @moonfuzzy.either(r, q)
    }
    for w in [0.5, 1.0] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(l, @moonfuzzy.mamdani("y", "L"), w).unwrap(),
          @moonfuzzy.rule(r, @moonfuzzy.mamdani("y", "R"), w).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.product_implication(),
        ] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let a = m
            .infer_mamdani_with([9999], 11, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap()[0]
          assert_true(
            (a - 50).abs() < 1.0e-9,
            msg="k=\{k} weight=\{w} got=\{a}",
          )
        }
      }
    }
  }
}

///|
test "the same sigmoid in the premise or the consequent gives equal isolated peaks" {
  let x = @moonfuzzy.variable("x", 0, 1000, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  for z in [20.0, 35.0, 36.0, 37.0, 38.0, 40.0, 50.0, 80.0, 700.0] {
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.sigmoid("tip", -1, z).unwrap(),
      @moonfuzzy.triangle("R", 80, 90, 100).unwrap(),
    ]).unwrap()
    for w in [1.0, 0.5] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "on"),
            @moonfuzzy.mamdani("y", "tip"),
            w,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "s"),
            @moonfuzzy.mamdani("y", "R"),
            w,
          ).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      let a = m
        .infer_mamdani_with(
          [z],
          101,
          @moonfuzzy.product_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_eq(a, 45.0, msg="z=\{z} weight=\{w} actual=\{a}")
    }
  }
}

///|
test "swapping sigmoid factors in a product keeps both mirrored maxima" {
  for z in [20.0, 37.0, 40.0, 50.0, 80.0] {
    let x = @moonfuzzy.variable("x", 0, 100, [
      @moonfuzzy.sigmoid("p", 1, 100 - z).unwrap(),
      @moonfuzzy.sigmoid("q", 1, 100).unwrap(),
    ]).unwrap()
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.sigmoid("L", -1, 0).unwrap(),
      @moonfuzzy.sigmoid("R", 1, 100 - z).unwrap(),
    ]).unwrap()
    for
      (a, b, expected) in [
        (1.0, 1.0, 50.0),
        (0.99, 1.0, 100.0),
        (1.0, 0.99, 0.0),
      ] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "p"),
            @moonfuzzy.mamdani("y", "L"),
            a,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "q"),
            @moonfuzzy.mamdani("y", "R"),
            b,
          ).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 101] {
        let z = m
          .infer_mamdani_trace(
            [100],
            n,
            @moonfuzzy.product_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap().outputs[0].crisp_value
        assert_eq(z, expected)
      }
    }
  }
}

///|
test "a shared decimal weight cannot merge a deep sigmoid tail with an attained unit peak" {
  let x = @moonfuzzy.variable("x", 0, 1000, [
    @moonfuzzy.sigmoid("hot", 4, 20).unwrap(),
    @moonfuzzy.right_shoulder("full", 10, 20).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  for w in [0.3, 0.5, 0.625, 0.8, 1.0] {
    for
      (l, r, expected) in [
        ("hot", "full", 80.0),
        ("full", "hot", 20.0),
        ("hot", "hot", 50.0),
      ] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", l),
            @moonfuzzy.mamdani("y", "L"),
            w,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", r),
            @moonfuzzy.mamdani("y", "R"),
            w,
          ).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for t in [30.0, 40.0, 100.0, 210.0] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let a = m
            .infer_mamdani_with(
              [t],
              2,
              @moonfuzzy.product_implication(),
              agg,
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          assert_eq(
            a,
            expected,
            msg="w=\{w} t=\{t} got=\{a} expected=\{expected}",
          )
        }
      }
    }
  }
}

///|
test "equal OR decompositions clip mirrored sigmoids and Gaussian widths identically" {
  let x = @moonfuzzy.variable("x", 0, 2500, [
    @moonfuzzy.right_shoulder("p", 2450, 2500).unwrap(),
    @moonfuzzy.right_shoulder("q", 0, 2500).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let q = @moonfuzzy.is_set("x", "q")
  let mut a = p
  let mut b = q
  for _ in 1..<10 {
    a = @moonfuzzy.either(a, p)
  }
  for _ in 1..<5 {
    b = @moonfuzzy.either(b, q)
  }
  for h in [39.0625, 39.125, 39.25, 40.0, 45.0] {
    for
      (l, r, expected) in [
        (
          @moonfuzzy.sigmoid("L", -1, h).unwrap(),
          @moonfuzzy.sigmoid("R", 1, 100 - h).unwrap(),
          50.0,
        ),
        (
          @moonfuzzy.gaussian("L", 20, 1).unwrap(),
          @moonfuzzy.gaussian("R", 80, 1).unwrap(),
          50.0,
        ),
        (
          @moonfuzzy.gaussian("L", 20, 1).unwrap(),
          @moonfuzzy.gaussian("R", 80, 2).unwrap(),
          60.0,
        ),
      ] {
      let y = @moonfuzzy.variable("y", 0, 100, [l, r]).unwrap()
      for (left, right) in [(a, b), (b, a)] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          [
            @moonfuzzy.rule(left, @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
            @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
          ],
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        let z = m
          .infer_mamdani_with(
            [2499],
            2,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()[0]
        assert_true(
          (z - expected).abs() < 1.0e-8,
          msg="h=\{h} got=\{z} expected=\{expected}",
        )
      }
    }
  }
}

///|
test "a nonlinear grade and its complement obey the same probability identity" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.gaussian("g", 0, 5).unwrap(),
    @moonfuzzy.right_shoulder("l", 0, 20).unwrap(),
  ]).unwrap()
  let z = @moonfuzzy.variable("z", 0, 10, [
    @moonfuzzy.right_shoulder("v", 0, 10).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  for key in ["s", "g", "l"] {
    let p = @moonfuzzy.is_set("x", key)
    let h = @moonfuzzy.is_set("z", "v")
    // S(p,(1-p)h) - S(p*p,h) = p(1-p)(1-2h).
    let a = @moonfuzzy.either(p, @moonfuzzy.both(@moonfuzzy.negate(p), h))
    let b = @moonfuzzy.either(@moonfuzzy.both(p, p), h)
    for (left, right, direction) in [(a, b, 1.0), (b, a, -1.0)] {
      let m = @moonfuzzy.system(
        [x, z],
        [y],
        [
          @moonfuzzy.rule(left, @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
          @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.product_implication(),
          @moonfuzzy.minimum_implication(),
        ] {
        for t in [2.0, 4.0, 6.0, 8.0, 10.0] {
          for u in [5.0, 4.0, 6.0] {
            let expected = 50.0 + 30.0 * (u - 5.0) * direction
            let result = m
              .infer_mamdani_trace(
                [t, u],
                2,
                imp,
                @moonfuzzy.maximum_aggregation(),
                @moonfuzzy.MeanOfMaximum,
              )
              .unwrap().outputs[0].crisp_value
            assert_true(
              (result - expected).abs() < 1.0e-9,
              msg="shape=\{key} x=\{t} z=\{u} actual=\{result} expected=\{expected}",
            )
          }
        }
      }
    }
  }
}

///|
test "a near-unit ramp ranks the same at a domain endpoint and in the premise" {
  let q = 0.1 + 0.2
  let s = @moonfuzzy.left_shoulder("s", 0.3, 10.3).unwrap()
  let x = @moonfuzzy.variable("x", 0, 10, [
    s,
    @moonfuzzy.left_shoulder("on", 1, 2).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", q, 10, [
    s,
    @moonfuzzy.triangle("t", 7, 8, 9).unwrap(),
  ]).unwrap()
  for w in [1.0, 0.5, 0.3] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(
          @moonfuzzy.is_set("x", "s"),
          @moonfuzzy.mamdani("y", "t"),
          w,
        ).unwrap(),
        @moonfuzzy.rule(
          @moonfuzzy.is_set("x", "on"),
          @moonfuzzy.mamdani("y", "s"),
          w,
        ).unwrap(),
      ],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for
      (v, expected) in [
        (q, (q + 8.0) / 2.0),
        (0.3, 8.0),
        (0.3000000000000001, q),
      ] {
      for n in [2, 101] {
        let a = m
          .infer_mamdani_with(
            [v],
            n,
            @moonfuzzy.product_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()[0]
        assert_true(
          (a - expected).abs() < 1.0e-10,
          msg="w=\{w} v=\{v} expected=\{expected} got=\{a}",
        )
      }
    }
  }
}

///|
test "equivalent complemented rules agree in both peak and area comparisons" {
  let x = @moonfuzzy.variable("x", 0, 4, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.gaussian("g", 0, 2).unwrap(),
    @moonfuzzy.right_shoulder("h", 2, 4).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  for k in ["s", "g"] {
    let p = @moonfuzzy.is_set("x", k)
    // S(p,p)/2 = p * S(1-p,1/2).
    let a = @moonfuzzy.either(p, p)
    let b = @moonfuzzy.both(
      p,
      @moonfuzzy.either(@moonfuzzy.negate(p), @moonfuzzy.is_set("x", "h")),
    )
    for (l, r) in [("L", "R"), ("R", "L")] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", l), 0.5).unwrap(),
          @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", r), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.product_implication(),
        ] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          for
            (mode, expected) in [
              (@moonfuzzy.Bisector, 30.0),
              (@moonfuzzy.MeanOfMaximum, 50.0),
            ] {
            let actual = m.infer_mamdani_with([3], 101, imp, agg, mode).unwrap()[0]
            assert_true(
              (actual - expected).abs() < 1.0e-8,
              msg="k=\{k} l=\{l} expected=\{expected} got=\{actual}",
            )
          }
        }
      }
    }
  }
}

///|
test "a cut beyond a domain edge cannot turn its rounded contact into a higher peak" {
  let x = @moonfuzzy.variable("x", 0, 2, [
    @moonfuzzy.right_shoulder("p", 0, 100).unwrap(),
    @moonfuzzy.right_shoulder("h", 0, 2).unwrap(),
    @moonfuzzy.right_shoulder("full", 0, 1).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let mut t = p
  for _ in 0..<6 {
    t = @moonfuzzy.both(t, p)
  }
  let cap = @moonfuzzy.either(@moonfuzzy.is_set("x", "h"), t)
  let full = @moonfuzzy.is_set("x", "full")
  // Each shoulder reaches exactly 1/2. S(1/2, 0.01^7) is above
  // that maximum even when the crossing rounds to the output edge.
  for v in [0.0, 100.0, 300.0] {
    let y = @moonfuzzy.variable("y", v, v + 100, [
      @moonfuzzy.left_shoulder("L", v - 1, v + 1).unwrap(),
      @moonfuzzy.right_shoulder("R", v + 99, v + 101).unwrap(),
    ]).unwrap()
    for (a, b) in [(full, cap), (cap, full), (cap, cap)] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
          @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        agg in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        for
          (mode, expected) in [
            (@moonfuzzy.MeanOfMaximum, v + 50),
            (@moonfuzzy.Bisector, v + 1),
          ] {
          let a = m
            .infer_mamdani_with(
              [1],
              101,
              @moonfuzzy.minimum_implication(),
              agg,
              mode,
            )
            .unwrap()[0]
          assert_true(
            (a - expected).abs() < 1.0e-8,
            msg="v=\{v} got=\{a} expected=\{expected}",
          )
        }
      }
    }
  }
}

///|
test "the same rounded unit premise scales both sides of an area gap" {
  let x = @moonfuzzy.variable("x", 0, 100, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.right_shoulder("l", 0, 100).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("wide", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("narrow", 70, 75, 80).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "l")
  let mut folded = p
  for _ in 0..<5 {
    folded = @moonfuzzy.either(folded, p)
  }
  for
    (a, v) in [
      (@moonfuzzy.is_set("x", "s"), 40.0),
      (folded, 99.9),
      (folded, 100.0),
    ] {
    for (w, side) in [(0.5, 0), (0.49, 1), (0.51, -1)] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "wide"), w).unwrap(),
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "narrow"), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        agg in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        for n in [2, 101] {
          let b = m
            .infer_mamdani_trace(
              [v],
              n,
              @moonfuzzy.product_implication(),
              agg,
              @moonfuzzy.Bisector,
            )
            .unwrap().outputs[0].crisp_value
          // At w=1/2 both areas are exactly 5p, even when p rounds to 1.
          if side == 0 {
            assert_eq(b, 30.0)
          } else if side > 0 {
            assert_true(b >= 70)
          } else {
            assert_true(b < 30)
          }
        }
      }
    }
  }
}

///|
test "endpoint sigmoid and ramp preserve the same microscopic half-cut after translation" {
  let x = @moonfuzzy.variable("x", 0, 100, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "s")
  for a in [0.0, 30.0, -23.0] {
    for (slope, expected) in [(1.0, 5.0), (0.5, 10.0 / 3.0)] {
      let y = @moonfuzzy.variable("y", a, a + 10, [
        @moonfuzzy.sigmoid("L", -slope, a).unwrap(),
        @moonfuzzy.right_shoulder("R", a + 8, a + 12).unwrap(),
      ]).unwrap()
      let m = @moonfuzzy.system(
        [x],
        [y],
        ["L", "R"].map(n => {
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", n), 0.5).unwrap()
        }),
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      // For t = 1-sigmoid(x), widths are log((1+t)/(1-t))/slope
      // and 2t. At x >= 32 the ratio is 1/slope within test precision.
      for t in [40.0, 32.0, 36.0, 37.0, 50.0, 100.0] {
        for n in [2, 101] {
          let z = m
            .infer_mamdani_with(
              [t],
              n,
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          assert_true(
            (z - a - expected).abs() < 1.0e-8,
            msg="x=\{t} origin=\{a} actual=\{z} expected=\{expected+a}",
          )
        }
      }
    }
  }
}

///|
test "a shared saturated clip preserves the inverse slope ratio at both endpoints" {
  let x = @moonfuzzy.variable("x", 0, 1000, [
    @moonfuzzy.sigmoid("p", 1, 0).unwrap(),
    @moonfuzzy.sigmoid("q", 1, -33).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let a = @moonfuzzy.both(p, @moonfuzzy.is_set("x", "q"))
  for t in [39.0, 42.0, 60.0, 705.0] {
    for o in [0.0, 30.0, -100.0] {
      let y = @moonfuzzy.variable("y", o, o + 100, [
        @moonfuzzy.sigmoid("L", -1, o + t).unwrap(),
        @moonfuzzy.sigmoid("R", 3, o + 100 - t / 3).unwrap(),
      ]).unwrap()
      for (ant, expected) in [(a, 25.0), (p, 50.0)] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          ["L", "R"].map(n => {
            @moonfuzzy.rule(ant, @moonfuzzy.mamdani("y", n), 1).unwrap()
          }),
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        // Equal endpoint logits t. A lower common clip makes widths d and d/3;
        // at exact contact only two points remain, of equal weight.
        for count in [2, 101] {
          let z = m
            .infer_mamdani_with(
              [t],
              count,
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          assert_true(
            (z - o - expected).abs() < 1.0e-8,
            msg="origin=\{o} t=\{t} z=\{z} expected=\{o+expected}",
          )
        }
      }
    }
  }
}

///|
test "minimum-clipped equal areas survive a cut rounded onto just one vertex" {
  let x = @moonfuzzy.variable("x", 0, 512, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.right_shoulder("p", 0, 512).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let mut folded = p
  for _ in 0..<3 {
    folded = @moonfuzzy.either(folded, p)
  }
  // 1 - (1/512)^4 * (1/256)^2 = 1 - 2^-52, exactly representable.
  let q = @moonfuzzy.is_set("r", "q")
  let a = @moonfuzzy.either(folded, @moonfuzzy.either(q, q))
  let r = @moonfuzzy.variable("r", 0, 512, [
    @moonfuzzy.right_shoulder("q", 0, 512).unwrap(),
  ]).unwrap()
  for o in [0.0, 100.0, -20.0] {
    let y = @moonfuzzy.variable("y", o - 100, o + 100, [
      @moonfuzzy.triangle("A", o - 90, o - 80, o - 70).unwrap(),
      @moonfuzzy.triangle("B", o - 10, o, o + 10).unwrap(),
    ]).unwrap()
    for
      (ant, v, w) in [
        (a, 511.0, 510.0),
        (a, 511.0, 511.0),
        (a, 512.0, 512.0),
        (@moonfuzzy.is_set("x", "s"), 40.0, 0.0),
      ] {
      let m = @moonfuzzy.system(
        [x, r],
        [y],
        ["A", "B"].map(n => {
          @moonfuzzy.rule(ant, @moonfuzzy.mamdani("y", n), 1).unwrap()
        }),
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        agg in [
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.probabilistic_aggregation(),
        ] {
        for n in [2, 11, 101] {
          let b = m
            .infer_mamdani_trace(
              [v, w],
              n,
              @moonfuzzy.minimum_implication(),
              agg,
              @moonfuzzy.Bisector,
            )
            .unwrap().outputs[0].crisp_value
          assert_eq(b, o - 70)
        }
      }
    }
  }
}

///|
test "a dominated rule cannot move a shared clip boundary in either rule order" {
  let x = @moonfuzzy.variable("x", 0, 512, [
    @moonfuzzy.right_shoulder("u", 0, 1).unwrap(),
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.right_shoulder("p", 0, 512).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("a", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("b", 70, 80, 90).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let mut folded = p
  for _ in 0..<5 {
    folded = @moonfuzzy.either(folded, p)
  }
  let u = @moonfuzzy.is_set("x", "u")
  for (q, v) in [(@moonfuzzy.is_set("x", "s"), 40.0), (folded, 511.0)] {
    for w in [0.3, 0.5, 0.75, 1.0] {
      let l = @moonfuzzy.rule(u, @moonfuzzy.mamdani("y", "a"), w).unwrap()
      let h = @moonfuzzy.rule(u, @moonfuzzy.mamdani("y", "b"), w).unwrap()
      let d = @moonfuzzy.rule(q, @moonfuzzy.mamdani("y", "b"), w).unwrap()
      // max(min(w,r),min(w*q,r)) == min(w,r) for all q in [0,1].
      for rs in [[l, h], [l, h, d], [d, h, l]] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          rs,
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for n in [2, 101] {
          let b = m
            .infer_mamdani_with(
              [v],
              n,
              @moonfuzzy.minimum_implication(),
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.Bisector,
            )
            .unwrap()[0]
          assert_eq(b, 30.0)
        }
      }
    }
  }
}

///|
test "two clipped probability ramps sharing a one-third cut have one continuous seam" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("p", 0, 3).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  for k in [1.0, 3.0] {
    let y = @moonfuzzy.variable("y", 0, k * 100, [
      @moonfuzzy.trapezoid("a", 2 * k, 2 * k, 14 * k, 14 * k).unwrap(),
      @moonfuzzy.triangle("b", 82 * k, 85 * k, 89 * k).unwrap(),
      @moonfuzzy.triangle("c", 86 * k, 91 * k, 94 * k).unwrap(),
    ]).unwrap()
    let rs = ["a", "b", "c"].map(n => {
      @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", n), 1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rs, @moonfuzzy.min_max_connective()).unwrap()
    // Both changes of slope occur at 263/3. The union has area 25/6 - 1/6 = 4, as does the rectangle.
    for n in [2, 101, 1001] {
      let z = m
        .infer_mamdani_with(
          [1],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.Bisector,
        )
        .unwrap()[0]
      assert_eq(z, 14 * k)
    }
  }
}

///|
test "a narrow linear maximum touching a decimal domain uses a common local origin" {
  let x = @moonfuzzy.variable("x", 0, 100, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.right_shoulder("p", 0, 100).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let mut a = p
  for _ in 1..<8 {
    a = @moonfuzzy.either(a, p)
  }
  for o in [641.0, 51.0, -203.0, 0.0] {
    let at = v => (o + v * 10) / 10
    for (d, w) in [(0.0, 1.0), (1.0, 0.5)] {
      let y = @moonfuzzy.variable("y", at(0), at(100), [
        @moonfuzzy.left_shoulder("l", at(-d), at(1)).unwrap(),
        @moonfuzzy.right_shoulder("r", at(99), at(100 + d)).unwrap(),
      ]).unwrap()
      for
        (ant, v) in [
          (@moonfuzzy.is_set("x", "s"), 34.0),
          (@moonfuzzy.is_set("x", "s"), 40.0),
          (a, 99.0),
        ] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          ["l", "r"].map(n => {
            @moonfuzzy.rule(ant, @moonfuzzy.mamdani("y", n), w).unwrap()
          }),
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let z = m
            .infer_mamdani_with(
              [v],
              2,
              @moonfuzzy.minimum_implication(),
              agg,
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          assert_true(
            (z - at(50)).abs() < 1.0e-8,
            msg="offset=\{o} d=\{d} v=\{v} z=\{z}",
          )
        }
      }
    }
  }
}

///|
test "a translated interior triangle keeps its narrow top next to an integer peak" {
  let sensor = @moonfuzzy.variable("T", 0, 60, [
    @moonfuzzy.sigmoid("hot", 4, 20).unwrap(),
    @moonfuzzy.gaussian("mild", 20, 1.5).unwrap(),
    @moonfuzzy.right_shoulder("on", 10, 20).unwrap(),
  ]).unwrap()
  for (a, b, c) in [(70.1, 80.1, 90.1), (70.3, 80.3, 90.3), (70.0, 80.0, 90.0)] {
    let fan = @moonfuzzy.variable("fan", 0, 100, [
      @moonfuzzy.triangle("slow", 10, 20, 30).unwrap(),
      @moonfuzzy.triangle("fast", a, b, c).unwrap(),
    ]).unwrap()
    for
      p in [
        @moonfuzzy.is_set("T", "hot"),
        @moonfuzzy.negate(@moonfuzzy.is_set("T", "mild")),
        @moonfuzzy.is_set("T", "on"),
      ] {
      let m = @moonfuzzy.system(
        [sensor],
        [fan],
        ["slow", "fast"].map(n => {
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("fan", n), 1).unwrap()
        }),
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for v in [25.0, 38.0, 39.0, 40.0] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let z = m
            .infer_mamdani_trace(
              [v],
              2,
              @moonfuzzy.minimum_implication(),
              agg,
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap().outputs[0].crisp_value
          // The lobes have equal widths for every shared clip, including
          // the limit of two isolated points at full activation.
          assert_true(
            (z - (20 + b) / 2).abs() < 1.0e-8,
            msg="v=\{v} b=\{b} z=\{z}",
          )
        }
      }
    }
  }
}

///|
test "extending an unrelated domain edge cannot broaden two intersecting point maxima" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.right_shoulder("half", 0, 10).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "half")
  for limit in [100.0, 100.1, 101.3] {
    let y = @moonfuzzy.variable("y", 0, limit, [
      @moonfuzzy.left_shoulder("l", 0, 49).unwrap(),
      @moonfuzzy.triangle("m", 0, 49, 98).unwrap(),
      @moonfuzzy.right_shoulder("r", 49, 98).unwrap(),
    ]).unwrap()
    let rs = ["l", "m", "r"].map(n => {
      @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", n), 1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rs, @moonfuzzy.min_max_connective()).unwrap()
    // The two overlaps are exactly {24.5} and {73.5}, both of height 0.75.
    for n in [2, 101, 1001] {
      let z = m
        .infer_mamdani_with(
          [5],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_eq(z, 49.0)
    }
  }
}

///|
test "coincident two-thirds cuts are one exact breakpoint in the probability sum" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("p", 0, 3).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "p")
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("a", 0, 11, 16).unwrap(),
    @moonfuzzy.triangle("b", 10, 14, 24).unwrap(),
    @moonfuzzy.triangle("c", 60, 70, 87).unwrap(),
  ]).unwrap()
  // At h=2/3 the first two caps meet at 38/3. Each side has area 12:
  // (16+14)*4/9 - 6*4/9/2 == 27*4/9.
  for names in [["a", "b", "c"], ["c", "b", "a"]] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      names.map(n => @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", n), 1).unwrap()),
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for n in [2, 101, 301, 1001] {
      let z = m
        .infer_mamdani_with(
          [2],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.Bisector,
        )
        .unwrap()[0]
      assert_eq(z, 24.0)
    }
  }
}

///|
test "mirror gaps keep the first bisector across grid changes and translations" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.right_shoulder("a", 0, 1).unwrap(),
    @moonfuzzy.left_shoulder("b", 1, 2).unwrap(),
  ]).unwrap()
  for offset in [0.0, -50.0, 0.3] {
    let y = @moonfuzzy.variable("y", offset, 100 + offset, [
      @moonfuzzy.triangle("l1", 10 + offset, 20 + offset, 30 + offset).unwrap(),
      @moonfuzzy.triangle("l2", 10 + offset, 15 + offset, 25 + offset).unwrap(),
      @moonfuzzy.triangle("r1", 70 + offset, 80 + offset, 90 + offset).unwrap(),
      @moonfuzzy.triangle("r2", 75 + offset, 85 + offset, 90 + offset).unwrap(),
    ]).unwrap()
    let a = @moonfuzzy.is_set("x", "a")
    let b = @moonfuzzy.is_set("x", "b")
    let l1 = @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l1"), 1).unwrap()
    let l2 = @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "l2"), 1).unwrap()
    let r1 = @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "r1"), 1).unwrap()
    let r2 = @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "r2"), 1).unwrap()
    let m = @moonfuzzy.system(
      [x],
      [y],
      [l1, l2, r1, r2],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for
      g in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      for k in [11, 12, 13, 24, 1000, 1001] {
        let z = m
          .infer_mamdani_trace(
            [1],
            k,
            @moonfuzzy.minimum_implication(),
            g,
            @moonfuzzy.Bisector,
          )
          .unwrap().outputs[0]
        assert_eq(z.crisp_value, 30 + offset)
        assert_eq(
          m
          .infer_mamdani_with(
            [1],
            k,
            @moonfuzzy.product_implication(),
            g,
            @moonfuzzy.Bisector,
          )
          .unwrap()[0],
          30 + offset,
        )
      }
    }
    // A real one-bit difference must not be treated as a symmetric tie.
    let weak = @moonfuzzy.rule(
      a,
      @moonfuzzy.mamdani("y", "l1"),
      0.9999999999999999,
    ).unwrap()
    let uneven = @moonfuzzy.system(
      [x],
      [y],
      [weak, l2, r1, r2],
      @moonfuzzy.min_max_connective(),
    ).unwrap()
    for
      g in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      assert_true(
        uneven
        .infer_mamdani_with(
          [1],
          12,
          @moonfuzzy.product_implication(),
          g,
          @moonfuzzy.Bisector,
        )
        .unwrap()[0] >=
        70 + offset,
      )
    }
  }
}

///|
test "equal Gaussian distances and products rank together without merging distinct peaks" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("lo", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("hi", 70, 80, 90).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "A")
  let b = @moonfuzzy.is_set("x", "B")
  let p = @moonfuzzy.both(a, a)
  let hi = @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "hi"), 1).unwrap()
  for
    (ca, cb, s, t, u, cond, expected) in [
      (0.2, 0.4, 0.1, 0.1, 0.3, a, 50.0),
      (2.0, 4.0, 1.0, 1.0, 3.0, a, 50.0),
      (0.2, 0.4, 0.1, 0.1, 0.31, a, 80.0),
      (0.0, 0.0, 2.0, 1.0, 0.75, @moonfuzzy.both(p, p), 50.0),
      (
        0.0,
        0.0,
        2.0,
        1.0,
        0.75,
        @moonfuzzy.both(@moonfuzzy.both(p, p), @moonfuzzy.is_set("x", "on")),
        50.0,
      ),
    ] {
    let x = @moonfuzzy.variable("x", 0, 10, [
      @moonfuzzy.gaussian("A", ca, s).unwrap(),
      @moonfuzzy.gaussian("B", cb, t).unwrap(),
      @moonfuzzy.left_shoulder("on", 10, 11).unwrap(),
    ]).unwrap()
    let lo = @moonfuzzy.rule(cond, @moonfuzzy.mamdani("y", "lo"), 1).unwrap()
    let m = @moonfuzzy.system(
      [x],
      [y],
      [lo, hi],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for k in [2, 101] {
      let trace = m
        .infer_mamdani_trace(
          [u],
          k,
          @moonfuzzy.product_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()
      assert_eq(trace.outputs[0].crisp_value, expected)
      if expected == 50 {
        assert_eq(
          m.activations([u]).unwrap()[0].weighted_grade,
          m.activations([u]).unwrap()[1].weighted_grade,
        )
      }
    }
  }
}

///|
test "probability sums preserve ordering and repeated coverage stays at its mean" {
  let a = @moonfuzzy.or_probabilistic(0.2, 0.375)
  assert_eq(a, 0.5)
  assert_true(
    @moonfuzzy.or_probabilistic(0.3 - 0.2, 0.4) <=
    @moonfuzzy.or_probabilistic(0.1, 0.4),
  )
  let x = @moonfuzzy.variable("x", 0, 2, [@moonfuzzy.singleton("t", 1).unwrap()]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 10, []).unwrap()
  for w in [a, 0.1, 0.7, 0.9] {
    let r = @moonfuzzy.rule(
      @moonfuzzy.is_set("x", "t"),
      @moonfuzzy.sugeno_constant("y", 7),
      w,
    ).unwrap()
    let s = @moonfuzzy.system(
      [x],
      [y],
      [r],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for n in [3, 11, 1000] {
      let rows = Array::make(n, [1.0])
      let c = s.coverage(rows, w).unwrap()
      assert_eq(c.average_strength, c.weakest_strength)
      assert_eq(
        s.coverage(rows, c.average_strength).unwrap().covered_samples,
        n,
      )
    }
  }
}

///|
// The low part of (n+1)*(n-1) must survive cancellation against n*n.
test "opposing Sugeno products retain the sign of the residual" {
  let a = @moonfuzzy.variable("a", 0, 200000000, [
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  let b = @moonfuzzy.variable("b", 0, 200000000, []).unwrap()
  let y = @moonfuzzy.variable("y", -1, 1, []).unwrap()
  let c = @moonfuzzy.sugeno_linear("y", 0.5, [99999999, -100000000])
  let r = @moonfuzzy.rule(@moonfuzzy.is_set("a", "on"), c, 1).unwrap()
  let s = @moonfuzzy.system([a, b], [y], [r], @moonfuzzy.min_max_connective()).unwrap()
  let row : Array[Double] = [100000001, 100000000]
  let one = s.infer_sugeno(row).unwrap()[0]
  let batch = s.infer_sugeno_batch([row]).unwrap()[0][0]
  let term = s.sugeno_contributions("y", row).unwrap()[0].consequent_value
  assert_eq(one, -0.5)
  assert_eq(batch, -0.5)
  assert_eq(term, -0.5)
}

///|
test "nonlinear equal arguments keep both labels and closed endpoint cuts" {
  for
    (a, b, h) in [
      (
        @moonfuzzy.gaussian("A", -0.6, 0.6).unwrap(),
        @moonfuzzy.gaussian("B", 0.9, 0.4).unwrap(),
        0.3246524673583497,
      ),
      (
        @moonfuzzy.sigmoid("A", -1.5, -1.1).unwrap(),
        @moonfuzzy.sigmoid("B", 3.5, 0.9).unwrap(),
        0.1090968211956129,
      ),
    ] {
    let v = @moonfuzzy.variable("x", -2, 2, [a, b]).unwrap()
    assert_eq(v.classify(0.3).unwrap().labels, ["A", "B"])
    for x in [0.29, 0.31] {
      assert_eq(v.classify(x).unwrap().labels.length(), 1)
    }
    let cut = b.alpha_cut(h, 0, 0.3).unwrap()
    guard cut is Some((_, end)) else { fail("missing closed cut") }
    assert_eq(end, 0.3)
    assert_eq(
      @moonfuzzy.sample_set(b, 0, 0.3, 4).unwrap().alpha_cut(h).unwrap(),
      Some((0.3, 0.3)),
    )
    let short = @moonfuzzy.variable("x", 0, 0.3, [b]).unwrap()
    assert_eq(short.partition_gaps(4, h).unwrap().map(g => g.sample_count), [3])
  }
}

///|
test "opposite clipped shoulders keep both probability peaks after translation" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 3).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "a")
  for o in [0.0, -5.0, -20.0] {
    let y = @moonfuzzy.variable("y", o, o + 10, [
      @moonfuzzy.left_shoulder("L", o, o + 10).unwrap(),
      @moonfuzzy.right_shoulder("R", o, o + 10).unwrap(),
    ]).unwrap()
    let rules = ["L", "R"].map(s => {
      @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", s), 1).unwrap()
    })
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    // The two maximum heights are 7/9, at one and two thirds.
    for n in [3, 31, 301] {
      let value = m
        .infer_mamdani_with(
          [2],
          n,
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_eq(value, o + 5)
    }
  }
}

///|
test "vertical side neighbors do not bias the bisector of overlapping mirror lobes" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.right_shoulder("a", 0, 3).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "a")
  let y = @moonfuzzy.variable("y", 100, 200, [
    @moonfuzzy.trapezoid("L", 95, 110, 120, 133).unwrap(),
    @moonfuzzy.trapezoid("R", 167, 180, 190, 205).unwrap(),
    @moonfuzzy.triangle("a", 98, 123, 132).unwrap(),
    @moonfuzzy.triangle("b", 168, 177, 202).unwrap(),
    @moonfuzzy.trapezoid("c", 103, 103, 122, 132).unwrap(),
    @moonfuzzy.trapezoid("d", 168, 178, 197, 197).unwrap(),
  ]).unwrap()
  let rules = []
  for (l, r, w) in [("L", "R", 0.25), ("a", "b", 0.6), ("c", "d", 0.1)] {
    for s in [l, r] {
      rules.push(@moonfuzzy.rule(p, @moonfuzzy.mamdani("y", s), w).unwrap())
    }
  }
  let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
  for n in [5, 101] {
    let z = m
      .infer_mamdani_trace(
        [1],
        n,
        @moonfuzzy.product_implication(),
        @moonfuzzy.probabilistic_aggregation(),
        @moonfuzzy.Bisector,
      )
      .unwrap().outputs[0]
    assert_eq(z.crisp_value, 133.0)
  }
}

///|
test "products of Gaussian factors retain the squared distance identity" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.both(
    @moonfuzzy.is_set("x", "a"),
    @moonfuzzy.is_set("x", "b"),
  )
  let q = @moonfuzzy.is_set("x", "c")
  for s in [6.0, 7.0, 9.0, 12.0] {
    let x = @moonfuzzy.variable("x", 0, 10, [
      @moonfuzzy.gaussian("a", 3, s).unwrap(),
      @moonfuzzy.gaussian("b", 4, s).unwrap(),
      @moonfuzzy.gaussian("c", 5, s).unwrap(),
    ]).unwrap()
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
        @moonfuzzy.rule(q, @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
      ],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    let h = m.activations([0]).unwrap()
    assert_eq(h[0].weighted_grade, h[1].weighted_grade)
    for
      (strategy, expected) in [
        (@moonfuzzy.MeanOfMaximum, 50.0),
        (@moonfuzzy.Bisector, 30.0),
      ] {
      assert_eq(
        m
        .infer_mamdani_with(
          [0],
          11,
          @moonfuzzy.product_implication(),
          @moonfuzzy.maximum_aggregation(),
          strategy,
        )
        .unwrap()[0],
        expected,
      )
    }
  }
}

///|
test "a Gaussian probabilistic OR split across rules preserves equal rectangles and peaks" {
  let x = @moonfuzzy.variable("x", -5, 5, [
    @moonfuzzy.gaussian("a", 1, 1).unwrap(),
    @moonfuzzy.gaussian("b", 2, 1).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "a")
  let b = @moonfuzzy.is_set("x", "b")
  for (l, r) in [("L", "R"), ("R", "L")] {
    for other in [a, b] {
      let rules = [(@moonfuzzy.either(a, other), l), (a, r), (other, r)].map(p => {
        @moonfuzzy.rule(p.0, @moonfuzzy.mamdani("y", p.1), 1).unwrap()
      })
      for box in [true, false] {
        let shapes = if box {
          [
            @moonfuzzy.trapezoid("L", 1, 1, 3, 3).unwrap(),
            @moonfuzzy.trapezoid("R", 7, 7, 9, 9).unwrap(),
          ]
        } else {
          [
            @moonfuzzy.triangle("L", 1, 2, 3).unwrap(),
            @moonfuzzy.triangle("R", 7, 8, 9).unwrap(),
          ]
        }
        let y = @moonfuzzy.variable("y", 0, 10, shapes).unwrap()
        let m = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for n in [2, 11, 101] {
          assert_eq(
            m
            .infer_mamdani_with(
              [0],
              n,
              @moonfuzzy.product_implication(),
              @moonfuzzy.probabilistic_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0],
            5,
          )
          if box {
            assert_eq(
              m
              .infer_mamdani_with(
                [0],
                n,
                @moonfuzzy.product_implication(),
                @moonfuzzy.probabilistic_aggregation(),
                @moonfuzzy.Bisector,
              )
              .unwrap()[0],
              3,
            )
          }
        }
      }
    }
  }
}

///|
test "a product of Gaussian complements retains its order through a common probability floor" {
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("L", 10, 20, 30).unwrap(),
    @moonfuzzy.triangle("R", 70, 80, 90).unwrap(),
  ]).unwrap()
  for (n, distance) in [(7, 8.0), (9, 19.0), (12, 39.0)] {
    let x = @moonfuzzy.variable("x", 0, 100, [
      @moonfuzzy.gaussian("a", distance, 100).unwrap(),
      @moonfuzzy.gaussian("b", distance + 1, 100).unwrap(),
      @moonfuzzy.left_shoulder("mid", -1, 1).unwrap(),
    ]).unwrap()
    for floor in [false, true] {
      let strength = key => {
        let factor = @moonfuzzy.negate(@moonfuzzy.is_set("x", key))
        let mut p = factor
        for _ in 1..<n {
          p = @moonfuzzy.both(p, factor)
        }
        if floor {
          @moonfuzzy.either(p, @moonfuzzy.is_set("x", "mid"))
        } else {
          p
        }
      }
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(strength("a"), @moonfuzzy.mamdani("y", "L"), 1).unwrap(),
          @moonfuzzy.rule(strength("b"), @moonfuzzy.mamdani("y", "R"), 1).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for samples in [2, 101] {
        let im = @moonfuzzy.product_implication()
        let ag = @moonfuzzy.maximum_aggregation()
        assert_eq(
          m
          .infer_mamdani_with([0], samples, im, ag, @moonfuzzy.MeanOfMaximum)
          .unwrap()[0],
          80,
        )
        let bis = m
          .infer_mamdani_with([0], samples, im, ag, @moonfuzzy.Bisector)
          .unwrap()[0]
        assert_true(bis >= 70 && bis <= 80)
      }
    }
  }
}

///|
test "reflecting clipped nonlinear peaks keeps their center without hiding a weight change" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.singleton("on", 1).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "on")
  for (c, s) in [(20.0, 13.0), (11.3, 3.2)] {
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.gaussian("L", c, s).unwrap(),
      @moonfuzzy.gaussian("R", 100 - c, s).unwrap(),
    ]).unwrap()
    for w in [0.69, 0.7, 0.71] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "L"), 0.7).unwrap(),
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "R"), w).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for n in [2, 101, 102, 1001] {
        let q = m
          .infer_mamdani_with(
            [1],
            n,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.probabilistic_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()[0]
        if w == 0.7 {
          assert_true((q - 50).abs() < 1.0e-9)
        } else {
          assert_true((q - 50) * (w - 0.7) > 0)
        }
      }
    }
  }
}

///|
test "translated smooth landmarks and reciprocal slopes preserve reflected maxima" {
  let x = @moonfuzzy.variable("x", 0, 1, [
    @moonfuzzy.singleton("on", 1).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("x", "on")
  // Integer ticks define the reflection independently of the model.
  // Include half-height cuts where the crossing coincides with a center.
  for i in [4, 31, 51, 140, 191, 199] {
    let l = i * 367 % 339 - 171
    let c = 13 + i * 619 % 370
    let lo = l.to_double() / 10.0
    let hi = (1000 + l).to_double() / 10.0
    let a = (l + c).to_double() / 10.0
    let b = (l + 1000 - c).to_double() / 10.0
    let mid = (500 + l).to_double() / 10.0
    let s = (20 + i * 47 % 220).to_double() / 10.0
    let w = (10 + i * 13 % 89).to_double() / 100.0
    for
      (ls, rs) in [
        (
          @moonfuzzy.gaussian("l", a, s).unwrap(),
          @moonfuzzy.gaussian("r", b, s).unwrap(),
        ),
        (
          @moonfuzzy.sigmoid("l", -1 / s, a).unwrap(),
          @moonfuzzy.sigmoid("r", 1 / s, b).unwrap(),
        ),
      ] {
      let y = @moonfuzzy.variable("y", lo, hi, [ls, rs]).unwrap()
      let sys = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "l"), w).unwrap(),
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "r"), w).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 7, 33, 64] {
        for
          imp in [
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.product_implication(),
          ] {
          let mom = sys
            .infer_mamdani_with(
              [1],
              n,
              imp,
              @moonfuzzy.probabilistic_aggregation(),
              @moonfuzzy.MeanOfMaximum,
            )
            .unwrap()[0]
          assert_true((mom - mid).abs() < 1.0e-8)
        }
      }
    }
  }
}

///|
test "Gaussian factors spanning a rule and its domain-limited consequent rank as one product" {
  // At 3, the left peak has squared distances 3²+4² and the right
  // peak has 5²+0². The common width makes their exponents equal.
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.gaussian("a", 0, 5).unwrap(),
    @moonfuzzy.gaussian("b", -2, 5).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.gaussian("L", -4, 5).unwrap(),
    @moonfuzzy.gaussian("R", 10, 5).unwrap(),
  ]).unwrap()
  for
    (w, expected) in [
      (0.49999999999999, 0.0),
      (0.5, 5.0),
      (0.50000000000001, 10.0),
    ] {
    for
      op in [
        @moonfuzzy.min_max_connective(),
        @moonfuzzy.product_probabilistic_connective(),
      ] {
      let sys = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "a"),
            @moonfuzzy.mamdani("y", "L"),
            0.5,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "b"),
            @moonfuzzy.mamdani("y", "R"),
            w,
          ).unwrap(),
        ],
        op,
      ).unwrap()
      for n in [2, 8, 101] {
        let t = sys
          .infer_mamdani_trace(
            [3],
            n,
            @moonfuzzy.product_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap()
        assert_eq(t.outputs[0].crisp_value, expected)
      }
    }
  }
}
