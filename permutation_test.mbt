///|
test "Gaussian factor permutation" {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.gaussian("g", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.triangle("l", 0.0, 2.0, 4.0).unwrap(),
    @moonfuzzy.right_shoulder("r", 6.0, 10.0).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  let a = @moonfuzzy.both(@moonfuzzy.negate(g), @moonfuzzy.both(g, g))
  let b = @moonfuzzy.both(g, @moonfuzzy.both(g, @moonfuzzy.negate(g)))
  let reference : Array[Array[Double]] = [[], []]
  for (num, pair) in [(0, (a, a)), (1, (a, b)), (2, (b, a)), (3, (b, b))] {
    let rules = [
      @moonfuzzy.rule(pair.0, @moonfuzzy.mamdani("y", "l"), 1.0).unwrap(),
      @moonfuzzy.rule(pair.1, @moonfuzzy.mamdani("y", "r"), 1.0).unwrap(),
    ]
    let m = @moonfuzzy.system(
      [x],
      [y],
      rules,
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for idx, n in [11, 101] {
      let imp = @moonfuzzy.product_implication()
      let agg = @moonfuzzy.maximum_aggregation()
      let t = m
        .infer_mamdani_trace([1.0], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()
      let mom = t.outputs[0].crisp_value
      let bis = m
        .infer_mamdani_with([1.0], n, imp, agg, @moonfuzzy.Bisector)
        .unwrap()[0]
      let curve = t.outputs[0].aggregate_grades
      if num == 0 {
        reference[idx] = curve
      }
      assert_eq(curve, reference[idx])
      assert_eq(
        mom,
        m
        .infer_mamdani_with([1.0], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0],
      )
      assert_eq(mom, 6.0)
      let bt = m
        .infer_mamdani_trace([1.0], n, imp, agg, @moonfuzzy.Bisector)
        .unwrap().outputs[0]
      assert_eq(bt.aggregate_grades, curve)
      assert_eq(bt.crisp_value, bis)
      assert_eq(bis, 4.0)
    }
  }
}

///|
test "permuting probability aggregation rules" {
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [
    @moonfuzzy.gaussian("g", 0.0, 1.0).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, [
    @moonfuzzy.triangle("l", 0.0, 2.0, 4.0).unwrap(),
    @moonfuzzy.right_shoulder("r", 6.0, 10.0).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  let f = @moonfuzzy.negate(g)
  let a = [f, f, g]
  let b = [g, f, f]
  let reference : Array[Array[Double]] = [[], []]
  for (num, pair) in [(0, (a, a)), (1, (a, b)), (2, (b, a)), (3, (b, b))] {
    let rules = []
    for (label, premises) in [("l", pair.0), ("r", pair.1)] {
      for p in premises {
        rules.push(
          @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", label), 1.0).unwrap(),
        )
      }
    }
    let m = @moonfuzzy.system([x], [y], rules, @moonfuzzy.min_max_connective()).unwrap()
    for idx, n in [11, 101] {
      let imp = @moonfuzzy.product_implication()
      let agg = @moonfuzzy.probabilistic_aggregation()
      let t = m
        .infer_mamdani_trace([1.0], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()
      let out = t.outputs[0]
      let mom = out.crisp_value
      let curve = t.outputs[0].aggregate_grades
      if num == 0 {
        reference[idx] = curve
      }
      assert_eq(curve, reference[idx])
      assert_eq(
        mom,
        m
        .infer_mamdani_with([1.0], n, imp, agg, @moonfuzzy.MeanOfMaximum)
        .unwrap()[0],
      )
      assert_eq(mom, 6.0)
    }
  }
}

///|
test "three independent sensors, changing order only" {
  let x = ["temperature", "humidity", "load"].map(n => {
    @moonfuzzy.variable(n, -5.0, 5.0, [
      @moonfuzzy.gaussian("normal", 0.0, 1.0).unwrap(),
    ]).unwrap()
  })
  let t = @moonfuzzy.is_set("temperature", "normal")
  let h = @moonfuzzy.is_set("humidity", "normal")
  let z = @moonfuzzy.is_set("load", "normal")
  let y = @moonfuzzy.variable("power", 0.0, 100.0, [
    @moonfuzzy.triangle("low", 5.0, 15.0, 25.0).unwrap(),
    @moonfuzzy.triangle("high", 75.0, 85.0, 95.0).unwrap(),
  ]).unwrap()
  let imp = @moonfuzzy.product_implication()
  for
    row in [
      [1.0, 1.0, 1.0],
      [0.5, 1.5, 1.0],
      [1.0, 2.0, 1.5],
      [0.75, -1.0, 0.5],
    ] {
    for prob in [false, true] {
      let agg = if prob {
        @moonfuzzy.probabilistic_aggregation()
      } else {
        @moonfuzzy.maximum_aggregation()
      }
      let p = if prob {
        [@moonfuzzy.negate(t), @moonfuzzy.negate(h), z]
      } else {
        [@moonfuzzy.both(@moonfuzzy.negate(z), @moonfuzzy.both(t, h))]
      }
      let q = if prob {
        [z, @moonfuzzy.negate(h), @moonfuzzy.negate(t)]
      } else {
        [@moonfuzzy.both(h, @moonfuzzy.both(t, @moonfuzzy.negate(z)))]
      }
      for n in [101, 1001] {
        let mut previous = []
        for i, (l, r) in [(p, p), (p, q), (q, p), (q, q)] {
          let rules = []
          for (ps, label) in [(l, "low"), (r, "high")] {
            for a in ps {
              rules.push(
                @moonfuzzy.rule(a, @moonfuzzy.mamdani("power", label), 1.0).unwrap(),
              )
            }
          }
          let model = @moonfuzzy.system(
            x,
            [y],
            rules,
            @moonfuzzy.product_probabilistic_connective(),
          ).unwrap()
          let trace = model
            .infer_mamdani_trace(row, n, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap().outputs[0]
          if i == 0 {
            previous = trace.aggregate_grades
          }
          assert_eq(trace.aggregate_grades, previous)
          let mom = trace.crisp_value
          let centroid = model
            .infer_mamdani_with(row, n, imp, agg, @moonfuzzy.SampledCentroid)
            .unwrap()[0]
          assert_true((centroid - 50.0).abs() < 1.0e-9)
          assert_eq(mom, 50.0)
          if !prob {
            let bisector = model
              .infer_mamdani_with(row, n, imp, agg, @moonfuzzy.Bisector)
              .unwrap()[0]
            assert_eq(bisector, 25.0)
          }
        }
      }
    }
  }
}

///|
test "splitting a squared distance under a complement preserves ties and strict weights" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.gaussian("a", 3, 5).unwrap(),
    @moonfuzzy.gaussian("b", 4, 5).unwrap(),
    @moonfuzzy.gaussian("c", 5, 5).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.triangle("l", 1, 2, 3).unwrap(),
    @moonfuzzy.triangle("r", 7, 8, 9).unwrap(),
  ]).unwrap()
  let a = @moonfuzzy.is_set("x", "a")
  let b = @moonfuzzy.is_set("x", "b")
  let c = @moonfuzzy.is_set("x", "c")
  let p = @moonfuzzy.both(@moonfuzzy.negate(a), @moonfuzzy.both(a, b))
  let q = @moonfuzzy.negate(@moonfuzzy.either(@moonfuzzy.negate(c), a))
  for
    (w, expected) in [
      (0.49999999999999994, 2.0),
      (0.5, 5.0),
      (0.5000000000000001, 8.0),
    ] {
    let m = @moonfuzzy.system(
      [x],
      [y],
      [
        @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", "l"), 0.5).unwrap(),
        @moonfuzzy.rule(q, @moonfuzzy.mamdani("y", "r"), w).unwrap(),
      ],
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for
      agg in [
        @moonfuzzy.maximum_aggregation(),
        @moonfuzzy.probabilistic_aggregation(),
      ] {
      let mom = m
        .infer_mamdani_with(
          [0],
          11,
          @moonfuzzy.product_implication(),
          agg,
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_eq(mom, expected)
    }
  }
}

///|
test "a strictly positive Gaussian contribution improves a partial peak" {
  let y = @moonfuzzy.variable("y", 0, 10, [
    @moonfuzzy.triangle("l", 1, 2, 3).unwrap(),
    @moonfuzzy.triangle("r", 7, 8, 9).unwrap(),
  ]).unwrap()
  for center in [0.5, 1.0, 1.5, 2.0, 2.5, 3.0] {
    let x = @moonfuzzy.variable("x", 0, 10, [
      @moonfuzzy.gaussian("a", center, 1).unwrap(),
      @moonfuzzy.gaussian("b", 10, 1).unwrap(),
    ]).unwrap()
    let a = @moonfuzzy.is_set("x", "a")
    let b = @moonfuzzy.is_set("x", "b")
    for split in [false, true] {
      let rules = [@moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), 1).unwrap()]
      for right in (if split { [a, b] } else { [@moonfuzzy.either(a, b)] }) {
        rules.push(
          @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "r"), 1).unwrap(),
        )
      }
      let m = @moonfuzzy.system(
        [x],
        [y],
        rules,
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      let mom = m
        .infer_mamdani_with(
          [0],
          11,
          @moonfuzzy.product_implication(),
          @moonfuzzy.probabilistic_aggregation(),
          @moonfuzzy.MeanOfMaximum,
        )
        .unwrap()[0]
      assert_eq(mom, 8.0)
    }
  }
}

///|
test "sigmoid odds and Gaussian attenuation preserve ties and strict weights" {
  let x = @moonfuzzy.variable("v", -10, 10, [
    @moonfuzzy.sigmoid("rise", 1, 0).unwrap(),
    @moonfuzzy.sigmoid("fall", -1, 0).unwrap(),
    @moonfuzzy.sigmoid("steep", 2, 0).unwrap(),
    @moonfuzzy.gaussian("bell", 0, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("drive", 0, 100, [
    @moonfuzzy.trapezoid("low", 10, 10, 20, 20).unwrap(),
    @moonfuzzy.trapezoid("high", 80, 80, 90, 90).unwrap(),
  ]).unwrap()
  let p = @moonfuzzy.is_set("v", "rise")
  let q = @moonfuzzy.is_set("v", "fall")
  let r = @moonfuzzy.is_set("v", "steep")
  // p/q = exp(v); hence p^2*(1-r) = q^2*r. At v=2, G*p=q too.
  let a = @moonfuzzy.both(@moonfuzzy.both(p, p), @moonfuzzy.negate(r))
  let b = @moonfuzzy.both(@moonfuzzy.both(q, q), r)
  let h = @moonfuzzy.both(p, @moonfuzzy.is_set("v", "bell"))
  for
    (u, v, z) in [
      (a, b, 0.7),
      (a, b, 1.0),
      (b, a, -1.5),
      (h, q, 2.0),
      (q, h, 2.0),
    ] {
    for
      (l, w, mom, bis) in [
        (1.0, 1.0, 50.0, 20.0),
        (1.0, 0.9999999999999999, 15.0, 20.0),
        (0.9999999999999999, 1.0, 85.0, 80.0),
      ] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(u, @moonfuzzy.mamdani("drive", "low"), l).unwrap(),
          @moonfuzzy.rule(v, @moonfuzzy.mamdani("drive", "high"), w).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for
        imp in [
          @moonfuzzy.product_implication(),
          @moonfuzzy.minimum_implication(),
        ] {
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let result = m
            .infer_mamdani_with([z], 11, imp, agg, @moonfuzzy.MeanOfMaximum)
            .unwrap()[0]
          assert_eq(result, mom)
          let d = m
            .infer_mamdani_with([z], 11, imp, agg, @moonfuzzy.Bisector)
            .unwrap()[0]
          assert_true((d - bis).abs() < 1.0e-9)
        }
      }
    }
  }
}

///|
test "Gaussian premise times a sigmoid endpoint has the opposite sigmoid height" {
  let x = @moonfuzzy.variable("x", 0, 10, [
    @moonfuzzy.gaussian("g", 0, 1).unwrap(),
    @moonfuzzy.right_shoulder("on", 0, 1).unwrap(),
  ]).unwrap()
  for z in [1.0, 2.0, 3.0, 4.0] {
    let h = z * z / 2.0
    let y = @moonfuzzy.variable("speed", 0, 100, [
      @moonfuzzy.sigmoid("a", -1, h).unwrap(),
      @moonfuzzy.sigmoid("b", 1, 100 + h).unwrap(),
    ]).unwrap()
    for
      (l, r, expect) in [
        (1.0, 1.0, 50.0),
        (1.0, 0.9999999999999999, 0.0),
        (0.9999999999999999, 1.0, 100.0),
      ] {
      let sys = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "g"),
            @moonfuzzy.mamdani("speed", "a"),
            l,
          ).unwrap(),
          @moonfuzzy.rule(
            @moonfuzzy.is_set("x", "on"),
            @moonfuzzy.mamdani("speed", "b"),
            r,
          ).unwrap(),
        ],
        @moonfuzzy.min_max_connective(),
      ).unwrap()
      for n in [2, 101] {
        let m = sys
          .infer_mamdani_trace(
            [z],
            n,
            @moonfuzzy.product_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap().outputs[0].crisp_value
        assert_eq(m, expect)
      }
    }
  }
}

///|
test "mass balance after routing one sensor between two disjoint rectangular outputs" {
  let x = @moonfuzzy.variable("x", -10, 10, [
    @moonfuzzy.sigmoid("s", 1, 0).unwrap(),
    @moonfuzzy.gaussian("g", 0, 1).unwrap(),
    @moonfuzzy.sigmoid("t", 1.3, 0.2).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.trapezoid("a", 10, 10, 20, 20).unwrap(),
    @moonfuzzy.trapezoid("b", 20, 20, 30, 30).unwrap(),
    @moonfuzzy.trapezoid("c", 70, 70, 80, 80).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  let p = @moonfuzzy.is_set("x", "s")
  let t = @moonfuzzy.is_set("x", "t")
  // a*b + a*(1-b) has the same area as a on the third interval.
  // Weakening just the split pair must move the cut across the gap.
  for (a, b) in [(g, p), (p, g), (t, p), (p, t), (@moonfuzzy.both(g, t), p)] {
    for (weight, expected) in [(1.0, 30.0), (0.9999999999999999, 70.0)] {
      for z in [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          [
            @moonfuzzy.rule(
              @moonfuzzy.both(a, b),
              @moonfuzzy.mamdani("y", "a"),
              weight,
            ).unwrap(),
            @moonfuzzy.rule(
              @moonfuzzy.both(a, @moonfuzzy.negate(b)),
              @moonfuzzy.mamdani("y", "b"),
              weight,
            ).unwrap(),
            @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "c"), 1).unwrap(),
          ],
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        let d = m
          .infer_mamdani_with(
            [z],
            11,
            @moonfuzzy.product_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.Bisector,
          )
          .unwrap()[0]
        assert_true((d - expected).abs() < 1.0e-9)
      }
    }
  }
}

///|
test "cancel a sigmoid denominator using the complement of two Gaussian factors" {
  // At each z, p=1/(1+g). Then p*(1-g*g)=1-g, with different denominators.
  for z in [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0] {
    let x = @moonfuzzy.variable("x", -10, 10, [
      @moonfuzzy.sigmoid("s", z / 2, 0).unwrap(),
      @moonfuzzy.gaussian("g", 0, 1).unwrap(),
    ]).unwrap()
    let y = @moonfuzzy.variable("y", 0, 100, [
      @moonfuzzy.trapezoid("a", 10, 10, 20, 20).unwrap(),
      @moonfuzzy.trapezoid("b", 80, 80, 90, 90).unwrap(),
    ]).unwrap()
    let g = @moonfuzzy.is_set("x", "g")
    let p = @moonfuzzy.is_set("x", "s")
    let a = @moonfuzzy.both(p, @moonfuzzy.negate(@moonfuzzy.both(g, g)))
    let b = @moonfuzzy.negate(g)
    for
      (l, r, exp, bis) in [
        (1.0, 1.0, 50.0, 20.0),
        (1.0, 0.9999999999999999, 15.0, 20.0),
        (0.9999999999999999, 1.0, 85.0, 80.0),
      ] {
      for common in [false, true] {
        let rules = [
          @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "a"), l).unwrap(),
          @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "b"), r).unwrap(),
        ]
        if common {
          for side in ["a", "b"] {
            rules.push(
              @moonfuzzy.rule(p, @moonfuzzy.mamdani("y", side), 0.25).unwrap(),
            )
          }
        }
        let m = @moonfuzzy.system(
          [x],
          [y],
          rules,
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for
          (choice, e) in [
            (@moonfuzzy.MeanOfMaximum, exp),
            (@moonfuzzy.Bisector, bis),
          ] {
          let d = m
            .infer_mamdani_with(
              [z],
              11,
              @moonfuzzy.product_implication(),
              @moonfuzzy.probabilistic_aggregation(),
              choice,
            )
            .unwrap()[0]
          assert_true((d - e).abs() < 1.0e-9)
        }
      }
    }
  }
}

///|
test "equivalent clipped caps determine both coordinates and heights of the cuts" {
  let x = @moonfuzzy.variable("x", -5, 5, [
    @moonfuzzy.gaussian("g", 1, 1).unwrap(),
    @moonfuzzy.sigmoid("s", 0.5, 1).unwrap(),
  ]).unwrap()
  let y = @moonfuzzy.variable("y", 0, 100, [
    @moonfuzzy.triangle("l", 5, 15, 25).unwrap(),
    @moonfuzzy.triangle("r", 75, 85, 95).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  let s = @moonfuzzy.is_set("x", "s")
  // At x=0, s=g/(1+g), so s*(1-g^2)=g*(1-g).
  let a = @moonfuzzy.both(s, @moonfuzzy.negate(@moonfuzzy.both(g, g)))
  let b = @moonfuzzy.both(g, @moonfuzzy.negate(g))
  for (left, right) in [(a, b), (b, a)] {
    for
      (u, v, expected) in [
        (1.0, 1.0, 25.0),
        (1.0, 0.9999999999999999, 25.0),
        (0.9999999999999999, 1.0, 75.0),
      ] {
      let m = @moonfuzzy.system(
        [x],
        [y],
        [
          @moonfuzzy.rule(left, @moonfuzzy.mamdani("y", "l"), u).unwrap(),
          @moonfuzzy.rule(right, @moonfuzzy.mamdani("y", "r"), v).unwrap(),
        ],
        @moonfuzzy.product_probabilistic_connective(),
      ).unwrap()
      for n in [2, 21, 101] {
        let d = m
          .infer_mamdani_with(
            [0],
            n,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.Bisector,
          )
          .unwrap()[0]
        assert_true((d - expected).abs() < 1.0e-8)
      }
    }
  }
}

///|
test "gate a signal using two independent routing criteria; disjoint duties must sum to the original" {
  let x = @moonfuzzy.variable("x", -5, 5, [
    @moonfuzzy.sigmoid("f", 1.1, 0.2).unwrap(),
    @moonfuzzy.sigmoid("a", 0.8, 1.2).unwrap(),
    @moonfuzzy.sigmoid("b", 2.7, 0.5).unwrap(),
  ]).unwrap()
  let f = @moonfuzzy.is_set("x", "f")
  let a = @moonfuzzy.is_set("x", "a")
  let b = @moonfuzzy.is_set("x", "b")
  let mul = @moonfuzzy.both
  let neg = @moonfuzzy.negate
  let ll = mul(mul(f, a), b)
  let lm = mul(mul(f, a), neg(b))
  let lr = mul(f, neg(a))
  let hl = mul(lr, b)
  let hr = mul(lr, neg(b))
  // The three- and four-way partitions both have total grade f.
  for
    branches in [
      [ll, lm, lr],
      [lr, ll, lm],
      [ll, lr, lm],
      [ll, lm, hl, hr],
      [hl, lm, hr, ll],
    ] {
    let outputs = [@moonfuzzy.trapezoid("total", 80, 80, 90, 90).unwrap()]
    let rules = [
      @moonfuzzy.rule(f, @moonfuzzy.mamdani("y", "total"), 1).unwrap(),
    ]
    for i, branch in branches {
      let left = 10.0 + i.to_double() * 15.0
      outputs.push(
        @moonfuzzy.trapezoid(i.to_string(), left, left, left + 10, left + 10).unwrap(),
      )
      rules.push(
        @moonfuzzy.rule(branch, @moonfuzzy.mamdani("y", i.to_string()), 1).unwrap(),
      )
    }
    let m = @moonfuzzy.system(
      [x],
      [@moonfuzzy.variable("y", 0, 100, outputs).unwrap()],
      rules,
      @moonfuzzy.product_probabilistic_connective(),
    ).unwrap()
    for z in [-2.0, -1.5, -1.0, -0.5, 0.0, 0.25, 0.7, 1.0, 1.5, 2.5, 3.0] {
      let d = m
        .infer_mamdani_with(
          [z],
          21,
          @moonfuzzy.product_implication(),
          @moonfuzzy.maximum_aggregation(),
          @moonfuzzy.Bisector,
        )
        .unwrap()[0]
      let expected = if branches.length() == 3 { 50.0 } else { 65.0 }
      assert_true((d - expected).abs() < 1.0e-9)
    }
  }
}

///|
test "clipped ramp and probability union have equal areas, not equal peaks" {
  let x = @moonfuzzy.variable("x", 0, 50, [
    @moonfuzzy.gaussian("g", 20, 1).unwrap(),
    @moonfuzzy.sigmoid("s", 0.5, 20).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  for h in [g, @moonfuzzy.negate(g), @moonfuzzy.is_set("x", "s")] {
    // The two ramps together contribute 10*(2h-h²), independently
    // of the apex. Compare with a box of width 10 at height OR(h,h).
    for apex in [15.0, 20.0] {
      let fan = @moonfuzzy.variable("fan", 0, 100, [
        @moonfuzzy.triangle("slow", 10, apex, 30).unwrap(),
        @moonfuzzy.trapezoid("fast", 70, 70, 80, 80).unwrap(),
      ]).unwrap()
      for
        (l, r, want) in [
          (1.0, 1.0, 30.0),
          (0.9999999999999999, 1.0, 70.0),
          (1.0, 0.9999999999999999, 30.0),
        ] {
        let model = @moonfuzzy.system(
          [x],
          [fan],
          [
            @moonfuzzy.rule(h, @moonfuzzy.mamdani("fan", "slow"), l).unwrap(),
            @moonfuzzy.rule(
              @moonfuzzy.either(h, h),
              @moonfuzzy.mamdani("fan", "fast"),
              r,
            ).unwrap(),
          ],
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        for
          agg in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          let v = model
            .infer_mamdani_with(
              [21],
              11,
              @moonfuzzy.minimum_implication(),
              agg,
              @moonfuzzy.Bisector,
            )
            .unwrap()[0]
          assert_true((v - want).abs() < 1.0e-8)
        }
      }
    }
  }
}

///|
test "a positive valley keeps the original grid fractions under translation" {
  let input = @moonfuzzy.variable("x", -1, 1, [
    @moonfuzzy.right_shoulder("on", -1, 0).unwrap(),
  ]).unwrap()
  let on = @moonfuzzy.is_set("x", "on")
  for offset in [-50.0, 0.0] {
    for smooth in [true, false] {
      let sets = if smooth {
        [
          @moonfuzzy.gaussian("left", offset + 20, 2).unwrap(),
          @moonfuzzy.gaussian("right", offset + 80, 2).unwrap(),
        ]
      } else {
        [
          @moonfuzzy.sigmoid("left", -2.6, offset + 20).unwrap(),
          @moonfuzzy.sigmoid("right", 2.6, offset + 80).unwrap(),
        ]
      }
      let output = @moonfuzzy.variable("command", offset, offset + 100, sets).unwrap()
      for
        (l, r) in [
          (1.0, 1.0),
          (1.0, 0.9999999999999999),
          (0.9999999999999999, 1.0),
        ] {
        let m = @moonfuzzy.system(
          [input],
          [output],
          [
            @moonfuzzy.rule(on, @moonfuzzy.mamdani("command", "left"), l).unwrap(),
            @moonfuzzy.rule(on, @moonfuzzy.mamdani("command", "right"), r).unwrap(),
          ],
          @moonfuzzy.min_max_connective(),
        ).unwrap()
        // The valley is positive, not an empty interval. Reflection fixes
        // the median only at equal weights; a strict difference must move it.
        for n in [7, 74, 501] {
          let d = m
            .infer_mamdani_with(
              [1],
              n,
              @moonfuzzy.product_implication(),
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.Bisector,
            )
            .unwrap()[0] -
            offset
          if l == r {
            assert_true((d - 50).abs() < 1.0e-9)
          } else if l > r {
            assert_true(d < 50)
          } else {
            assert_true(d > 50)
          }
        }
      }
    }
  }
}

///|
test "nonlinear clip positions use the same caps as the peak comparison" {
  let x = @moonfuzzy.variable("x", 0, 3, [
    @moonfuzzy.gaussian("g", 1, 1).unwrap(),
    @moonfuzzy.sigmoid("s", -0.5, 0).unwrap(),
  ]).unwrap()
  let g = @moonfuzzy.is_set("x", "g")
  let s = @moonfuzzy.is_set("x", "s")
  // At 2, g^2 = exp(-1) and g^2 * (1-s) = s. The second Gaussian
  // contributes its tail at the inner end of the first plateau.
  let alt = @moonfuzzy.both(@moonfuzzy.both(g, g), @moonfuzzy.negate(s))
  for w in [0.3, 1.0] {
    let y = @moonfuzzy.variable("y", 0, 10, [
      @moonfuzzy.gaussian("l", 2, w).unwrap(),
      @moonfuzzy.gaussian("r", 8, w).unwrap(),
    ]).unwrap()
    for (a, b) in [(s, alt), (alt, s)] {
      for
        (l, r) in [
          (1.0, 1.0),
          (0.9999999999999999, 1.0),
          (1.0, 0.9999999999999999),
        ] {
        let m = @moonfuzzy.system(
          [x],
          [y],
          [
            @moonfuzzy.rule(a, @moonfuzzy.mamdani("y", "l"), l).unwrap(),
            @moonfuzzy.rule(b, @moonfuzzy.mamdani("y", "r"), r).unwrap(),
          ],
          @moonfuzzy.product_probabilistic_connective(),
        ).unwrap()
        let out = m
          .infer_mamdani_trace(
            [2],
            41,
            @moonfuzzy.minimum_implication(),
            @moonfuzzy.probabilistic_aggregation(),
            @moonfuzzy.MeanOfMaximum,
          )
          .unwrap().outputs[0].crisp_value
        if l == r {
          assert_true((out - 5).abs() < 1.0e-10)
        } else if l > r {
          assert_true(out < 5)
        } else {
          assert_true(out > 5)
        }
      }
    }
  }
}

///|
test "nonlinear closed cuts include the attainable translated grid contact" {
  for sign in [1.0, -1.0] {
    let g = @moonfuzzy.gaussian("g", sign * 2, 1.75).unwrap()
    let s = @moonfuzzy.sigmoid("s", sign * 1.1, sign * 2).unwrap()
    for (curve, x) in [(g, -0.25), (g, -1.375), (s, -1.125), (s, -0.375)] {
      let h = curve.membership(x * sign)
      let above = (h.reinterpret_as_int64() + 1L).reinterpret_as_double()
      let (a, b) = if sign > 0 { (-10.0, x) } else { (-x, 10.0) }
      let (lo, hi) = curve.alpha_cut(h, -10, 10).unwrap().unwrap()
      assert_true(lo <= x * sign && hi >= x * sign)
      let part = if sign > 0 { (lo, x) } else { (-x, hi) }
      assert_eq(curve.alpha_cut(h, a, b).unwrap(), Some(part))
      assert_eq(curve.alpha_cut(above, a, b).unwrap(), None)
    }
  }
}
