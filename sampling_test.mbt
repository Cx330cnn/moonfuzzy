// Independent public-entry regressions for the sampling failure reported by email.

///|
fn sampling_model(
  set : @moonfuzzy.FuzzySet,
  minimum : Double,
  maximum : Double,
) -> @moonfuzzy.System {
  let on = @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap()
  @moonfuzzy.system(
    [@moonfuzzy.variable("x", 0.0, 2.0, [on]).unwrap()],
    [@moonfuzzy.variable("y", minimum, maximum, [set]).unwrap()],
    [
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("y", set.name),
        1.0,
      ).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
}

///|
test "mail: two legal samples retain the triangular consequent" {
  let m = sampling_model(
    @moonfuzzy.triangle("t", 0.0, 5.0, 10.0).unwrap(),
    0.0,
    10.0,
  )
  near(m.infer_mamdani([1.0], 2).unwrap()[0], 5.0)
}

///|
test "mail: narrow off-grid triangle has its analytic centroid at every resolution" {
  let m = sampling_model(
    @moonfuzzy.triangle("t", 4.1, 4.2, 4.3).unwrap(),
    0.0,
    10.0,
  )
  for n in [2, 3, 4, 7, 10, 11, 32, 101] {
    near(m.infer_mamdani([1.0], n).unwrap()[0], 4.2)
  }
}

///|
test "mail: trace and all defuzzifiers retain positive rule activation" {
  let m = sampling_model(
    @moonfuzzy.triangle("t", 0.0, 5.0, 10.0).unwrap(),
    0.0,
    10.0,
  )
  for
    strategy in [
      @moonfuzzy.SampledCentroid,
      @moonfuzzy.Bisector,
      @moonfuzzy.MeanOfMaximum,
    ] {
    let t = m
      .infer_mamdani_trace(
        [1.0],
        2,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.maximum_aggregation(),
        strategy,
      )
      .unwrap()
    near(t.outputs[0].crisp_value, 5.0)
    near(t.contributions[0].firing_strength, 1.0)
    assert_eq(
      t.outputs[0].axis.length(),
      t.contributions[0].implied_grades.length(),
    )
    near(
      m
      .infer_mamdani_with(
        [1.0],
        2,
        @moonfuzzy.minimum_implication(),
        @moonfuzzy.maximum_aggregation(),
        strategy,
      )
      .unwrap()[0],
      5.0,
    )
  }
}

///|
test "mail: positive activation outside output domain is not NoFiredRule" {
  let m = sampling_model(
    @moonfuzzy.triangle("t", 20.0, 25.0, 30.0).unwrap(),
    0.0,
    10.0,
  )
  assert_true(m.infer_mamdani([1.0], 2) is Err(@moonfuzzy.NoMembershipArea))
  assert_true(
    m.infer_mamdani_trace(
      [1.0],
      2,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.SampledCentroid,
    )
    is Err(@moonfuzzy.NoMembershipArea),
  )
  assert_true(m.infer_mamdani([0.0], 2) is Err(@moonfuzzy.NoFiredRule("y")))
}

///|
test "sampling: uniform endpoints are exact even when step arithmetic rounds" {
  let s = @moonfuzzy.singleton("endpoint", 0.1).unwrap()
  let curve = @moonfuzzy.sample_set(s, -1.0, 0.1, 4).unwrap()
  assert_eq(curve.axis[3], 0.1)
  near(curve.grades[3], 1.0)
}

///|
test "sampling: an unrepresentable uniform grid is rejected instead of masquerading as no rule" {
  let s = @moonfuzzy.right_shoulder("on", 0.0, 0.5).unwrap()
  assert_true(
    @moonfuzzy.sample_set(s, 1.0, 1.0000000000000002, 3)
    is Err(@moonfuzzy.InvalidResolution),
  )
  let m = sampling_model(s, 1.0, 1.0000000000000002)
  assert_true(m.infer_mamdani([1.0], 3) is Err(@moonfuzzy.InvalidResolution))
}

///|
test "sampling: all seven consequent shapes survive a coarse base grid" {
  let sets = [
    @moonfuzzy.triangle("s", 4.1, 4.2, 4.3).unwrap(),
    @moonfuzzy.trapezoid("s", 4.1, 4.15, 4.25, 4.3).unwrap(),
    @moonfuzzy.singleton("s", 4.2).unwrap(),
    @moonfuzzy.gaussian("s", 4.2, 0.01).unwrap(),
    @moonfuzzy.sigmoid("s", 100.0, 4.2).unwrap(),
    @moonfuzzy.left_shoulder("s", 4.1, 4.3).unwrap(),
    @moonfuzzy.right_shoulder("s", 4.1, 4.3).unwrap(),
  ]
  for set in sets {
    let m = sampling_model(set, 0.0, 10.0)
    for n in [2, 3, 7] {
      for
        implication in [
          @moonfuzzy.minimum_implication(),
          @moonfuzzy.product_implication(),
        ] {
        for
          aggregation in [
            @moonfuzzy.maximum_aggregation(),
            @moonfuzzy.probabilistic_aggregation(),
          ] {
          for
            strategy in [
              @moonfuzzy.SampledCentroid,
              @moonfuzzy.Bisector,
              @moonfuzzy.MeanOfMaximum,
            ] {
            let t = m
              .infer_mamdani_trace([0.5], n, implication, aggregation, strategy)
              .unwrap()
            let actual = m
              .infer_mamdani_with([0.5], n, implication, aggregation, strategy)
              .unwrap()[0]
            assert_true(actual >= 0.0 && actual <= 10.0)
            near(actual, t.outputs[0].crisp_value)
            let axis = t.outputs[0].axis
            assert_true(axis.length() >= n)
            assert_eq(axis[0], 0.0)
            assert_eq(axis[axis.length() - 1], 10.0)
            let mut i = 1
            while i < axis.length() {
              assert_true(axis[i] > axis[i - 1])
              i = i + 1
            }
          }
        }
      }
    }
  }
}

///|
test "sampling: triangle centroid family matches analytic moments under coarse product implication" {
  for left in [-7.0, -0.2, 4.1] {
    for width in [0.001, 0.2, 3.0] {
      for ratio in [0.1, 0.5, 0.9] {
        let peak = left + width * ratio
        let right = left + width
        let expected = (left + peak + right) / 3.0
        let m = sampling_model(
          @moonfuzzy.triangle("t", left, peak, right).unwrap(),
          -10.0,
          10.0,
        )
        for n in [2, 3, 8, 21] {
          let out = m
            .infer_mamdani_with(
              [0.25],
              n,
              @moonfuzzy.product_implication(),
              @moonfuzzy.maximum_aggregation(),
              @moonfuzzy.SampledCentroid,
            )
            .unwrap()[0]
          near(out, expected)
        }
      }
    }
  }
  // Half a triangle clipped by the output domain: integral(x*(1-x/2))/area = 2/3.
  let clipped = sampling_model(
    @moonfuzzy.triangle("t", -2.0, 0.0, 2.0).unwrap(),
    0.0,
    2.0,
  )
  near(clipped.infer_mamdani([1.0], 2).unwrap()[0], 2.0 / 3.0)
}

///|
test "sampling: inactive consequents neither refine nor contaminate a multi-output trace" {
  let on = @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap()
  let yset = @moonfuzzy.triangle("yset", 1.0, 2.0, 3.0).unwrap()
  let dead = @moonfuzzy.triangle("dead", 4.1, 4.2, 4.3).unwrap()
  let zset = @moonfuzzy.triangle("zset", -3.0, -2.0, -1.0).unwrap()
  let m = @moonfuzzy.system(
    [@moonfuzzy.variable("x", 0.0, 2.0, [on]).unwrap()],
    [
      @moonfuzzy.variable("y", 0.0, 10.0, [yset, dead]).unwrap(),
      @moonfuzzy.variable("z", -10.0, 0.0, [zset]).unwrap(),
    ],
    [
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("z", "zset"),
        1.0,
      ).unwrap(),
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("y", "dead"),
        0.0,
      ).unwrap(),
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("y", "yset"),
        1.0,
      ).unwrap(),
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.sugeno_constant("y", 100.0),
        1.0,
      ).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  let t = m
    .infer_mamdani_trace(
      [1.0],
      2,
      @moonfuzzy.minimum_implication(),
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.SampledCentroid,
    )
    .unwrap()
  near(t.outputs[0].crisp_value, 2.0)
  near(t.outputs[1].crisp_value, -2.0)
  assert_eq(t.outputs[0].axis, [0.0, 1.0, 2.0, 3.0, 10.0])
  assert_eq(t.contributions.length(), 3)
  assert_eq(t.contributions[0].rule_index, 1)
  assert_eq(t.contributions[1].rule_index, 2)
  assert_eq(t.contributions[2].rule_index, 0)
  assert_eq(t.contributions[0].implied_grades, [0.0, 0.0, 0.0, 0.0, 0.0])
  let batch = m.infer_mamdani_batch([[1.0], [0.5], [1.0]], 2).unwrap()
  for sample in batch {
    near(sample[0], 2.0)
    near(sample[1], -2.0)
  }
  assert_true(
    m.infer_mamdani_batch([[1.0], [0.0], [1.0]], 2)
    is Err(@moonfuzzy.NoFiredRule("y")),
  )
  near(m.infer_mamdani([1.0], 2).unwrap()[0], 2.0)
}

///|
test "sampling: shared uniform diagnostics reject precision collapse and preserve exact gaps" {
  let set = @moonfuzzy.singleton("end", 0.1).unwrap()
  let v = @moonfuzzy.variable("v", -1.0, 0.1, [set]).unwrap()
  let gaps = v.partition_gaps(4, 0.5).unwrap()
  assert_eq(gaps.length(), 1)
  assert_eq(gaps[0].sample_count, 3)
  assert_eq(
    gaps[0].end,
    @moonfuzzy.sample_set(set, -1.0, 0.1, 4).unwrap().axis[2],
  )
  let narrow = @moonfuzzy.variable("n", 1.0, 1.0000000000000002, [set]).unwrap()
  assert_true(
    narrow.partition_gaps(3, 0.5) is Err(@moonfuzzy.InvalidResolution),
  )
  assert_true(
    @moonfuzzy.fuzzy_jaccard(set, set, 1.0, 1.0000000000000002, 3)
    is Err(@moonfuzzy.InvalidResolution),
  )
}

///|
test "sampling: a narrow Gaussian is resolved locally without artificial broad tails" {
  // At 0 and 10 the Gaussian centered 4.2, sigma .01 has negligible tails;
  // its continuous centroid is 4.2 to far beyond the tolerance used here.
  let m = sampling_model(
    @moonfuzzy.gaussian("g", 4.2, 0.01).unwrap(),
    0.0,
    10.0,
  )
  for n in [2, 3, 7] {
    let value = m.infer_mamdani([1.0], n).unwrap()[0]
    assert_true((value - 4.2).abs() < 0.000000001)
  }
  let asymmetric = m.infer_mamdani([1.0], 32).unwrap()[0]
  assert_true((asymmetric - 4.2).abs() < 0.0001)
  near(asymmetric, 4.199928781249987)
}

///|
test "sampling: zero weights and non-Mamdani rules do not count as fired output rules" {
  let on = @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap()
  let m = @moonfuzzy.system(
    [@moonfuzzy.variable("x", 0.0, 2.0, [on]).unwrap()],
    [@moonfuzzy.variable("y", 0.0, 2.0, [on]).unwrap()],
    [
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.mamdani("y", "on"),
        0.0,
      ).unwrap(),
      @moonfuzzy.rule(
        @moonfuzzy.is_set("x", "on"),
        @moonfuzzy.sugeno_constant("y", 1.0),
        1.0,
      ).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  for
    strategy in [
      @moonfuzzy.SampledCentroid,
      @moonfuzzy.Bisector,
      @moonfuzzy.MeanOfMaximum,
    ] {
    assert_true(
      m.infer_mamdani_with(
        [1.0],
        2,
        @moonfuzzy.product_implication(),
        @moonfuzzy.maximum_aggregation(),
        strategy,
      )
      is Err(@moonfuzzy.NoFiredRule("y")),
    )
  }
  near(m.infer_sugeno([1.0]).unwrap()[0], 1.0)
  assert_true(m.infer_mamdani([1.0], 1) is Err(@moonfuzzy.InvalidResolution))
  assert_true(m.infer_mamdani([], 2) is Err(@moonfuzzy.InputCount(1, 0)))
}

///|
test "sampling: a vertical triangle side must not interpolate through empty support" {
  // The triangle centroid is the mean of its three vertex abscissas.
  for
    side in [
      (@moonfuzzy.triangle("a", 4.0, 4.0, 5.0).unwrap(), 13.0 / 3.0),
      (@moonfuzzy.triangle("b", -5.0, -4.0, -4.0).unwrap(), -13.0 / 3.0),
      (@moonfuzzy.triangle("c", 0.0, 0.0, 3.0).unwrap(), 1.0),
      (@moonfuzzy.triangle("d", -3.0, 0.0, 0.0).unwrap(), -1.0),
    ] {
    let m = sampling_model(side.0, -10.0, 10.0)
    for n in [2, 3, 8, 25] {
      near(m.infer_mamdani([1.0], n).unwrap()[0], side.1)
    }
  }
}

///|
test "sampling: rectangular plateaus are not widened by distant uniform points" {
  for start in [-4.0, 0.0, 4.0] {
    let end = start + 2.0
    let s = @moonfuzzy.trapezoid("t", start, start, end, end).unwrap()
    let m = sampling_model(s, -10.0, 10.0)
    for n in [2, 7, 21] {
      near(m.infer_mamdani([1.0], n).unwrap()[0], start + 1.0)
    }
  }
}

///|
test "normalization: round-tripping unit endpoints preserves the declared domain" {
  let v = @moonfuzzy.variable("v", -1.0, 0.1, []).unwrap()
  assert_eq(v.denormalize(0.0).unwrap(), v.minimum)
  assert_eq(v.denormalize(1.0).unwrap(), v.maximum)
  assert_eq(v.normalize(v.denormalize(1.0).unwrap()).unwrap(), 1.0)
}

///|
test "alpha-cut: full height keeps an exact decimal peak or plateau, including clipped domains" {
  let tri = @moonfuzzy.triangle("t", -1.0, 0.1, 1.0).unwrap()
  assert_eq(tri.membership(0.1), 1.0)
  assert_eq(tri.alpha_cut(1.0, -1.0, 1.0).unwrap(), Some((0.1, 0.1)))
  assert_eq(tri.alpha_cut(1.0, 0.1, 0.5).unwrap(), Some((0.1, 0.1)))
  assert_true(tri.alpha_cut(1.0, 0.2, 1.0) is Ok(None))
  let trap = @moonfuzzy.trapezoid("p", -1.0, 0.1, 0.3, 1.0).unwrap()
  assert_eq(trap.alpha_cut(1.0, -1.0, 1.0).unwrap(), Some((0.1, 0.3)))
  assert_eq(trap.alpha_cut(1.0, -1.0, 0.1).unwrap(), Some((0.1, 0.1)))
  let (a, b) = tri.alpha_cut(0.9999999999999999, -1.0, 1.0).unwrap().unwrap()
  assert_true(a <= 0.1 && b >= 0.1)
}

///|
test "alpha-cut: shoulders include their declared plateau endpoints exactly" {
  let left = @moonfuzzy.left_shoulder("l", 0.1, 1.0).unwrap()
  let right = @moonfuzzy.right_shoulder("r", -1.0, 0.1).unwrap()
  assert_eq(left.alpha_cut(1.0, 0.1, 1.0).unwrap(), Some((0.1, 0.1)))
  assert_eq(right.alpha_cut(1.0, -1.0, 0.1).unwrap(), Some((0.1, 0.1)))
  assert_eq(left.alpha_cut(1.0, -1.0, 1.0).unwrap(), Some((-1.0, 0.1)))
  assert_eq(right.alpha_cut(1.0, -1.0, 1.0).unwrap(), Some((0.1, 1.0)))
}

///|
test "a single isolated peak cannot acquire the support of its entire domain" {
  for q in [0.0, 2.0, 4.2, 10.0] {
    for
      s in [
        @moonfuzzy.singleton("pt", q).unwrap(),
        @moonfuzzy.gaussian("g", q, 1.0e-30).unwrap(),
      ] {
      let m = sampling_model(s, 0.0, 10.0)
      for n in [2, 3, 17, 100] {
        near(m.infer_mamdani([1.0], n).unwrap()[0], q)
        near(
          m
          .infer_mamdani_with(
            [1.0],
            n,
            @moonfuzzy.product_implication(),
            @moonfuzzy.probabilistic_aggregation(),
            @moonfuzzy.Bisector,
          )
          .unwrap()[0],
          q,
        )
      }
    }
  }
}

///|
test "remote zero tails do not lever a Gaussian centroid away from its center" {
  for sign in [-1.0, 1.0] {
    let center = 10.0 * sign
    let s = @moonfuzzy.gaussian("g", center, 0.01).unwrap()
    let m = sampling_model(
      s,
      if sign > 0.0 {
        0.0
      } else {
        -1.0e9
      },
      if sign > 0.0 {
        1.0e9
      } else {
        0.0
      },
    )
    for n in [2, 3, 17, 100] {
      near(m.infer_mamdani([1.0], n).unwrap()[0], center)
    }
  }
}

///|
test "steep logistic transitions do not become ramps across the domain" {
  // At this slope the difference from a width-one rectangle is O(1/slope^2)
  // in first moment; both transition directions must have the expected center.
  for slope in [1.0e6, 1.0e40] {
    for (s, c, expected) in [(slope, 9.0, 9.5), (-slope, 1.0, 0.5)] {
      let m = sampling_model(@moonfuzzy.sigmoid("s", s, c).unwrap(), 0.0, 10.0)
      for n in [2, 3, 17, 100] {
        assert_true(
          (m.infer_mamdani([1.0], n).unwrap()[0] - expected).abs() < 1.0e-9,
        )
      }
    }
  }
}
