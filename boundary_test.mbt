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
