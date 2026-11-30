// Public-entry tests use analytic oracles, not the implementation helpers.

///|
fn near(actual : Double, expected : Double) -> Unit raise {
  assert_true((actual - expected).abs() < 0.000000000001)
}

///|
test "public membership formulas match independent golden values" {
  let tri = @moonfuzzy.triangle("t", 0.0, 2.0, 6.0).unwrap()
  near(tri.membership(1.0), 0.5)
  near(tri.membership(3.0), 0.75)
  let trap = @moonfuzzy.trapezoid("p", 0.0, 1.0, 3.0, 5.0).unwrap()
  near(trap.membership(0.5), 0.5)
  near(trap.membership(2.0), 1.0)
  near(trap.membership(4.5), 0.25)
  near(
    @moonfuzzy.gaussian("g", 1.0, 2.0).unwrap().membership(3.0),
    0.6065306597126334,
  )
  near(
    @moonfuzzy.sigmoid("s", 2.0, 1.0).unwrap().membership(2.0),
    0.8807970779778823,
  )
  near(@moonfuzzy.left_shoulder("l", 0.0, 4.0).unwrap().membership(1.0), 0.75)
  near(@moonfuzzy.right_shoulder("r", 0.0, 4.0).unwrap().membership(1.0), 0.25)
  near(@moonfuzzy.singleton("one", 3.0).unwrap().membership(3.0), 1.0)
  near(@moonfuzzy.singleton("one", 3.0).unwrap().membership(3.01), 0.0)
  near(@moonfuzzy.and_min(0.2, 0.8), 0.2)
  near(@moonfuzzy.and_product(0.2, 0.8), 0.16)
  near(@moonfuzzy.or_max(0.2, 0.8), 0.8)
  near(@moonfuzzy.or_probabilistic(0.2, 0.8), 0.84)
}

///|
test "public centroid integrates unequal linear segments exactly" {
  // Integral y dx = 2; integral x*y dx = 19/6, so centroid = 19/12.
  near(
    @moonfuzzy.defuzzify_centroid([0.0, 1.0, 3.0], [0.0, 1.0, 0.5]).unwrap(),
    19.0 / 12.0,
  )
  near(
    @moonfuzzy.defuzzify_centroid([10.0, 11.0, 13.0], [0.0, 1.0, 0.5]).unwrap(),
    10.0 + 19.0 / 12.0,
  )
  near(
    @moonfuzzy.defuzzify_mean_of_maximum([0.0, 1.0, 3.0], [0.0, 1.0, 0.5]).unwrap(),
    1.0,
  )
}

///|
test "public asymmetric Mamdani applies both operators and every defuzzifier" {
  let on = @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap()
  let ramp = @moonfuzzy.right_shoulder("ramp", 0.0, 2.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [on]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 2.0, [ramp]).unwrap()
  let a = @moonfuzzy.is_set("x", "on")
  let c = @moonfuzzy.mamdani("y", "ramp")
  let m = @moonfuzzy.system(
    [x],
    [y],
    [@moonfuzzy.rule(a, c, 1.0).unwrap(), @moonfuzzy.rule(a, c, 0.5).unwrap()],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  near(m.infer_mamdani([0.5], 3).unwrap()[0], 11.0 / 9.0)
  let trace = m
    .infer_mamdani_trace(
      [0.5],
      3,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.SampledCentroid,
    )
    .unwrap()
  assert_eq(trace.contributions.length(), 2)
  near(trace.contributions[0].implied_grades[1], 0.25)
  near(trace.contributions[1].implied_grades[2], 0.25)
  near(trace.outputs[0].aggregate_grades[1], 11.0 / 32.0)
  near(trace.outputs[0].aggregate_grades[2], 20.0 / 32.0)
  near(trace.outputs[0].crisp_value, 83.0 / 63.0)
  near(
    m
    .infer_mamdani_with(
      [0.5],
      3,
      @moonfuzzy.product_implication(),
      @moonfuzzy.maximum_aggregation(),
      @moonfuzzy.SampledCentroid,
    )
    .unwrap()[0],
    4.0 / 3.0,
  )
  near(
    m
    .infer_mamdani_with(
      [0.5],
      3,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.MeanOfMaximum,
    )
    .unwrap()[0],
    2.0,
  )
  // Bisector's documented within-segment coordinate approximation, not exact sqrt.
  near(
    m
    .infer_mamdani_with(
      [0.5],
      3,
      @moonfuzzy.product_implication(),
      @moonfuzzy.probabilistic_aggregation(),
      @moonfuzzy.Bisector,
    )
    .unwrap()[0],
    41.0 / 31.0,
  )
}

///|
test "public Sugeno isolates output denominators and traces weighted terms" {
  let on = @moonfuzzy.triangle("on", 0.0, 1.0, 2.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 2.0, [on]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let z = @moonfuzzy.variable("z", 0.0, 10.0, []).unwrap()
  let a = @moonfuzzy.is_set("x", "on")
  let m = @moonfuzzy.system(
    [x],
    [y, z],
    [
      @moonfuzzy.rule(a, @moonfuzzy.sugeno_constant("y", 8.0), 1.0).unwrap(),
      @moonfuzzy.rule(a, @moonfuzzy.sugeno_linear("y", 1.0, [2.0]), 0.5).unwrap(),
      @moonfuzzy.rule(a, @moonfuzzy.sugeno_constant("z", 10.0), 0.25).unwrap(),
    ],
    @moonfuzzy.min_max_connective(),
  ).unwrap()
  let out = m.infer_sugeno([0.5]).unwrap()
  near(out[0], 6.0)
  near(out[1], 10.0)
  let terms = m.sugeno_contributions("y", [0.5]).unwrap()
  assert_eq(terms.length(), 2)
  near(terms[0].weighted_value, 4.0)
  near(terms[1].weighted_value, 0.5)
  near(terms[1].consequent_value, 2.0)
  assert_true(m.infer_sugeno([2.0]) is Err(@moonfuzzy.NoFiredRule(_)))
  near(m.infer_sugeno([0.5]).unwrap()[0], 6.0)
}

///|
test "public antecedent trees and diagnostics have hand-computed semantics" {
  let l = @moonfuzzy.left_shoulder("l", 0.0, 4.0).unwrap()
  let r = @moonfuzzy.right_shoulder("r", 0.0, 4.0).unwrap()
  let x = @moonfuzzy.variable("x", 0.0, 4.0, [l, r]).unwrap()
  let y = @moonfuzzy.variable("y", 0.0, 10.0, []).unwrap()
  let a = @moonfuzzy.both(
    @moonfuzzy.is_set("x", "l"),
    @moonfuzzy.either(
      @moonfuzzy.is_set("x", "r"),
      @moonfuzzy.negate(@moonfuzzy.is_set("x", "l")),
    ),
  )
  let rr = @moonfuzzy.rule(a, @moonfuzzy.sugeno_constant("y", 2.0), 0.5).unwrap()
  for
    pair in [
      (@moonfuzzy.min_max_connective(), 0.125),
      (@moonfuzzy.product_probabilistic_connective(), 0.1640625),
      (@moonfuzzy.max_connective(), 0.375),
      (@moonfuzzy.probabilistic_connective(), 0.1640625),
    ] {
    let m = @moonfuzzy.system([x], [y], [rr], pair.0).unwrap()
    near(m.activations([1.0]).unwrap()[0].weighted_grade, pair.1)
  }
  let classification = x.classify(2.0).unwrap()
  assert_eq(classification.labels.length(), 2)
  near(classification.ambiguity, 1.0)
  near(x.normalize(1.0).unwrap(), 0.25)
  near(x.denormalize(0.25).unwrap(), 1.0)
  assert_eq(x.partition_gaps(5, 0.5).unwrap().length(), 0)
  near(@moonfuzzy.fuzzy_jaccard(l, r, 0.0, 4.0, 5).unwrap(), 1.0 / 3.0)
}
