///|
// Independent expectations: integral x*x / integral x = 2/3; not a round trip.
test "review centroid integrates an asymmetric linear segment" {
  let value = match defuzzify_centroid([0.0, 1.0], [0.0, 1.0]) {
    Ok(value) => value
    Err(_) => abort("centroid")
  }
  assert_true((value - 2.0 / 3.0).abs() < 0.000000000001)
}

///|
test "review constructors reject nonfinite numeric parameters" {
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  assert_true(triangle("bad", 0.0, nan, 1.0) is Err(_))
  assert_true(trapezoid("bad", 0.0, 0.2, 0.8, inf) is Err(_))
  assert_true(singleton("bad", nan) is Err(_))
  assert_true(gaussian("bad", inf, 1.0) is Err(_))
  assert_true(sigmoid("bad", nan, 0.0) is Err(_))
  assert_true(left_shoulder("bad", nan, 1.0) is Err(_))
  assert_true(right_shoulder("bad", 0.0, inf) is Err(_))
  assert_true(variable("bad", nan, 1.0, []) is Err(_))
  assert_true(
    rule(is_set("x", "low"), sugeno_constant("y", 1.0), nan) is Err(_),
  )
}

///|
test "review sampled curve validates the entire curve before interpolation" {
  let curve : SampledCurve = { axis: [0.0, 1.0, 0.5], grades: [0.0, 1.0, 0.5], }
  assert_true(curve.membership_at(0.25) is Err(NonIncreasingAxis))
  assert_true(curve.membership_at(-1.0) is Err(NonIncreasingAxis))
}

///|
test "review curve methods reject NaN consistently" {
  let nan = 0.0 / 0.0
  let curve : SampledCurve = { axis: [0.0, 1.0], grades: [nan, 1.0], }
  assert_true(curve.area() is Err(_))
  assert_true(curve.alpha_cut(0.5) is Err(_))
  assert_true(curve.membership_at(0.5) is Err(_))
  assert_true(defuzzify_centroid([0.0, 1.0], [nan, 1.0]) is Err(_))
}

///|
test "review model snapshots caller owned arrays" {
  let low = triangle("low", 0.0, 0.0, 1.0).unwrap()
  let sets = [low]
  let input = variable("x", 0.0, 1.0, sets).unwrap()
  sets.clear()
  assert_eq(input.fuzzify(0.0).length(), 1)
  let coefficients = [2.0]
  let r = rule(is_set("x", "low"), sugeno_linear("y", 1.0, coefficients), 1.0).unwrap()
  coefficients[0] = 100.0
  let inputs = [input]
  let outputs = [variable("y", 0.0, 10.0, []).unwrap()]
  let rules = [r]
  let model = system(inputs, outputs, rules, min_max_connective()).unwrap()
  inputs.clear()
  outputs.clear()
  rules.clear()
  assert_true(model.infer_sugeno([0.5]) is Ok([2.0]))
}

///|
test "review system snapshots nested sets and direct linear consequent arrays" {
  let low = triangle("low", 0.0, 0.0, 1.0).unwrap()
  let input = variable("x", 0.0, 1.0, [low]).unwrap()
  let c = [2.0]
  let r = rule(is_set("x", "low"), SugenoLinear("y", 1.0, c), 1.0).unwrap()
  c[0] = 20.0
  let model = system(
    [input],
    [variable("y", 0.0, 10.0, []).unwrap()],
    [r],
    min_max_connective(),
  ).unwrap()
  input.sets.clear()
  match r.consequent {
    SugenoLinear(_, _, coefficients) => coefficients[0] = 40.0
    _ => ()
  }
  assert_true(model.infer_sugeno([0.5]) is Ok([2.0]))
}

///|
test "review all numeric boundaries reject NaN and infinities" {
  for invalid in [0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0] {
    assert_true(triangle("x", invalid, 0.5, 1.0) is Err(_))
    assert_true(triangle("x", 0.0, invalid, 1.0) is Err(_))
    assert_true(triangle("x", 0.0, 0.5, invalid) is Err(_))
    assert_true(trapezoid("x", invalid, 0.2, 0.8, 1.0) is Err(_))
    assert_true(trapezoid("x", 0.0, invalid, 0.8, 1.0) is Err(_))
    assert_true(trapezoid("x", 0.0, 0.2, invalid, 1.0) is Err(_))
    assert_true(trapezoid("x", 0.0, 0.2, 0.8, invalid) is Err(_))
    assert_true(singleton("x", invalid) is Err(_))
    assert_true(gaussian("x", invalid, 1.0) is Err(_))
    assert_true(gaussian("x", 0.0, invalid) is Err(_))
    assert_true(sigmoid("x", invalid, 0.0) is Err(_))
    assert_true(sigmoid("x", 1.0, invalid) is Err(_))
    assert_true(left_shoulder("x", invalid, 1.0) is Err(_))
    assert_true(left_shoulder("x", 0.0, invalid) is Err(_))
    assert_true(right_shoulder("x", invalid, 1.0) is Err(_))
    assert_true(right_shoulder("x", 0.0, invalid) is Err(_))
    assert_true(variable("x", invalid, 1.0, []) is Err(_))
    assert_true(variable("x", 0.0, invalid, []) is Err(_))
    let set = triangle("low", 0.0, 0.0, 1.0).unwrap()
    let v = variable("x", 0.0, 1.0, [set]).unwrap()
    let out = variable("y", 0.0, 10.0, [set]).unwrap()
    assert_eq(set.membership(invalid), 0.0)
    assert_true(v.normalize(invalid) is Err(_))
    assert_true(v.denormalize(invalid) is Err(_))
    assert_true(v.partition_gaps(10, invalid) is Err(_))
    assert_true(sample_set(set, invalid, 1.0, 10) is Err(_))
    assert_true(set.alpha_cut(invalid, 0.0, 1.0) is Err(_))
    assert_true(
      rule(is_set("x", "low"), sugeno_constant("y", invalid), 1.0) is Err(_),
    )
    assert_true(
      rule(is_set("x", "low"), sugeno_linear("y", 0.0, [invalid]), 1.0)
      is Err(_),
    )
    let r = rule(is_set("x", "low"), sugeno_constant("y", 2.0), 1.0).unwrap()
    let model = system([v], [out], [r], min_max_connective()).unwrap()
    assert_true(model.validate_input([invalid]) is Err(_))
    assert_true(model.infer_sugeno([invalid]) is Err(_))
    assert_true(model.infer_mamdani([invalid], 10) is Err(_))
    assert_true(model.activations([invalid]) is Err(_))
    assert_true(model.sugeno_contributions("y", [invalid]) is Err(_))
    assert_true(model.infer_sugeno_batch([[invalid]]) is Err(_))
    assert_true(model.infer_mamdani_batch([[invalid]], 10) is Err(_))
    assert_true(
      model.infer_mamdani_trace(
        [invalid],
        10,
        MinimumImplication,
        MaximumAggregation,
        SampledCentroid,
      )
      is Err(_),
    )
    assert_true(model.coverage([[0.5]], invalid) is Err(_))
    let curve = sample_set(set, 0.0, 1.0, 10).unwrap()
    assert_true(curve.alpha_cut(invalid) is Err(_))
    assert_true(curve.membership_at(invalid) is Err(_))
    assert_true(defuzzify_centroid([0.0, invalid], [0.5, 1.0]) is Err(_))
    assert_true(defuzzify_centroid([0.0, 1.0], [0.5, invalid]) is Err(_))
  }
}
