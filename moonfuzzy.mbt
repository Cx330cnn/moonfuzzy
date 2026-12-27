///|
/// A normalized shape used to turn a crisp input into a membership grade.
pub enum MembershipShape {
  Triangle(Double, Double, Double)
  Trapezoid(Double, Double, Double, Double)
  Singleton(Double)
  Gaussian(Double, Double)
  Sigmoid(Double, Double)
  LeftShoulder(Double, Double)
  RightShoulder(Double, Double)
}

///|
/// A named fuzzy set over one input or output domain.
pub struct FuzzySet {
  name : String
  shape : MembershipShape
}

///|
/// Errors returned when a model or evaluation request is malformed.
pub enum FuzzyError {
  EmptyName
  InvalidShape
  EmptyDomain
  MissingInput(String)
  MissingSet(String, String)
  InputCount(Int32, Int32)
  MissingConsequent(String, String)
  NoFiredRule(String)
  CoefficientCount(String)
  EmptyRuleBase
  InvalidResolution
  InvalidWeight
  DuplicateVariable(String)
  DuplicateSet(String, String)
  MissingOutput(String)
  NoMembershipArea
  NoLinguisticLabels(String)
  NoLabelMatches(String)
  ValueOutsideDomain(String)
  ValueOutsideUnitInterval
}

///|
/// A linguistic variable groups fuzzy sets over a bounded crisp domain.
pub struct LinguisticVariable {
  name : String
  minimum : Double
  maximum : Double
  sets : Array[FuzzySet]
}

///|
/// Create a validated triangular membership function.
pub fn triangle(
  name : String,
  left : Double,
  peak : Double,
  right : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(left) ||
    !finite(peak) ||
    !finite(right) ||
    !finite(right - left) ||
    left > peak ||
    peak > right ||
    left == right {
    return Err(InvalidShape)
  }
  Ok({ name, shape: Triangle(left, peak, right), })
}

///|
/// Create a validated trapezoidal membership function.
pub fn trapezoid(
  name : String,
  left : Double,
  shoulder_left : Double,
  shoulder_right : Double,
  right : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(left) ||
    !finite(shoulder_left) ||
    !finite(shoulder_right) ||
    !finite(right) ||
    !finite(right - left) ||
    left > shoulder_left ||
    shoulder_left > shoulder_right ||
    shoulder_right > right ||
    left == right {
    return Err(InvalidShape)
  }
  Ok({ name, shape: Trapezoid(left, shoulder_left, shoulder_right, right), })
}

///|
/// Create a singleton set, useful for discrete domains.
pub fn singleton(name : String, value : Double) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(value) {
    return Err(InvalidShape)
  }
  Ok({ name, shape: Singleton(value), })
}

///|
/// Return the degree to which a crisp value belongs to a set, in [0, 1].
pub fn FuzzySet::membership(self : FuzzySet, value : Double) -> Double {
  if !finite(value) {
    return 0.0
  }
  self.grade_pair(value, false).0
}

///|
// Avoid rounding both the distance and span before dividing. Keep the
// remaining quotient error for products of antecedents, not for a tolerance.
fn quotient_pair(
  n : (Double, Double),
  d : (Double, Double),
) -> (Double, Double) {
  let q = n.0 / d.0
  let p = q * d.0
  if !finite(p) {
    return (q, 0.0)
  }
  let rem = n.0 - p - product_tail(q, d.0, p) + (n.1 - q * d.1)
  compensated_add((q, 0.0), rem / d.0)
}

///|
// Fast path when all coordinates fit the same short decimal scale.
// Check each conversion by exact round-trip; in this range both integer
// differences are exact. Never snap a nearby binary input to a decimal grid.
fn decimal_ticks(
  x : Double,
  a : Double,
  b : Double,
) -> (Double, Double, Double, Double)? {
  let mut d = 1.0
  let bound = or_max(x.abs(), or_max(a.abs(), b.abs()))
  while d <= 1.0e15 && bound * d <= 1.0e15 {
    let i = @math.round(x * d)
    if i / d == x {
      let l = @math.round(a * d)
      let r = @math.round(b * d)
      if l / d == a && r / d == b {
        return Some((i, l, r, d))
      }
    }
    d *= 10.0
  }
  None
}

///|
fn decimal_span(x : Double, a : Double, b : Double) -> (Double, Double)? {
  match decimal_ticks(x, a, b) {
    Some((i, l, r, _)) if l != r => Some((i - l, r - l))
    _ => None
  }
}

///|
// A binary point between two decimal ticks must not change the scale of
// the fixed ramp endpoints. Combine each coordinate's own round-trip
// residual with the exact subtraction error before division.
fn coordinate_tail(x : Double) -> Double {
  if x == @math.round(x) {
    return 0.0
  }
  match decimal_span(x, 0.0, 1.0) {
    Some((n, d)) => quotient_pair((n, 0.0), (d, 0.0)).1
    None => 0.0
  }
}

///|
fn ramp_pair(
  x : Double,
  zero : Double,
  top : Double,
  inverse : Bool,
) -> (Double, Double) {
  let a = if inverse { top } else { zero }
  let b = if inverse { zero } else { top }
  let v = match decimal_span(x, a, b) {
    Some((n, d)) => quotient_pair((n, 0.0), (d, 0.0))
    None => quotient_pair(coordinate_delta(x, a), coordinate_delta(b, a))
  }
  if v.0 == 1.0 || v.0 == 0.0 {
    (v.0, 0.0)
  } else {
    v
  }
}

///|
fn FuzzySet::grade_pair(
  self : FuzzySet,
  value : Double,
  inverse : Bool,
) -> (Double, Double) {
  let grade = match self.shape {
    Triangle(a, b, c) =>
      if value < a || value > c {
        0.0
      } else if value == b {
        1.0
      } else if value < b {
        return ramp_pair(value, a, b, inverse)
      } else {
        return ramp_pair(value, c, b, inverse)
      }
    Trapezoid(a, b, c, d) =>
      if value < a || value > d {
        0.0
      } else if value >= b && value <= c {
        1.0
      } else if value < b {
        return ramp_pair(value, a, b, inverse)
      } else {
        return ramp_pair(value, d, c, inverse)
      }
    Singleton(x) => if value == x { 1.0 } else { 0.0 }
    Gaussian(center, spread) => {
      let e = gaussian_power(value, center, spread).0
      if inverse {
        return (-@math.expm1(e), 0.0)
      }
      @math.exp(e)
    }
    Sigmoid(slope, center) => {
      let z = sigmoid_z(value, center, slope)
      return (logistic(if inverse { -z } else { z }), 0.0)
    }
    LeftShoulder(plateau_end, zero_start) =>
      if value <= plateau_end {
        1.0
      } else if value >= zero_start {
        0.0
      } else {
        return ramp_pair(value, zero_start, plateau_end, inverse)
      }
    RightShoulder(zero_end, plateau_start) =>
      if value <= zero_end {
        0.0
      } else if value >= plateau_start {
        1.0
      } else {
        return ramp_pair(value, zero_end, plateau_start, inverse)
      }
  }
  (if inverse { 1.0 - grade } else { grade }, 0.0)
}

///|
// A point on a decimal grid and a neighbouring binary value must use
// the same center and scale. Rounding just the distance on the fallback
// path can otherwise create a dip inside a monotone branch of a cut.
fn coordinate_delta(x : Double, center : Double) -> (Double, Double) {
  let (hi, lo) = compensated_add((x, 0.0), -center)
  compensated_add(
    (hi, 0.0),
    lo + (coordinate_tail(x) - coordinate_tail(center)),
  )
}

///|
// A finite pair can have an unrepresentable difference. Scale the two
// terms separately only in that case, retaining ordinary close differences.
fn gaussian_z(x : Double, center : Double, spread : Double) -> Double {
  // Use the same decimal scale as affine premises for ordinary parameters.
  // In particular 0.3 - 0.2 and 0.4 - 0.3 must describe equal distances.
  if decimal_ticks(x, center, spread) is Some((i, c, s, _)) {
    return (i - c) / s
  }
  let d = coordinate_delta(x, center)
  if finite(d.0) {
    quotient_pair(d, (spread, coordinate_tail(spread))).0
  } else {
    x / spread - center / spread
  }
}

///|
// Do not round the standardized distance before squaring it. Two Gaussian
// factors with offsets 3,4 and one with offset 5 have the same exponent
// for every common spread. Keep the quotient tail until the AND is folded.
fn gaussian_power(
  x : Double,
  center : Double,
  spread : Double,
) -> (Double, Double) {
  if decimal_ticks(x, center, spread) is Some((i, c, s, _)) {
    let a = i - c
    let n = a * a
    let d = s * s
    let (q, r) = quotient_pair(
      (n, product_tail(a, a, n)),
      (d, product_tail(s, s, d)),
    )
    return (-0.5 * q, -0.5 * r)
  }
  let delta = coordinate_delta(x, center)
  if finite(delta.0) {
    let (z, tail) = quotient_pair(delta, (spread, coordinate_tail(spread)))
    let p = -0.5 * z * z
    if finite(p) {
      return compensated_add((p, 0.0), product_tail(-0.5 * z, z, p) - z * tail)
    }
    return (p, 0.0)
  }
  let z = x / spread - center / spread
  (-0.5 * z * z, 0.0)
}

///|
fn sigmoid_z(x : Double, center : Double, slope : Double) -> Double {
  if decimal_ticks(x, center, slope) is Some((i, c, s, d)) &&
    d <= 1.0e7 &&
    ((i - c) * s).abs() <= 4503599627370496.0 {
    return (i - c) * s / (d * d)
  }
  let (d, tail) = coordinate_delta(x, center)
  if finite(d) {
    let p = d * slope
    if finite(p) {
      p +
      (product_tail(d, slope, p) + (tail * slope + coordinate_tail(slope) * d))
    } else {
      p
    }
  } else {
    x * slope - center * slope
  }
}

///|
fn logistic(z : Double) -> Double {
  // Rounding the denominator independently can make the quotient decrease
  // as the exponential increases, splitting a closed cut by one ulp.
  let e = @math.exp(-z.abs())
  let numerator = if z >= 0.0 { 1.0 } else { e }
  quotient_pair((numerator, 0.0), compensated_add((1.0, 0.0), e)).0
}

///|
// Evaluate small complements directly instead of subtracting a rounded 1.
fn FuzzySet::complement(self : FuzzySet, x : Double) -> Double {
  self.grade_pair(x, true).0
}

///|
/// Create a variable with a checked, non-empty domain.
pub fn variable(
  name : String,
  minimum : Double,
  maximum : Double,
  sets : Array[FuzzySet],
) -> Result[LinguisticVariable, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(minimum) ||
    !finite(maximum) ||
    !finite(maximum - minimum) ||
    minimum >= maximum {
    return Err(EmptyDomain)
  }
  Ok({ name, minimum, maximum, sets: sets.copy(), })
}

///|
/// Combine antecedent grades using the minimum t-norm.
pub fn and_min(left : Double, right : Double) -> Double {
  if left < right {
    left
  } else {
    right
  }
}

///|
/// Combine antecedent grades using the product t-norm.
pub fn and_product(left : Double, right : Double) -> Double {
  left * right
}

///|
/// Combine alternative antecedent grades using the maximum s-norm.
pub fn or_max(left : Double, right : Double) -> Double {
  if left > right {
    left
  } else {
    right
  }
}

///|
/// Combine alternative antecedent grades using the probabilistic sum.
pub fn or_probabilistic(left : Double, right : Double) -> Double {
  // Round the union once, retaining both subtraction and product errors.
  // Otherwise S(0.2,0.375) can fall below the closed half cut.
  if left == 0.0 || right == 1.0 {
    return right
  }
  if right == 0.0 || left == 1.0 {
    return left
  }
  let (a, b) = weight_fraction(left)
  let (c, d) = weight_fraction(right)
  combine_precise(
    quotient_pair((a, 0.0), (b, 0.0)),
    quotient_pair((c, 0.0), (d, 0.0)),
    false,
  ).0
}

///|
/// Logical operator used to combine rule antecedents.
pub enum Connective {
  Minimum
  Product
  Maximum
}

///|
/// A fuzzy proposition selects a named set on a named variable.
pub enum Antecedent {
  Is(String, String)
  And(Antecedent, Antecedent)
  Or(Antecedent, Antecedent)
  Not(Antecedent)
}

///|
/// A zero-order Sugeno consequent is a constant crisp output.
pub enum Consequent {
  Mamdani(String, String)
  SugenoConstant(String, Double)
  SugenoLinear(String, Double, Array[Double])
}

///|
/// A weighted fuzzy production rule.
pub struct Rule {
  antecedent : Antecedent
  consequent : Consequent
  weight : Double
}

///|
/// A reusable rule base with explicit input and output variables.
pub struct System {
  inputs : Array[LinguisticVariable]
  outputs : Array[LinguisticVariable]
  rules : Array[Rule]
  connective : Connective
}

///|
/// Create a weighted rule. Weight must lie in the closed unit interval.
pub fn rule(
  antecedent : Antecedent,
  consequent : Consequent,
  weight : Double,
) -> Result[Rule, FuzzyError] {
  if !finite(weight) || weight < 0.0 || weight > 1.0 {
    return Err(InvalidWeight)
  }
  match consequent {
    SugenoConstant(_, value) if !finite(value) => return Err(InvalidShape)
    SugenoLinear(_, bias, coefficients) => {
      if !finite(bias) {
        return Err(InvalidShape)
      }
      for coefficient in coefficients {
        if !finite(coefficient) {
          return Err(InvalidShape)
        }
      }
    }
    _ => ()
  }
  Ok({ antecedent, consequent: snapshot_consequent(consequent), weight, })
}

///|
/// Build a system after checking that its rule base is non-empty.
pub fn system(
  inputs : Array[LinguisticVariable],
  outputs : Array[LinguisticVariable],
  rules : Array[Rule],
  connective : Connective,
) -> Result[System, FuzzyError] {
  if rules.length() == 0 {
    return Err(EmptyRuleBase)
  }
  match validate_variable_names(inputs) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match validate_variable_names(outputs) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match validate_rules(inputs, outputs, rules) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  Ok({
    inputs: inputs.map(snapshot_variable),
    outputs: outputs.map(snapshot_variable),
    rules: rules.map(snapshot_rule),
    connective,
  })
}

///|
/// Resolve a variable by name, returning its position for compact rule evaluation.
fn find_variable(
  variables : Array[LinguisticVariable],
  name : String,
) -> Int32? {
  let mut index = 0
  while index < variables.length() {
    if variables[index].name == name {
      return Some(index)
    }
    index = index + 1
  }
  None
}

///|
/// Resolve a fuzzy set inside a variable by name.
fn find_set(variable : LinguisticVariable, name : String) -> FuzzySet? {
  let mut index = 0
  while index < variable.sets.length() {
    if variable.sets[index].name == name {
      return Some(variable.sets[index])
    }
    index = index + 1
  }
  None
}

///|
// Carry the low part across operator boundaries and the rule weight.
// Without it, inserting S(u,0) rounds an intermediate product before
// the next multiplication and can destroy an exact tie between peaks.
fn combine_precise(
  a : (Double, Double),
  b : (Double, Double),
  is_and : Bool,
) -> (Double, Double) {
  let terms = Array()
  let sign = if is_and { 1.0 } else { -1.0 }
  if !is_and {
    balance_add(terms, a.0)
    balance_add(terms, a.1)
    balance_add(terms, b.0)
    balance_add(terms, b.1)
  }
  balance_product(terms, sign * a.0, b.0)
  balance_product(terms, sign * a.1, b.0)
  balance_product(terms, sign * a.0, b.1)
  balance_product(terms, sign * a.1, b.1)
  let mut pair = (0.0, 0.0)
  for term in terms {
    pair = compensated_add(pair, term)
  }
  // Saturated factors have their own log shortfall for peak comparison.
  if pair.0 == 1.0 {
    (1.0, 0.0)
  } else {
    pair
  }
}

///|
priv struct Evaluation {
  raw : Double
  weighted : Double
  residue : Double
  loss : Double
}

///|
// Keep a short decimal weight on the same scale as a ramp evaluated at
// the corresponding fraction (e.g. 3/10). Only use a fraction that maps
// back to the original Double; adjacent weights never snap to one another.
fn weight_fraction(w : Double) -> (Double, Double) {
  if w == 1.0 || w == 0.0 {
    return (w, 1.0)
  }
  let mut d = 10.0
  while d <= 1.0e15 {
    let n = @math.round(w * d)
    if n / d == w {
      return (n, d)
    }
    d = d * 10.0
  }
  (w, 1.0)
}

///|
// Resolve and group the premise once per traversal. Both floating evaluation
// and exact comparison must see the same grouping, including negated groups.
priv enum PremiseStep {
  Leaf(FuzzySet, Double, Bool)
  GaussianLog(Double, Bool)
  Reduce(Bool, Int32)
}

///|
fn premise_steps(
  node : Antecedent,
  variables : Array[LinguisticVariable],
  values : Array[Double],
  connective : Connective,
  group~ : Bool = true,
) -> Result[Array[PremiseStep], FuzzyError] {
  let steps = Array()
  let todo : Array[(Antecedent, Bool, Bool?, Int32)] = [(node, false, None, -1)]
  let mut size = 0
  let exponents : Array[Array[Double]?] = []
  while !todo.is_empty() {
    let (current, inverted, parent, start) = todo.pop().unwrap()
    match current {
      Is(name, label) => {
        guard find_variable(variables, name) is Some(i) else {
          return Err(MissingInput(name))
        }
        guard find_set(variables[i], label) is Some(set) else {
          return Err(MissingSet(name, label))
        }
        let x = values[i]
        // In a Product AND run, multiply Gaussian factors by summing
        // exponents before rounding exp. The dual OR run combines their
        // complements. Mixed factors and nested runs stay independent.
        if group &&
          connective is Product &&
          parent == Some(!inverted) &&
          set.shape is Gaussian(center, spread) {
          let (e, tail) = gaussian_power(x, center, spread)
          if e >= -750.0 {
            let k = exponents.length() - 1
            let parts = match exponents[k] {
              Some(a) => a
              None => {
                let a = Array()
                exponents[k] = Some(a)
                a
              }
            }
            balance_add(parts, e)
            balance_add(parts, tail)
            continue
          }
        }
        steps.push(Leaf(set, x, inverted))
        size += 1
      }
      Not(child) => todo.push((child, !inverted, parent, -1))
      And(left, right) | Or(left, right) => {
        let both = if connective is Maximum {
          inverted
        } else {
          (current is And(_, _)) != inverted
        }
        if start < 0 {
          if parent != Some(both) {
            todo.push((current, inverted, parent, size))
            exponents.push(None)
          }
          todo.push((right, inverted, Some(both), -1))
          todo.push((left, inverted, Some(both), -1))
        } else {
          if exponents.pop().unwrap() is Some(parts) {
            let mut e = 0.0
            for part in parts {
              e += part
            }
            steps.push(GaussianLog(e, !both))
            size += 1
          }
          if size > start + 1 {
            steps.push(Reduce(both, start))
          }
          size = start + 1
        }
      }
    }
  }
  Ok(steps)
}

///|
/// Evaluate one proposition tree against an ordered input vector.
fn evaluate_antecedent(
  node : Antecedent,
  variables : Array[LinguisticVariable],
  values : Array[Double],
  connective : Connective,
  weight~ : Double = 1.0,
  log_loss~ : Bool = false,
) -> Result[Evaluation, FuzzyError] {
  let results : Array[(Double, Double, Double)] = []
  let exact = -1.0 / 0.0
  let steps = match premise_steps(node, variables, values, connective) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  for step in steps {
    match step {
      GaussianLog(e, inverted) => {
        let g = if inverted { -@math.expm1(e) } else { @math.exp(e) }
        let loss = if !log_loss || g != 1.0 {
          exact
        } else if inverted {
          e
        } else {
          @math.ln(-@math.expm1(e))
        }
        results.push((g, loss, 0.0))
      }
      Leaf(set, x, inverted) => {
        let (g, tail) = set.grade_pair(x, inverted)
        let loss = if !log_loss || g != 1.0 {
          exact
        } else if inverted {
          set.log_membership(x)
        } else {
          set.log_complement(x)
        }
        let low = if tail == 0.0 &&
          g > 0.0 &&
          g < 1.0 &&
          !(set.shape is Gaussian(_, _)) &&
          !(set.shape is Sigmoid(_, _)) {
          let (n, d) = weight_fraction(g)
          quotient_pair((n, 0.0), (d, 0.0)).1
        } else {
          tail
        }
        results.push((g, loss, low))
      }
      Reduce(is_and, start) => {
        // Fix the order of non-idempotent operations. A one-bit change
        // in the height can otherwise select the opposite peak in MOM.
        if connective is Product && results.length() - start > 2 {
          let group = Array()
          while results.length() > start {
            group.push(results.pop().unwrap())
          }
          group.sort()
          for item in group {
            results.push(item)
          }
        }
        let mut acc = results.pop().unwrap()
        while results.length() > start {
          let other = results.pop().unwrap()
          if connective is Product {
            let (g, residue) = combine_precise(
              (acc.0, acc.2),
              (other.0, other.2),
              is_and,
            )
            let loss = if !log_loss {
              exact
            } else if is_and {
              product_loss(acc.1, other.1)
            } else {
              union_loss((acc.0, acc.1), (other.0, other.1), g)
            }
            acc = (g, loss, residue)
          } else if acc.0 == other.0 {
            acc = (
              acc.0,
              if is_and {
                or_max(acc.1, other.1)
              } else {
                and_min(acc.1, other.1)
              },
              if is_and {
                and_min(acc.2, other.2)
              } else {
                or_max(acc.2, other.2)
              },
            )
          } else if combine_grade(acc.0, other.0, Minimum, is_and) == other.0 {
            acc = other
          }
        }
        results.push(acc)
      }
    }
  }
  let (raw, loss, tail) = results[0]
  let (weighted, residue) = if raw == 0.0 || weight == 0.0 {
    (0.0, 0.0)
  } else if weight == 1.0 {
    (raw, tail)
  } else {
    let (n, d) = weight_fraction(weight)
    combine_precise((raw, tail), quotient_pair((n, 0.0), (d, 0.0)), true)
  }
  Ok({ raw, weighted, residue, loss, })
}

///|
// Store the log of the relative shortfall from the reported grade, so a
// saturated factor retains its ordering even after multiplication by 0.5.
fn union_loss(a : (Double, Double), b : (Double, Double), g : Double) -> Double {
  let exact = -1.0 / 0.0
  if g == 1.0 {
    let x = if a.0 == 1.0 { a.1 } else { @math.ln_1p(-a.0) }
    let y = if b.0 == 1.0 { b.1 } else { @math.ln_1p(-b.0) }
    return x + y
  }
  if g == 0.0 || (a.1.is_inf() && b.1.is_inf()) {
    return exact
  }
  // S(a,b)-S(a-da,b-db) = da(1-b)+db(1-a)+da*db.
  let da = @math.ln(a.0) + a.1
  let db = @math.ln(b.0) + b.1
  let terms = [da + @math.ln_1p(-b.0), db + @math.ln_1p(-a.0), da + db]
  terms.sort()
  let mut loss = exact
  for term in terms {
    if !term.is_inf() {
      loss = term + @math.ln_1p(@math.exp(loss - term))
    }
  }
  loss - @math.ln(g)
}

///|
/// Apply a fuzzy t-norm or s-norm to a pair of grades.
fn combine_grade(
  a : Double,
  b : Double,
  connective : Connective,
  is_and : Bool,
) -> Double {
  match connective {
    Minimum => if is_and { and_min(a, b) } else { or_max(a, b) }
    Product => if is_and { and_product(a, b) } else { or_probabilistic(a, b) }
    Maximum => or_max(a, b)
  }
}

///|
/// Evaluate with conventional minimum implication, maximum aggregation,
/// and sampled-centroid defuzzification defaults.
pub fn System::infer_mamdani(
  self : System,
  values : Array[Double],
  resolution : Int32,
) -> Result[Array[Double], FuzzyError] {
  self.infer_mamdani_with(
    values,
    resolution,
    MinimumImplication,
    MaximumAggregation,
    SampledCentroid,
  )
}

///|
/// Evaluate Mamdani rules with explicit implication, aggregation, and defuzzifier.
/// Resolution is the uniform base-grid count (at least two); active consequent
/// shape landmarks refine the grid so a narrow support cannot fall between samples.
pub fn System::infer_mamdani_with(
  self : System,
  values : Array[Double],
  resolution : Int32,
  implication : Implication,
  aggregation : Aggregation,
  defuzzification : Defuzzification,
) -> Result[Array[Double], FuzzyError] {
  match
    self.mamdani_evaluate(
      values, resolution, implication, aggregation, defuzzification, false,
    ) {
    Err(error) => Err(error)
    Ok(trace) => Ok(trace.outputs.map(output => output.crisp_value))
  }
}

///|
/// A rule's sampled contribution to a named Mamdani output.
pub struct MamdaniRuleContribution {
  rule_index : Int32
  firing_strength : Double
  implied_grades : Array[Double]
}

///|
/// The aggregated sampled output and crisp result for one Mamdani variable.
pub struct MamdaniOutputTrace {
  output_name : String
  axis : Array[Double]
  aggregate_grades : Array[Double]
  crisp_value : Double
}

///|
/// A diagnostic record containing output curves and per-rule contributions.
pub struct MamdaniInferenceTrace {
  outputs : Array[MamdaniOutputTrace]
  contributions : Array[MamdaniRuleContribution]
}

///|
/// Evaluate Mamdani inference and retain sampled contributions for inspection.
/// Each contribution's grades align with its output trace's axis. Contributions
/// are emitted in output order, then in the original rule order. The final axis
/// can exceed resolution because active consequent landmarks are merged in.
pub fn System::infer_mamdani_trace(
  self : System,
  values : Array[Double],
  resolution : Int32,
  implication : Implication,
  aggregation : Aggregation,
  defuzzification : Defuzzification,
) -> Result[MamdaniInferenceTrace, FuzzyError] {
  self.mamdani_evaluate(
    values, resolution, implication, aggregation, defuzzification, true,
  )
}

///|
// Prepare once in rule order. Only diagnostics keep all per-rule curves.
priv struct OutputTerm {
  set : FuzzySet
  firing : Double
  residue : Double
  exact_firing : Ratio?
  expansion : ExpGrade?
  firing_loss : Double
  firing_tail : Double
  plateau : (Double, Double)?
  top : PeakSpan?
  omit : Bool
  grades : Array[Double]
}

///|
// Multiply the two unrounded factors once, both for trace samples and
// for analytical endpoint maxima. The public grade stays a Double.
fn product_height(
  firing : Double,
  residue : Double,
  grade : (Double, Double),
) -> Double {
  let p = firing * grade.0
  if grade.0 == 0.0 || grade.0 == 1.0 || (residue == 0.0 && grade.1 == 0.0) {
    return p
  }
  p +
  (product_tail(firing, grade.0, p) + (residue * grade.0 + firing * grade.1))
}

///|
fn OutputTerm::implied(
  self : OutputTerm,
  x : Double,
  implication : Implication,
  unit : Double,
) -> Double {
  if self.omit || self.firing == 0.0 {
    return 0.0
  }
  let grade = self.set.grade_pair(x, false)
  match implication {
    MinimumImplication =>
      match self.plateau {
        Some((lo, hi)) if x >= lo && x <= hi => self.firing
        _ => clipped_height(self.firing, grade.0, unit)
      }
    ProductImplication => product_height(self.firing, self.residue, grade)
  }
}

///|
// No tolerance-based simplification: only remove a grid knot from the
// mass calculation if its two neighbors lie on the same uncut linear side.
fn OutputTerm::linear_side(
  self : OutputTerm,
  lo : Double,
  hi : Double,
  implication : Implication,
) -> Bool {
  if implication is MinimumImplication &&
    self.plateau is Some((a, b)) &&
    hi > a &&
    lo < b {
    return false
  }
  match self.set.shape {
    Triangle(a, b, c) => (lo >= a && hi <= b) || (lo >= b && hi <= c)
    Trapezoid(a, b, c, d) => (lo >= a && hi <= b) || (lo >= c && hi <= d)
    LeftShoulder(a, b) | RightShoulder(a, b) => lo >= a && hi <= b
    _ => false
  }
}

///|
// Over the open interval the endpoint values are the one-sided limits.
// A singleton, by contrast, is a sampled peak and includes its neighbors.
fn OutputTerm::constant_on(self : OutputTerm, lo : Double, hi : Double) -> Bool {
  if self.omit || self.firing == 0.0 {
    return true
  }
  if self.plateau is Some((a, b)) && lo >= a && hi <= b {
    return true
  }
  match self.set.shape {
    Triangle(a, _, d) => hi <= a || lo >= d
    Trapezoid(a, b, c, d) => hi <= a || lo >= d || (lo >= b && hi <= c)
    LeftShoulder(a, b) | RightShoulder(a, b) => hi <= a || lo >= b
    Singleton(x) => x < lo || x > hi
    Gaussian(_, _) | Sigmoid(_, _) => false
  }
}

///|
// S(t,w) = w + (1-w)t. Any number of fixed factors and at most one
// moving factor preserve an affine side. Two varying factors do not.
fn union_side(
  terms : Array[OutputTerm],
  lo : Double,
  mid : Double,
  hi : Double,
  implication : Implication,
  tiny : Bool,
) -> (Bool, (Double, Double, Double)?) {
  let mut moving = None
  for term in terms {
    if !term.constant_on(lo, hi) {
      if moving is Some(_) {
        return (false, None)
      }
      moving = Some(term)
    }
  }
  match moving {
    None => (true, None)
    Some(term) if term.linear_side(lo, hi, implication) => (true, None)
    Some(term) => (false, if tiny { None } else { term.cut_at(mid) })
  }
}

///|
// Public grades stay Double. A second floor can round two distinct
// endpoint heights to the same grade, even after grid knots are removed.
priv struct MassHeight {
  value : Double
  rest : Array[Double]?
}

///|
fn mass_height(value : Double, column : Array[Double]) -> MassHeight {
  if column.length() < 2 || column.contains(1.0) {
    return { value, rest: None, }
  }
  let parts = union_parts(column)
  balance_add(parts, -value)
  { value, rest: if parts.is_empty() { None } else { Some(parts) }, }
}

///|
// A cut is at zero + h*(top-zero). Retain this representation for area
// comparisons: translating a shape can round its two cuts differently.
priv struct MassKnot {
  skip : Bool
  incoming : MassHeight
  outgoing : MassHeight
  cut : (Double, Double, Double)?
}

///|
// The exterior neighbor records the one-sided limit of a discontinuity.
// Do not count the gap of one representable number as a sloping segment.
// A singleton, unlike a vertical polygon side, has no interior support.
fn OutputTerm::vertical(self : OutputTerm, x : Double, rising : Bool) -> Bool {
  match self.set.shape {
    Triangle(a, b, d) =>
      if rising {
        x == a && a == b
      } else {
        x == d && b == d
      }
    Trapezoid(a, b, c, d) =>
      if rising {
        x == a && a == b
      } else {
        x == d && c == d
      }
    _ => false
  }
}

///|
fn OutputTerm::cut_at(
  self : OutputTerm,
  x : Double,
) -> (Double, Double, Double)? {
  guard self.plateau is Some((lo, hi)) else { return None }
  let h = self.firing
  match self.set.shape {
    Triangle(a, b, _) | Trapezoid(a, b, _, _) | RightShoulder(a, b) if x == lo &&
      a < x &&
      x < b => Some((a, b, h))
    Triangle(_, c, d) | Trapezoid(_, _, c, d) | LeftShoulder(c, d) if x == hi &&
      c < x &&
      x < d => Some((d, c, h))
    _ => None
  }
}

///|
// A shared vertex can end one exposed slope and start a different one.
// Track every term matching the envelope over the last three positions;
// a single winner at the vertex would make the area depend on rule labels.
// This uses O(rules) scratch space even without a diagnostic trace.
priv struct MassSweep {
  ranks : Array[Double]
  runs : Array[Int32]
  knots : Array[MassKnot]
}

///|
// An interval ends at the left limit and starts at the right limit.
// Omit only polygons absent on that side; other rules may leave a nonzero
// floor. Compute limits even when the union is not a single linear term.
fn MassSweep::side_limit(
  self : MassSweep,
  terms : Array[OutputTerm],
  x : Double,
  incoming : Bool,
  implication : Implication,
  aggregation : Aggregation,
  unit : Double,
) -> (MassHeight, Double) {
  let mut rank = 0.0
  let mut grade = 0.0
  let column = Array()
  for j, term in terms {
    if term.vertical(x, incoming) {
      continue
    }
    rank = or_max(rank, self.ranks[j])
    let g = term.implied(x, implication, unit)
    if aggregation is MaximumAggregation {
      grade = or_max(grade, g)
    } else if g > 0.0 {
      column.push(g)
    }
  }
  if column.length() > 2 {
    column.sort()
  }
  for g in column {
    grade = or_probabilistic(grade, g)
  }
  (mass_height(grade, column), rank)
}

///|
fn MassSweep::advance(
  self : MassSweep,
  terms : Array[OutputTerm],
  axis : Array[Double],
  grades : Array[Double],
  point : Int32,
  best : Double,
  column : Array[Double],
  implication : Implication,
  tiny : Bool,
  aggregation : Aggregation,
  unit : Double,
) -> Unit {
  let mut skip = false
  let mut cut = None
  let mut ambiguous = false
  let x = axis[point]
  let mut rising = false
  let mut falling = false
  for j, term in terms {
    if self.ranks[j] > 0.0 {
      rising = rising || term.vertical(x, true)
      falling = falling || term.vertical(x, false)
    }
  }
  let height = mass_height(grades[point], column)
  let (incoming, before) = if rising {
    self.side_limit(terms, x, true, implication, aggregation, unit)
  } else {
    (height, best)
  }
  let (outgoing, after) = if falling {
    self.side_limit(terms, x, false, implication, aggregation, unit)
  } else {
    (height, best)
  }
  if aggregation is ProbabilisticAggregation {
    if point >= 2 && grades[point - 1] > 0.0 {
      let (straight, boundary) = union_side(
        terms,
        axis[point - 2],
        axis[point - 1],
        x,
        implication,
        tiny,
      )
      skip = straight
      cut = boundary
    }
  } else {
    // A ramp ending under a vertical wall still reaches its left limit.
    // Close that run before beginning the independent outgoing one. This
    // prevents the artificial exterior neighbor from splitting the ramp.
    for j, term in terms {
      let enters = self.ranks[j] == before &&
        !(rising && term.vertical(x, true))
      let exits = self.ranks[j] == after &&
        !(falling && term.vertical(x, false))
      let count = if enters { self.runs[j] + 1 } else { 0 }
      self.runs[j] = if !exits { 0 } else if enters { count } else { 1 }
      if count >= 3 && grades[point - 1] > 0.0 {
        if term.linear_side(axis[point - 2], axis[point], implication) {
          skip = true
        } else if !tiny && term.cut_at(axis[point - 1]) is Some(boundary) {
          // Never break a tie between incompatible cuts by iteration order.
          if cut is Some(previous) && previous != boundary {
            ambiguous = true
          }
          cut = Some(boundary)
        }
      }
    }
  }
  if point > 0 {
    let prev = self.knots[point - 1]
    let continuous = prev.incoming.value == grades[point - 1] &&
      prev.outgoing.value == grades[point - 1]
    self.knots[point - 1] = {
      skip: skip && continuous,
      incoming: prev.incoming,
      outgoing: prev.outgoing,
      cut: if skip || ambiguous || !continuous {
        None
      } else {
        cut
      },
    }
  }
  self.knots.push({ skip: false, incoming, outgoing, cut: None, })
}

///|
// One engine for normal inference and diagnostics. Evaluate antecedents once;
// positive activation and positive sampled area are distinct conditions.
fn System::mamdani_evaluate(
  self : System,
  values : Array[Double],
  resolution : Int32,
  implication : Implication,
  aggregation : Aggregation,
  defuzzification : Defuzzification,
  retain_trace : Bool,
) -> Result[MamdaniInferenceTrace, FuzzyError] {
  if values.length() != self.inputs.length() {
    return Err(InputCount(self.inputs.length(), values.length()))
  }
  if resolution < 2 {
    return Err(InvalidResolution)
  }
  let tails = Array()
  let activations = match self.evaluate_rules(values, Some(tails)) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  let outputs = Array()
  let contributions = Array()
  for output in self.outputs {
    let grid = match uniform_axis(output.minimum, output.maximum, resolution) {
      Err(error) => return Err(error)
      Ok(axis) => axis
    }
    let base_axis : Array[(Double, Bool)] = []
    // Lift a whole output together, never a single rule. When the largest
    // firing is below 1e-290, even summing Int32.MAX such terms leaves the
    // cross-products of the probability union far below one rounding bit.
    let mut peak = 0.0
    for i, r in self.rules {
      if r.consequent is Mamdani(name, _) && name == output.name {
        peak = or_max(peak, activations[i].weighted_grade)
      }
    }
    let tiny = peak < 1.0e-290
    if tiny {
      peak = 0.0
      for i, r in self.rules {
        if r.consequent is Mamdani(name, _) && name == output.name {
          peak = or_max(peak, relative_strength(activations[i], r.weight, true))
        }
      }
    }
    if peak == 0.0 {
      return Err(NoFiredRule(output.name))
    }
    // Lifted strength units are 1e-330. Normalize the maximum to 1e-30;
    // the physical unit can round to zero only if every trace grade does.
    let unit = if tiny { peak * 1.0e-300 } else { 1.0 }
    let peaks = Array()
    let terms = Array()
    let mut rule_index = 0
    while rule_index < self.rules.length() {
      match self.rules[rule_index].consequent {
        Mamdani(output_name, set_name) if output_name == output.name => {
          let set = match find_set(output, set_name) {
            None => return Err(MissingConsequent(output.name, set_name))
            Some(found) => found
          }
          let actual = activations[rule_index].weighted_grade
          let residue = if tiny { 0.0 } else { tails[rule_index] }
          let firing = if tiny {
            relative_strength(
              activations[rule_index],
              self.rules[rule_index].weight,
              true,
            ) /
            peak *
            1.0e-30
          } else {
            actual
          }
          let level = if firing > 0.0 && actual == 0.0 {
            1L.reinterpret_as_double()
          } else {
            actual
          }
          // Preserve rounded unit factors and their relative shortfall only
          // for peak comparisons. Public activation and trace grades stay Double.
          let mut firing_loss = -1.0 / 0.0
          if defuzzification is MeanOfMaximum &&
            firing > 0.0 &&
            (
              activations[rule_index].antecedent_grade == 1.0 ||
              self.connective is Product
            ) {
            match
              evaluate_antecedent(
                self.rules[rule_index].antecedent,
                self.inputs,
                values,
                self.connective,
                log_loss=true,
              ) {
              Err(e) => return Err(e)
              Ok(result) => firing_loss = result.loss
            }
          }
          let geometric_loss = firing_loss
          let powers = Array()
          let exact_firing = if !tiny &&
            firing > 0.0 &&
            // A rounded unit still needs the same reconstruction as a
            // scaled copy of the premise on the other side of an area gap.
            (defuzzification is Bisector || defuzzification is MeanOfMaximum) {
            self.firing_correction(
              self.rules[rule_index],
              values,
              firing,
              powers~,
            )
          } else {
            None
          }
          // Reconstruct the entire premise, not just its last operation.
          // A representable deficit is already included in this fraction,
          // whether the factor was attached as a weight or nested in AND.
          // A subnormal complement has already lost precision; in that
          // range use the log even before exp rounds all the way to zero.
          if exact_firing is Some(_) && @math.exp(firing_loss) >= min_normal {
            firing_loss = -1.0 / 0.0
          }
          // Compare the corrected weighted value, not the raw premise.
          // Equivalent ramps may reach the same cap via different weights;
          // assigning a tail to only the nearly saturated side breaks ties.
          let firing_tail = if defuzzification is MeanOfMaximum &&
            exact_firing is Some(cap) {
            (cap - rational(firing)).approx()
          } else {
            0.0
          }
          // For a nonlinear cut use one rounding of the corrected cap, not
          // the rounded intermediate grades from the activation trace. A
          // displaced endpoint changes the other rule's tail at this knot.
          let cut_level = if defuzzification is MeanOfMaximum &&
            implication is MinimumImplication &&
            (set.shape is Gaussian(_, _) || set.shape is Sigmoid(_, _)) &&
            exact_firing is Some(cap) &&
            level < 1.0 {
            let h = cap.approx()
            if h > 0.0 && h < 1.0 {
              h
            } else {
              level
            }
          } else {
            level
          }
          // The plateau must use the same cap as the peak comparison.
          // Sequential OR can lose much of its remaining complement even
          // before the final step rounds the activation to one.
          let mut cut_loss = if level != 1.0 {
            -1.0 / 0.0
          } else if exact_firing is Some(cap) && cap.n < cap.d {
            let gap = (rational(1.0) - cap).approx()
            if gap >= min_normal {
              @math.ln(gap)
            } else {
              cap.log_gap().approx()
            }
          } else {
            geometric_loss
          }
          if defuzzification is MeanOfMaximum &&
            implication is MinimumImplication &&
            level < 1.0 &&
            1.0 - level < 1.0 / 1024.0 &&
            (set.shape is Sigmoid(_, _) || set.shape is Gaussian(_, _)) {
            let deficit = 1.0 - level - firing_tail
            if deficit > 0.0 {
              cut_loss = @math.ln(deficit)
            }
          }
          let edge_cut = if defuzzification is MeanOfMaximum &&
            implication is MinimumImplication &&
            !tiny &&
            level > 0.0 &&
            set.outer_top(output.minimum, output.maximum) is Some(edge) {
            // At a saturating endpoint even the gap between two deficits
            // can underflow. Recover the ratio before converting to Double.
            let (geometric, expression) = if level == 1.0 &&
              set.membership(edge) == 1.0 {
              let extended_powers = Array()
              let h = self.firing_correction(
                self.rules[rule_index],
                values,
                firing,
                extended=true,
                powers=extended_powers,
              )
              (h, extended_powers.get(0))
            } else {
              (exact_firing, powers.get(0))
            }
            set.endpoint_cut(output, edge, cut_level, geometric, expression)
          } else {
            None
          }
          let plateau = if edge_cut is Some(span) {
            Some((span.lo, span.hi))
          } else if implication is MinimumImplication &&
            !tiny &&
            (level < 1.0 || !cut_loss.is_inf()) &&
            set.cap_outside(output, level, exact_firing) {
            None
          } else if !cut_loss.is_inf() && implication is MinimumImplication {
            near_unit_cut(set, output, cut_loss, level < 1.0)
          } else {
            maximum_interval(
              set, output, cut_level, implication, defuzzification, exact_firing,
            )
          }
          // An isolated vertical contact has no interior mass for area methods.
          let contact = match set.shape {
            Triangle(a, _, d) | Trapezoid(a, _, _, d) =>
              a >= output.maximum || d <= output.minimum
            _ => false
          }
          let mut top = None
          if firing > 0.0 {
            add_shape_knots(
              base_axis,
              set.shape,
              output.minimum,
              output.maximum,
            )
            // A clipped ramp changes slope at its alpha cut, not at the
            // nearest uniform sample. Keep the two boundaries explicit.
            if defuzzification is Bisector && plateau is Some((left, right)) {
              base_axis.push((left, false))
              base_axis.push((right, false))
            }
            if defuzzification is MeanOfMaximum {
              let peak = consequent_peak(
                cut_level,
                set,
                output,
                firing,
                residue,
                firing_loss,
                exact_firing,
                implication,
                plateau,
                unit,
                cut_loss,
                firing_tail,
                edge_cut,
                powers.get(0),
              )
              if peak.height > 0.0 {
                top = Some(peak.span)
                peaks.push(peak)
                base_axis.push((peak.span.lo, false))
                base_axis.push((peak.span.hi, false))
              }
            }
          }
          let grades = Array()
          terms.push({
            set,
            residue,
            exact_firing,
            expansion: powers.get(0),
            firing,
            firing_loss,
            firing_tail,
            plateau,
            top,
            omit: contact && !(defuzzification is MeanOfMaximum),
            grades,
          })
          if retain_trace {
            contributions.push({
              rule_index,
              firing_strength: actual,
              implied_grades: grades,
            })
          }
        }
        _ => ()
      }
      rule_index = rule_index + 1
    }
    // Sort declared points before display-only neighbors at the same x.
    base_axis.sort()
    let axis = Array()
    // Merge the original grid with the extra shape/cut knots. A grid
    // coordinate rounded to Double is not the original fraction i/(n-1).
    // Keep that provenance for comparisons, but let declared knots win
    // collisions. The trace still exposes the same sorted Double axis.
    let indices = Array()
    let indexed = !(defuzzification is SampledCentroid) && !tiny
    let mut next = 0
    for i, x in grid {
      while next < base_axis.length() && base_axis[next].0 <= x {
        let (point, neighbor) = base_axis[next]
        if axis.is_empty() || point > axis[axis.length() - 1] {
          axis.push(point)
          if indexed {
            indices.push(
              if !neighbor {
                -1
              } else if point == x {
                i
              } else {
                -2
              },
            )
          }
        }
        next += 1
      }
      if axis.is_empty() || x > axis[axis.length() - 1] {
        axis.push(x)
        if indexed {
          indices.push(i)
        }
      }
    }
    let aggregate_grades = Array::make(axis.length(), 0.0)
    // Only a non-saturating, multi-rule probability union needs sampled
    // maximization. Keep its complement to distinguish rounded unit grades.
    let sampled_union = defuzzification is MeanOfMaximum &&
      aggregation is ProbabilisticAggregation &&
      peaks.length() > 1 &&
      !peaks.iter().any(p => p.rank.n == p.rank.d && p.log_loss.is_inf())
    let samples = Array()
    // S(a,b) = 1 - (1-a)(1-b) is associative over reals but not in
    // floating point. Reduce each column in a canonical order, not rule
    // order: one rounding bit can otherwise pick a different winning peak.
    let column = Array()
    let losses = Array()
    let shortfalls = Array()
    let corrections = Array()
    let mass : MassSweep = {
      ranks: Array(),
      runs: if defuzzification is Bisector {
        Array::make(terms.length(), 0)
      } else {
        Array()
      },
      knots: Array(),
    }
    for point in 0..<axis.length() {
      let x = axis[point]
      let mut grade = 0.0
      let mut common = span_of(output.minimum, output.maximum)
      column.clear()
      losses.clear()
      shortfalls.clear()
      corrections.clear()
      mass.ranks.clear()
      let mut best = 0.0
      for term in terms {
        let implied = term.implied(x, implication, unit)
        if defuzzification is Bisector {
          // Compare on the unsnapped ramp: clipping a weaker term at its
          // own cut can otherwise lift it one bit above a covering ramp.
          let rank = if implication is MinimumImplication &&
            implied > 0.0 &&
            implied == term.firing {
            clipped_height(term.firing, term.set.membership(x), unit)
          } else {
            implied
          }
          mass.ranks.push(rank)
          best = or_max(best, rank)
        }
        if retain_trace {
          term.grades.push(implied * unit)
        }
        match aggregation {
          MaximumAggregation => grade = or_max(grade, implied)
          ProbabilisticAggregation =>
            if implied > 0.0 {
              column.push(implied)
              if sampled_union {
                // A common top maximizes all positive factors at once.
                // An empty intersection signals a potential interior peak.
                if term.top is Some(span) {
                  common = common.intersection(span)
                } else {
                  common = span_of(output.maximum, output.minimum)
                }
                let correction = if implication is MinimumImplication &&
                  term.plateau is Some((left, right)) &&
                  x >= left &&
                  x <= right {
                  term.firing_tail
                } else {
                  term.set.implied_tail(
                    x,
                    term.firing,
                    term.firing_tail,
                    implication,
                    implied,
                  )
                }
                corrections.push((implied, correction))
                let single_loss = if implied == term.firing {
                  let shape_loss = if implication is ProductImplication ||
                    implied == 1.0 {
                    term.set.log_complement(x)
                  } else {
                    -1.0 / 0.0
                  }
                  implied_loss(term.firing_loss, shape_loss, implication)
                } else if implication is ProductImplication {
                  term.firing_loss
                } else {
                  -1.0 / 0.0
                }
                if implied < 1.0 && !single_loss.is_inf() {
                  // Relative correction to the complement (1-g):
                  // a rounded-up contribution g actually loses g*exp(loss).
                  shortfalls.push(
                    @math.ln(implied) + single_loss - @math.ln_1p(-implied),
                  )
                }
                losses.push(
                  if implied == 1.0 {
                    single_loss
                  } else {
                    @math.ln_1p(-implied)
                  },
                )
              }
            }
        }
      }
      if aggregation is ProbabilisticAggregation {
        if column.length() > 2 {
          column.sort()
        }
        for g in column {
          grade = or_probabilistic(grade, g)
        }
        if sampled_union {
          samples.push(
            union_sample(column, losses, shortfalls, common, corrections),
          )
        }
      }
      aggregate_grades[point] = grade
      if defuzzification is Bisector {
        mass.advance(
          terms, axis, aggregate_grades, point, best, column, implication, tiny,
          aggregation, unit,
        )
      }
    }
    if indexed && defuzzification is Bisector {
      // Vertical edges already have independent left and right limits.
      // Their synthetic exterior points belong in the trace, not in the
      // quadrature of overlapping curves. A real grid or shape point at
      // the same coordinate was retained by the merge above.
      for i, index in indices {
        if index == -2 {
          mass.knots[i] = { ..mass.knots[i], skip: true, }
        }
      }
    }
    let crisp_value = match
      controller_value(
        axis,
        aggregate_grades,
        defuzzification,
        peaks,
        samples,
        mass.knots,
        if tiny || (!(defuzzification is Bisector) && !sampled_union) {
          None
        } else {
          Some({
            terms,
            implication,
            aggregation,
            indices,
            segments: resolution - 1,
          })
        },
      ) {
      Err(ZeroArea) => return Err(NoMembershipArea)
      Err(GradeOutOfRange) => return Err(ValueOutsideUnitInterval)
      Err(_) => return Err(InvalidResolution)
      Ok(value) => value
    }
    if retain_trace && tiny {
      for i in 0..<aggregate_grades.length() {
        aggregate_grades[i] = aggregate_grades[i] * unit
      }
    }
    // Normal inference retains only crisp values, not every output curve.
    outputs.push({
      output_name: output.name,
      axis: if retain_trace {
        axis
      } else {
        []
      },
      aggregate_grades: if retain_trace {
        aggregate_grades
      } else {
        []
      },
      crisp_value,
    })
  }
  Ok({ outputs, contributions, })
}

///|
fn smooth_knots(
  shape : MembershipShape,
  center : Double,
  origins : Map[Int64, Ratio]?,
) -> Array[Double] {
  // Do not connect a nonzero tail to a distant domain endpoint: even
  // a grade near 1e-14 can dominate a first moment across a wide gap.
  // Walk to the rounded asymptotes; bound the number of extra knots.
  let points = [center]
  let step = match shape {
    Gaussian(_, sigma) => sigma
    Sigmoid(slope, _) => 1.0 / slope.abs()
    _ => 0.0
  }
  if center + step == center || center - step == center {
    points.push(exterior_neighbor(center, false))
    points.push(exterior_neighbor(center, true))
  }
  // Round each generated landmark only once. A rounded product then
  // a rounded translation can split the heights of mirrored samples.
  let ticks = decimal_ticks(center, step, 1.0)
  let mut i = 1
  while i <= 1024 {
    if ticks is Some((c, d, _, scale)) &&
      c.abs() + d * i.to_double() <= 4503599627370496.0 {
      points.push((c - d * i.to_double()) / scale)
      points.push((c + d * i.to_double()) / scale)
    } else {
      let distance = step * i.to_double()
      points.push(center - distance)
      points.push(center + distance)
    }
    // Replaying the same generator in a low valley recovers the
    // ideal location even when e.g. 1/slope is a recurring decimal.
    if origins is Some(table) {
      let stride = match shape {
        Sigmoid(k, _) => {
          let slope = coordinate_ratio(k.abs())
          ratio(slope.d, slope.n)
        }
        _ => coordinate_ratio(step)
      }
      let base = coordinate_ratio(center)
      let dx = stride * rational(i.to_double())
      for side in 0..<2 {
        let x = points[points.length() - 2 + side]
        if !finite(x) || x == center {
          continue
        }
        let at = if side == 0 { base - dx } else { base + dx }
        let key = x.reinterpret_as_int64()
        table[key] = if table.get(key) is Some(old) &&
          (old.n != at.n || old.d != at.d) {
          coordinate_ratio(x)
        } else {
          at
        }
      }
    }
    if i >= 40 && shape is Gaussian(_, _) {
      break
    }
    i = if i < 8 { i + 1 } else { i * 2 }
  }
  points
}

///|
// Include intrinsic support/peak/plateau landmarks of active consequents. The
// requested uniform base grid remains intact; inactive rules cannot refine it.
fn add_shape_knots(
  axis : Array[(Double, Bool)],
  shape : MembershipShape,
  minimum : Double,
  maximum : Double,
) -> Unit {
  let knots = match shape {
    Triangle(a, b, c) => polygon_knots(a, b, b, c)
    Trapezoid(a, b, c, d) => polygon_knots(a, b, c, d)
    Singleton(x) => polygon_knots(x, x, x, x)
    Gaussian(center, _) | Sigmoid(_, center) =>
      smooth_knots(shape, center, None)
    LeftShoulder(a, b) | RightShoulder(a, b) => [a, b]
  }
  let polygon = shape is Triangle(_, _, _) || shape is Trapezoid(_, _, _, _)
  for i, x in knots {
    if finite(x) && x >= minimum && x <= maximum {
      axis.push((x, polygon && i >= 4))
    }
  }
}

///|
// On a strictly monotone branch the constrained maximum is attained at
// just one endpoint. A cap equal to that forward value changes nothing;
// inverting the rounded grade would manufacture a tiny plateau instead.
fn FuzzySet::outer_top(self : FuzzySet, lo : Double, hi : Double) -> Double? {
  match self.shape {
    Sigmoid(k, _) => Some(if k > 0.0 { hi } else { lo })
    Gaussian(c, _) if c <= lo => Some(lo)
    Gaussian(c, _) if c >= hi => Some(hi)
    _ => None
  }
}

///|
// A minimum cap strictly below one may round to one. Compute the narrow
// plateau from its log deficit rather than treating it as an exact unit cut.
fn gaussian_cut_radius(spread : Double, loss : Double) -> Double {
  if loss < -37.0 {
    spread * (@math.exp(0.5 * loss) * 1.4142135623730951)
  } else {
    spread * @math.pow(-2.0 * @math.ln_1p(-@math.exp(loss)), 0.5)
  }
}

///|
fn near_unit_cut(
  set : FuzzySet,
  output : LinguisticVariable,
  loss : Double,
  visible : Bool,
) -> (Double, Double)? {
  let min = output.minimum
  let max = output.maximum
  if set.outer_top(min, max) is Some(edge) {
    let edge_loss = if visible {
      @math.ln(set.complement(edge))
    } else {
      set.log_complement(edge)
    }
    if loss <= edge_loss {
      return None
    }
  }
  let delta = @math.exp(loss)
  let (lo, hi) = match set.shape {
    Sigmoid(slope, center) => {
      let logit = @math.ln_1p(-delta) - loss
      let offset = logit / slope
      let crossing = if finite(offset) {
        center + offset
      } else {
        (center * 0.5 + logit * 0.5 / slope) * 2.0
      }
      if slope > 0.0 {
        (crossing, max)
      } else {
        (min, crossing)
      }
    }
    Gaussian(center, spread) => {
      let radius = gaussian_cut_radius(spread, loss)
      (center - radius, center + radius)
    }
    Triangle(a, b, c) => (b - (b - a) * delta, b + (c - b) * delta)
    Trapezoid(a, b, c, d) => (b - (b - a) * delta, c + (d - c) * delta)
    LeftShoulder(a, b) => (min, a + (b - a) * delta)
    RightShoulder(a, b) => (b - (b - a) * delta, max)
    Singleton(x) => (x, x)
  }
  if lo > max || hi < min {
    None
  } else {
    Some((or_max(lo, min), and_min(hi, max)))
  }
}

///|
// If the top of a linear shape is outside the domain, its constrained
// maximum is at one endpoint. Compare the cap before rounding a crossing:
// a point just outside the domain can round onto the endpoint and must
// not change either its rank or the area of the adjacent segment.
fn FuzzySet::cap_outside(
  self : FuzzySet,
  output : LinguisticVariable,
  level : Double,
  exact : Ratio?,
) -> Bool {
  let lo = output.minimum
  let hi = output.maximum
  let edge = match self.shape {
    Triangle(_, b, _) | Trapezoid(_, b, _, _) | RightShoulder(_, b) if b > hi =>
      hi
    Triangle(_, c, _) | Trapezoid(_, _, c, _) | LeftShoulder(c, _) if c < lo =>
      lo
    _ => return false
  }
  let cap = match exact {
    Some(h) => h
    None => rational(level)
  }
  cap.larger(self.linear_grade(edge, coordinate_ratio(edge)))
}

///|
// The closed cut describes where a rule reaches its firing strength.
// Product implication scales the natural top instead of clipping it.
fn maximum_interval(
  set : FuzzySet,
  output : LinguisticVariable,
  firing : Double,
  implication : Implication,
  strategy : Defuzzification,
  exact_firing : Ratio?,
) -> (Double, Double)? {
  let linear = match set.shape {
    Triangle(_, _, _)
    | Trapezoid(_, _, _, _)
    | LeftShoulder(_, _)
    | RightShoulder(_, _) => true
    _ => false
  }
  let linear_cut = strategy is Bisector &&
    implication is MinimumImplication &&
    firing < 1.0 &&
    linear
  if (strategy is MeanOfMaximum || linear_cut) && firing > 0.0 {
    let level = if implication is MinimumImplication { firing } else { 1.0 }
    if linear && level < 1.0 {
      let h = match exact_firing {
        Some(f) => f
        None => rational(level)
      }
      let (lo, hi) = match set.shape {
        Triangle(a, b, c) => (linear_contact(a, b, h), linear_contact(c, b, h))
        Trapezoid(a, b, c, d) =>
          (linear_contact(a, b, h), linear_contact(d, c, h))
        LeftShoulder(a, b) => (output.minimum, linear_contact(b, a, h))
        RightShoulder(a, b) => (linear_contact(a, b, h), output.maximum)
        _ => return None
      }
      let a = or_max(lo, output.minimum)
      let b = and_min(hi, output.maximum)
      return if a <= b { Some((a, b)) } else { None }
    }
    if level < 1.0 &&
      set.outer_top(output.minimum, output.maximum) is Some(edge) &&
      level >= set.membership(edge) {
      return None
    }
    match set.cut(level, output.minimum, output.maximum, true) {
      Ok(interval) => interval
      Err(_) => None
    }
  } else {
    None
  }
}

///|
// Closed maximum interval. Keep the small remainders of both endpoints:
// translating a narrow nonzero plateau can round both to the same Double.
priv struct PeakSpan {
  lo : Double
  hi : Double
  // All endpoints use the same coordinate basis, even across different
  // rules. Keep their fractional offsets through intersection and union.
  left : Ratio
  right : Ratio
}

///|
let zero_offset : Ratio = { n: 0N, d: 1N, }

///|
fn span_of(lo : Double, hi : Double) -> PeakSpan {
  { lo, hi, left: zero_offset, right: zero_offset, }
}

///|
// Measure from the constrained peak rather than subtracting two rounded
// inverse-function coordinates. The logit difference is a sum of log1p
// terms. For a Gaussian, rationalize the difference of the two radii.
fn FuzzySet::endpoint_cut(
  self : FuzzySet,
  output : LinguisticVariable,
  edge : Double,
  level : Double,
  exact : Ratio?,
  expansion : ExpGrade?,
) -> PeakSpan? {
  let cap = match exact {
    Some(c) => c
    None => rational(level)
  }
  // At half-height the sigmoid cut is the declared center. Solving for
  // a width from the endpoint would manufacture a second, nearby knot.
  if self.shape is Sigmoid(slope, center) &&
    cap.n * 2N == cap.d &&
    center >= output.minimum &&
    center <= output.maximum {
    return Some(
      if slope > 0.0 {
        span_of(center, output.maximum)
      } else {
        span_of(output.minimum, center)
      },
    )
  }
  // A sigmoid cap may itself be one of the generated steps. Recover the
  // shared coordinate before a rounded logit creates a second knot on
  // only one side. Rounding proposes an exponent; symbolic cancellation
  // must prove the identity, so an adjacent weight is never snapped.
  if self.shape is Sigmoid(k, c) &&
    expansion is Some(firing) &&
    level > 0.0 &&
    level < 1.0 {
    let z = rational(@math.round(sigmoid_logit(level)))
    let slope = coordinate_ratio(k)
    let pos = coordinate_ratio(c) + z * ratio(slope.d, slope.n)
    if !coordinate_ratio(output.minimum).larger(pos) &&
      !pos.larger(coordinate_ratio(output.maximum)) &&
      self.peak_expression(pos) is Some(expr) &&
      expr.difference(firing) is Some(delta) &&
      delta.top.terms.is_empty() {
      // Reuse the generator's displayed label too. Two adjacent Double
      // labels for this same position would count one maximum twice.
      let origins : Map[Int64, Ratio] = Map([])
      let mut x = pos.approx()
      for label in smooth_knots(self.shape, c, Some(origins)) {
        if origins.get(label.reinterpret_as_int64()) is Some(q) &&
          q.n == pos.n &&
          q.d == pos.d &&
          label >= output.minimum &&
          label <= output.maximum {
          x = label
          break
        }
      }
      let offset = pos - coordinate_ratio(x)
      return Some(
        if k > 0.0 {
          { lo: x, hi: output.maximum, left: offset, right: zero_offset, }
        } else {
          { lo: output.minimum, hi: x, left: zero_offset, right: offset, }
        },
      )
    }
  }
  let at = coordinate_ratio(edge)
  let peak = self.peak_grade(edge, at, extended=true)
  guard cap.n > 0N else { return None }
  // Comparing separately rounded evaluations of identical expressions can
  // manufacture a narrow plateau, excluding every other isolated maximum.
  let diff = if expansion is Some(firing) &&
    self.peak_expression(at) is Some(shape) &&
    shape.difference(firing) is Some(delta) &&
    delta.residual() is Some(gap) {
    gap
  } else {
    peak - cap
  }
  if diff.n == 0N && cap.n < cap.d {
    return Some(span_of(edge, edge))
  }
  guard diff.n > 0N else { return None }
  let change = @math.ln_1p((diff * ratio(cap.d, cap.n)).approx())
  let width = match self.shape {
    Sigmoid(k, _) => {
      guard peak.n < peak.d else { return None }
      let relative = diff * ratio(peak.d, peak.d - peak.n)
      (change + @math.ln_1p(relative.approx())) / k.abs()
    }
    Gaussian(center, spread) => {
      let z = gaussian_z(edge, center, spread).abs()
      let delta = 2.0 * change
      spread * (delta / (@math.pow(z * z + delta, 0.5) + z))
    }
    _ => return None
  }
  guard finite(width) && width > 0.0 else { return None }
  let lo = output.minimum
  let hi = output.maximum
  if width >= hi - lo {
    return Some(span_of(lo, hi))
  }
  if edge == lo {
    let end = lo + width
    let right = coordinate_ratio(lo) + rational(width) - coordinate_ratio(end)
    Some({ lo, hi: end, left: zero_offset, right, })
  } else {
    let start = hi - width
    let left = coordinate_ratio(hi) - rational(width) - coordinate_ratio(start)
    Some({ lo: start, hi, left, right: zero_offset, })
  }
}

///|
fn PeakSpan::intersection(self : PeakSpan, p : PeakSpan) -> PeakSpan {
  let left = if self.lo == p.lo {
    if self.left.larger(p.left) {
      self.left
    } else {
      p.left
    }
  } else if self.lo > p.lo {
    self.left
  } else {
    p.left
  }
  let right = if self.hi == p.hi {
    if self.right.larger(p.right) {
      p.right
    } else {
      self.right
    }
  } else if self.hi < p.hi {
    self.right
  } else {
    p.right
  }
  { lo: or_max(self.lo, p.lo), hi: and_min(self.hi, p.hi), left, right, }
}

///|
// The same vertex may bound two distinct rules, or both ends of one
// microscopic plateau. Compute its correction before any conversion to
// Double. A shared decimal-to-binary offset must not change the width.
fn peak_span(
  set : FuzzySet,
  output : LinguisticVariable,
  h : Double,
  loss : Double,
  exact_firing : Ratio?,
  lo : Double,
  hi : Double,
) -> PeakSpan {
  if h == 1.0 && loss.is_inf() {
    return span_of(lo, hi)
  }
  let delta = if h == 1.0 { @math.exp(loss) } else { 1.0 - h }
  // A true 1/3 cut at a vertex must not gain a tiny width from 1/3's
  // representation. A real nonzero sub-ulp width must still count.
  let offset = (zero, top, x) => {
    let cap = match exact_firing {
      Some(f) => f
      None if h == 1.0 => rational(1.0) - rational(delta)
      None => rational(h)
    }
    let base = coordinate_ratio(zero)
    base + (coordinate_ratio(top) - base) * cap - coordinate_ratio(x)
  }
  let shift_at = (center, shift, x) => {
    if finite(shift) {
      coordinate_ratio(center) + rational(shift) - coordinate_ratio(x)
    } else {
      zero_offset
    }
  }
  let (left, right) = match set.shape {
    Triangle(a, b, d) => (offset(a, b, lo), offset(d, b, hi))
    Trapezoid(a, b, c, d) => (offset(a, b, lo), offset(d, c, hi))
    LeftShoulder(a, b) => (zero_offset, offset(b, a, hi))
    RightShoulder(a, b) => (offset(a, b, lo), zero_offset)
    Gaussian(center, spread) => {
      let radius = if h == 1.0 {
        gaussian_cut_radius(spread, loss)
      } else {
        spread * @math.pow(-2.0 * @math.ln(h), 0.5)
      }
      (shift_at(center, -radius, lo), shift_at(center, radius, hi))
    }
    Sigmoid(slope, center) => {
      let logit = if h == 1.0 {
        @math.ln_1p(-delta) - loss
      } else {
        sigmoid_logit(h)
      }
      let shift = logit / slope
      if slope > 0.0 {
        (shift_at(center, shift, lo), zero_offset)
      } else {
        (zero_offset, shift_at(center, shift, hi))
      }
    }
    Singleton(_) => (zero_offset, zero_offset)
  }
  let left = if (lo == output.minimum && left.n < 0N) ||
    (lo == output.maximum && left.n > 0N) {
    zero_offset
  } else {
    left
  }
  let right = if (hi == output.maximum && right.n > 0N) ||
    (hi == output.minimum && right.n < 0N) {
    zero_offset
  } else {
    right
  }
  { lo, hi, left, right, }
}

///|
// The seven built-in shapes are unimodal. A rule maximizes on its clipped
// plateau, its natural top, or the domain endpoint nearest that top. Adjacent
// equally rounded samples alone cannot prove an interval is flat.
priv struct PeakRegion {
  height : Double
  rank : Ratio
  expansion : ExpGrade?
  log_loss : Double
  span : PeakSpan
}

///|
// A log complement of -infinity means exact saturation. Work on both
// sides of the sigmoid without forming exp(large) or subtracting from one.
fn log_logistic(z : Double) -> Double {
  if z >= 0.0 {
    -@math.ln_1p(@math.exp(-z))
  } else {
    z - @math.ln_1p(@math.exp(z))
  }
}

///|
fn FuzzySet::log_membership(self : FuzzySet, x : Double) -> Double {
  match self.shape {
    Sigmoid(slope, center) => log_logistic(sigmoid_z(x, center, slope))
    Gaussian(center, spread) => gaussian_power(x, center, spread).0
    _ => @math.ln(self.membership(x))
  }
}

///|
// If a and b are log deficits, log(1-AB) = log(exp(a)+(1-exp(a))*exp(b)).
fn product_loss(a : Double, b : Double) -> Double {
  let hi = or_max(a, b)
  let lo = and_min(a, b)
  if lo.is_inf() {
    hi
  } else {
    hi + @math.ln_1p(-@math.expm1(hi) * @math.exp(lo - hi))
  }
}

///|
fn implied_loss(a : Double, b : Double, implication : Implication) -> Double {
  match implication {
    MinimumImplication => or_max(a, b)
    ProductImplication => product_loss(a, b)
  }
}

///|
fn FuzzySet::log_complement(self : FuzzySet, x : Double) -> Double {
  match self.shape {
    Sigmoid(slope, center) => {
      let z = sigmoid_z(x, center, slope)
      log_logistic(-z)
    }
    _ => @math.ln(self.complement(x))
  }
}

///|
// Signed residual of a near-unit factor. An exact unit or a value
// rounded to one uses the separate logarithmic shortfall instead.
fn FuzzySet::implied_tail(
  self : FuzzySet,
  x : Double,
  firing : Double,
  firing_tail : Double,
  implication : Implication,
  height : Double,
) -> Double {
  if firing_tail == 0.0 &&
    !(self.shape is Sigmoid(_, _)) &&
    !(self.shape is Gaussian(_, _)) {
    return 0.0
  }
  let g = self.membership(x)
  let tail = if g < 1.0 && 1.0 - g < 1.0 / 1024.0 {
    1.0 - g - self.complement(x)
  } else {
    0.0
  }
  if implication is MinimumImplication {
    if g == firing {
      and_min(tail, firing_tail)
    } else if height == firing {
      firing_tail
    } else {
      tail
    }
  } else if firing_tail == 0.0 && tail == 0.0 {
    0.0
  } else {
    let p = firing * g
    p - height + (product_tail(firing, g, p) + g * firing_tail + firing * tail)
  }
}

///|
fn clipped_height(firing : Double, grade : Double, unit : Double) -> Double {
  if grade == 0.0 {
    0.0
  } else if unit == 0.0 {
    firing
  } else {
    and_min(firing, grade / unit)
  }
}

///|
fn consequent_peak(
  cut_level : Double,
  set : FuzzySet,
  output : LinguisticVariable,
  firing : Double,
  residue : Double,
  firing_loss : Double,
  exact_firing : Ratio?,
  implication : Implication,
  cut : (Double, Double)?,
  unit : Double,
  cut_loss : Double,
  firing_tail : Double,
  edge_cut : PeakSpan?,
  expansion : ExpGrade?,
) -> PeakRegion {
  // An attained height has zero deficit, i.e. log(0) = -infinity.
  let exact = -1.0 / 0.0
  if cut is Some((lo, hi)) {
    let span = if edge_cut is Some(actual) {
      actual
    } else if implication is MinimumImplication && unit == 1.0 {
      if !cut_loss.is_inf() {
        peak_span(set, output, 1.0, cut_loss, exact_firing, lo, hi)
      } else {
        peak_span(set, output, cut_level, firing_loss, exact_firing, lo, hi)
      }
    } else {
      span_of(lo, hi)
    }
    let rank = match exact_firing {
      Some(cap) => cap
      None => rational(firing)
    }
    return {
      height: rank.approx(),
      rank,
      expansion,
      log_loss: @math.ln(firing) + firing_loss,
      span,
    }
  }
  let x = match set.shape {
    Sigmoid(slope, _) =>
      if slope > 0.0 {
        output.maximum
      } else {
        output.minimum
      }
    LeftShoulder(_, _) => output.minimum
    RightShoulder(_, _) => output.maximum
    Triangle(_, c, _) | Trapezoid(_, c, _, _) | Gaussian(c, _) | Singleton(c) =>
      if c < output.minimum {
        output.minimum
      } else {
        output.maximum
      }
  }
  let grade = set.membership(x)
  let height = match implication {
    MinimumImplication => clipped_height(firing, grade, unit)
    ProductImplication =>
      product_height(firing, residue, set.grade_pair(x, false))
  }
  // A rounded 1 is not an attained 1 (e.g. a sigmoid tail). Compare
  // representable deficits before treating two such maxima as equal.
  let log_loss = if grade == 1.0 {
    // peak_grade already contains every normal complement. Only a
    // hidden deficit can still distinguish two equal rational ranks.
    let shape_loss = if unit == 1.0 && set.complement(x) >= min_normal {
      exact
    } else {
      set.log_complement(x)
    }
    @math.ln(firing) + implied_loss(firing_loss, shape_loss, implication)
  } else if implication is ProductImplication {
    @math.ln(height) + firing_loss
  } else {
    exact
  }
  // The same ramp can be a premise in one rule and a clipped output in
  // another. Rank both products before rounding either of their factors.
  if unit == 1.0 && grade > 0.0 {
    let cap = match exact_firing {
      Some(f) => f
      None => rational(firing)
    }
    let at = coordinate_ratio(x)
    let (rank, powers) = set.implied_peak(x, at, cap, expansion, implication)
    return {
      height: rank.approx(),
      rank,
      expansion: powers,
      log_loss,
      span: span_of(x, x),
    }
  }
  let tail = set.implied_tail(x, firing, firing_tail, implication, height)
  {
    height,
    rank: rational(height) + rational(tail),
    expansion: None,
    log_loss,
    span: span_of(x, x),
  }
}

///|
// Measure the union of the winning closed intervals, not the sum of their
// lengths. If they are all points, each distinct coordinate has one vote.
fn region_mean(regions : Array[PeakSpan]) -> Double {
  regions.sort_by((a, b) => {
    if a.lo == b.lo {
      if a.left.larger(b.left) {
        1
      } else if b.left.larger(a.left) {
        -1
      } else {
        0
      }
    } else {
      a.lo.compare(b.lo)
    }
  })
  let mut points = (0.0, 0.0)
  let mut span = 0.0
  let mut mean = 0.0
  let mut count = 0
  let mut i = 0
  while i < regions.length() {
    let first = regions[i]
    let start = first.lo
    let mut last = first
    i = i + 1
    while i < regions.length() {
      let next = regions[i]
      if next.lo > last.hi ||
        (next.lo == last.hi && next.left.larger(last.right)) {
        break
      }
      if next.hi > last.hi ||
        (next.hi == last.hi && next.right.larger(last.right)) {
        last = next
      }
      i = i + 1
    }
    let width = (coordinate_ratio(last.hi) -
    coordinate_ratio(start) +
    last.right -
    first.left).approx()
    if width > 0.0 {
      let mid = start + (first.left.approx() + 0.5 * width)
      if span == 0.0 {
        mean = mid
      } else {
        mean = mean + (mid - mean) * (width / (span + width))
      }
      span = span + width
    } else if span == 0.0 {
      count = count + 1
      points = compensated_add(points, start)
      mean = mean + (start - mean) / count.to_double()
    }
  }
  if span == 0.0 && count > 0 && finite(points.0 + points.1) {
    (points.0 + points.1) / count.to_double()
  } else {
    mean
  }
}

///|
// A sampled probability union may have no common top (lo > hi).
priv struct UnionSample {
  height : Double
  residue : Double
  log_loss : Double
  span : PeakSpan
  combined : Bool
}

///|
// S(u,g) = u*(1-g)+g. Retain product and sum remainders for both
// area and peak comparisons, independently of the public trace.
fn union_parts(column : Array[Double]) -> Array[Double] {
  let mut parts = Array()
  let mut next = Array()
  for g in column {
    next.clear()
    balance_add(next, g)
    for p in parts {
      balance_add(next, p)
      balance_product(next, -p, g)
    }
    let tmp = parts
    parts = next
    next = tmp
  }
  parts
}

///|
fn union_sample(
  column : Array[Double],
  losses : Array[Double],
  shortfalls : Array[Double],
  span : PeakSpan,
  corrections : Array[(Double, Double)],
) -> UnionSample {
  // Transport residuals through S(a,b) in canonical order. A covered
  // contribution must not bias a peak which it cannot change.
  let mut tail = 0.0
  if corrections.iter().any(c => c.1 != 0.0) {
    corrections.sort()
    let mut remaining = 1.0
    for c in corrections {
      tail = tail * (1.0 - c.0 - c.1) + remaining * c.1
      remaining *= 1.0 - c.0
    }
  }
  let parts = union_parts(column)
  if losses.length() > 2 {
    losses.sort()
  }
  let mut complement = 0.0
  for loss in losses {
    complement = complement + loss
  }
  let mut log_loss = -1.0 / 0.0
  if column.contains(1.0) {
    // At least one contribution rounded to one. Only log complements
    // distinguish a true unit value from a saturated sigmoid tail.
    log_loss = complement
  } else if !shortfalls.is_empty() {
    // Sum the small relative deficits in a canonical order. Multiplying
    // by the other complements transports each loss through the union.
    shortfalls.sort()
    for loss in shortfalls {
      log_loss = loss + @math.ln_1p(@math.exp(log_loss - loss))
    }
    log_loss = log_loss + complement
  }
  if !log_loss.is_inf() {
    balance_add(parts, -@math.exp(log_loss))
  }
  if tail != 0.0 {
    balance_add(parts, tail)
  }
  let mut height = 0.0
  for p in parts {
    height = height + p
  }
  balance_add(parts, -height)
  let mut residue = 0.0
  for p in parts {
    residue = residue + p
  }
  if height == 1.0 && residue == 0.0 {
    log_loss = complement
  }
  { height, residue, log_loss, span, combined: column.length() > 1, }
}

///|
fn UnionSample::compare_peak(self : UnionSample, other : UnionSample) -> Int32 {
  if self.height != other.height {
    self.height.compare(other.height)
  } else if self.residue != other.residue {
    self.residue.compare(other.residue)
  } else {
    other.log_loss.compare(self.log_loss)
  }
}

///|
fn controller_value(
  axis : Array[Double],
  grades : Array[Double],
  strategy : Defuzzification,
  peaks : Array[PeakRegion],
  samples : Array[UnionSample],
  mass_knots : Array[MassKnot],
  model : MassModel?,
) -> Result[Double, SampleError] {
  if !(strategy is MeanOfMaximum) {
    return sampled_value(axis, grades, strategy, mass_knots, model)
  }
  let regions = Array()
  let mut peak = 0.0
  let mut best_log_loss = 0.0
  // Overlap below both tops cannot affect their order. Compare those
  // peaks analytically, just as for a union with disjoint supports.
  let mut highest = 0.0
  for sample in samples {
    highest = or_max(highest, sample.height)
  }
  if !samples
    .iter()
    .any(s => s.combined && (s.height - highest).abs() <= highest * 1.0e-14) {
    // max_i f_i reaches its maximum on the union of all winning regions.
    // A probabilistic union reaches one exactly where some rule reaches one.
    let mut best_rank = rational(0.0)
    let mut best_power = None
    for p in peaks {
      let order = grade_order(p.rank, p.expansion, best_rank, best_power)
      if order > 0 || (order == 0 && p.log_loss < best_log_loss) {
        best_rank = p.rank
        best_power = p.expansion
        peak = p.height
        best_log_loss = p.log_loss
        regions.clear()
      }
      if order > 0 || (order == 0 && p.log_loss == best_log_loss) {
        regions.push(p.span)
      }
    }
  } else {
    // Overlapping non-unit probability terms can peak between rule tops.
    let mut best = samples[0]
    for i in 0..<grades.length() {
      let g = grades[i]
      if !finite(g) || g < 0.0 || g > 1.0 {
        return Err(GradeOutOfRange)
      }
      if samples[i].compare_peak(best) > 0 {
        best = samples[i]
      }
    }
    peak = best.height
    if peak == 0.0 {
      return Err(ZeroArea)
    }
    // Recheck competing columns with the same arithmetic on both sides of
    // the rule boundary. Closeness requests a comparison, never a tie.
    let winners = samples.map(s => s.compare_peak(best) == 0)
    if model is Some(m) {
      // Firing losses are not global: a zero term contributes nothing,
      // and minimum implication can hide a premise's entire shortfall.
      // Compare exact nominal heights with only the surviving deficit of
      // this column. Keep its log as a tiebreaker even below exp's range.
      let mut high = rational(0.0)
      let mut high_power = None
      let column = Array()
      let mut best_loss = rational(0.0)
      let selected : Array[Int32] = []
      let hidden = Array()
      let relative = Array()
      let mut best_relative = 0.0
      let landmarks = m.landmarks()
      for i, sample in samples {
        winners[i] = false
        if (sample.height - peak).abs() <= peak * 1.0e-14 {
          hidden.clear()
          relative.clear()
          column.clear()
          let h = m.height(
            axis[i],
            m.exact_x(axis, i, None, landmarks),
            None,
            hidden~,
            relative~,
            exact_terms=Some(column),
          )
          // Keep the log of unrepresentable factors separate from the
          // exact product of all the other complements. In particular,
          // log(1/2)+log(1/2) added to a large loss must not break a tie
          // with log(1/4) added to that same loss.
          let mut loss = rational(0.0)
          for q in hidden {
            loss = loss + rational(q)
          }
          relative.sort()
          let mut remainder = -1.0 / 0.0
          for q in relative {
            remainder = q + @math.ln_1p(@math.exp(remainder - q))
          }
          let order = if (loss.n == best_loss.n && loss.d == best_loss.d) ||
            h.n >= h.d ||
            high.n >= high.d {
            let cmp = grade_order(h, column.get(0), high, high_power)
            if cmp != 0 {
              cmp
            } else {
              best_relative.compare(remainder)
            }
          } else {
            // The log-only premises were rounded once after combining
            // their factors. Compare at that same precision on both sides.
            let left = loss + h.log_gap()
            let right = best_loss + high.log_gap()
            if right.approx() > left.approx() {
              1
            } else if left.approx() > right.approx() {
              -1
            } else {
              0
            }
          }
          if order > 0 {
            high = h
            high_power = column.get(0)
            best_loss = loss
            best_relative = remainder
            selected.clear()
          }
          if order >= 0 {
            selected.push(i)
          }
        }
      }
      for i in selected {
        winners[i] = true
      }
    }
    // Even several rules can share one true maximizer. A neighboring
    // sample rounded to the same height must not stretch it into a plateau.
    // Each left endpoint is already an axis knot; include it just once.
    for i, sample in samples {
      if winners[i] {
        if sample.span.lo > sample.span.hi ||
          (
            sample.span.lo == sample.span.hi &&
            sample.span.left.larger(sample.span.right)
          ) {
          // Competing non-coincident tops: use the sampled curve below.
          regions.clear()
          break
        }
        if axis[i] == sample.span.lo {
          regions.push(sample.span)
        }
      }
    }
    if regions.length() > 0 {
      return Ok(region_mean(regions))
    }
    let mut i = 0
    while i < grades.length() {
      if winners[i] {
        let start = axis[i]
        while i + 1 < grades.length() && winners[i + 1] {
          i = i + 1
        }
        regions.push(span_of(start, axis[i]))
      }
      i = i + 1
    }
  }
  if peak == 0.0 {
    Err(ZeroArea)
  } else {
    Ok(region_mean(regions))
  }
}

///|
// A vertical side jumps from zero to one. Keep the exterior zero one
// representable Double away, instead of spreading a ramp to the next grid point.
fn polygon_knots(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
) -> Array[Double] {
  let knots = [a, b, c, d]
  if a == b {
    knots.push(exterior_neighbor(a, false))
  }
  if c == d {
    knots.push(exterior_neighbor(d, true))
  }
  knots
}

///|
// IEEE-754 orders positive encodings by value, negative ones in reverse.
// Treat both signed zeros alike. add_shape_knots filters infinities and clips.
fn exterior_neighbor(x : Double, above : Bool) -> Double {
  if x == 0.0 {
    let smallest = 1L.reinterpret_as_double()
    return if above { smallest } else { -smallest }
  }
  let bits = x.reinterpret_as_int64()
  if (x > 0.0) == above {
    (bits + 1L).reinterpret_as_double()
  } else {
    (bits - 1L).reinterpret_as_double()
  }
}

///|
// Exact integer grid weights avoid rounding an intermediate step or span.
fn grid_position(
  minimum : Double,
  maximum : Double,
  i : Double,
  count : Double,
) -> Double {
  // Use the same decimal endpoint scale as ramp_pair before rounding a
  // generated coordinate. A binary midpoint can otherwise miss a singleton
  // or even break the equality of two opposing linear grades.
  let bound = or_max(minimum.abs(), maximum.abs())
  let mut d = 1.0
  while d <= 1.0e15 && bound * d <= 1.0e15 {
    let left = @math.round(minimum * d)
    let right = @math.round(maximum * d)
    if left / d == minimum && right / d == maximum {
      if count * d <= 4503599627370496.0 &&
        bound * d * count <= 4503599627370496.0 {
        return (left * (count - i) + right * i) / (d * count)
      }
      break
    }
    d *= 10.0
  }
  let scale = if bound > 1.0e285 { 1125899906842624.0 } else { 1.0 }
  let a = minimum / scale
  let b = maximum / scale
  let l = a * (count - i)
  let r = b * i
  let (high, low) = compensated_add((l, 0.0), r)
  let extra = (
      coordinate_tail(minimum) * (count - i) + coordinate_tail(maximum) * i
    ) /
    scale
  if extra != 0.0 && high.abs() <= (l.abs() + r.abs()) * 1.0e-8 {
    let u = ratio(
      BigInt::from_int64(i.to_int64()),
      BigInt::from_int64(count.to_int64()),
    )
    let base = coordinate_ratio(minimum)
    return (base + (coordinate_ratio(maximum) - base) * u).approx()
  }
  let residue = low +
    (product_tail(a, count - i, l) + product_tail(b, i, r)) +
    extra
  quotient_pair((high, residue), (count, 0.0)).0 * scale
}

///|
fn unit_position(lo : Double, hi : Double, u : Double) -> Double {
  let (i, n) = weight_fraction(u)
  if n > 1.0 {
    grid_position(lo, hi, i, n)
  } else {
    let base = coordinate_ratio(lo)
    (base + (coordinate_ratio(hi) - base) * rational(u)).approx()
  }
}

///|
// A uniform grid must include the exact requested endpoints and be representable
// as strictly increasing Doubles. Reject precision collapse before evaluation.
fn uniform_axis(
  minimum : Double,
  maximum : Double,
  resolution : Int32,
) -> Result[Array[Double], FuzzyError] {
  if !finite(minimum) ||
    !finite(maximum) ||
    !finite(maximum - minimum) ||
    minimum >= maximum {
    return Err(EmptyDomain)
  }
  if resolution < 2 {
    return Err(InvalidResolution)
  }
  let axis = Array()
  let count = (resolution - 1).to_double()
  // Interpolate from the requested endpoints. A pre-rounded step can
  // move a grid point off an exactly representable singleton.
  let mut index = 0
  while index < resolution {
    let x = if index == 0 {
      minimum
    } else if index == resolution - 1 {
      maximum
    } else {
      let i = index.to_double()
      grid_position(minimum, maximum, i, count)
    }
    if !finite(x) || x > maximum || (index > 0 && x <= axis[index - 1]) {
      return Err(InvalidResolution)
    }
    axis.push(x)
    index = index + 1
  }
  Ok(axis)
}

///|
// Keep the rounding residue when large terms cancel. Non-finite raw
// diagnostic results must not turn an inactive rule into a contribution.
fn compensated_add(sum : (Double, Double), term : Double) -> (Double, Double) {
  let (high, low) = sum
  let next = high + term
  if !finite(next) {
    return (next, 0.0)
  }
  let residual = if high.abs() >= term.abs() {
    high - next + term
  } else {
    term - next + high
  }
  (next, low + residual)
}

///|
// Use the original binary factors, without rounding the products first.
// Both the diagnostic dot product and a cancelled weighted mean need this.
fn exact_linear(
  bias : Double,
  coefficients : Array[Double],
  values : Array[Double],
) -> Ratio {
  let mut sum = rational(bias)
  for i, x in values {
    if coefficients[i] != 0.0 && x != 0.0 {
      sum = sum + rational(coefficients[i]) * rational(x)
    }
  }
  sum
}

///|
fn linear_value(
  bias : Double,
  coefficients : Array[Double],
  values : Array[Double],
) -> Double {
  let mut peak = bias.abs()
  let mut sum = (bias, 0.0)
  for i, x in values {
    let a = coefficients[i]
    if a == 0.0 || x == 0.0 {
      continue
    }
    let p = a * x
    // A common scale can erase an ordinary term if much larger products
    // cancel. Avoid overflow and underflow in the products themselves.
    if p.abs() > 1.0e290 || p.abs() < 1.0e-290 {
      return exact_linear(bias, coefficients, values).approx()
    }
    peak = or_max(peak, p.abs())
    sum = compensated_add(compensated_add(sum, p), product_tail(a, x, p))
  }
  let estimate = sum.0 + sum.1
  // The correction can itself suffer cancellation. Switch arithmetic,
  // rather than treating a near-zero residual as zero.
  if peak > 0.0 && (estimate.abs() <= peak / 65536.0 || !finite(estimate)) {
    exact_linear(bias, coefficients, values).approx()
  } else {
    estimate
  }
}

///|
// Only used when *all* firing strengths for an output are tiny. Scaling
// both factors before multiplying also preserves ratios below the lowest
// subnormal. The public diagnostic values stay in the original units.
fn relative_strength(a : RuleActivation, w : Double, tiny : Bool) -> Double {
  if tiny {
    a.antecedent_grade * 1.0e165 * (w * 1.0e165)
  } else {
    a.weighted_grade
  }
}

///|
// Keep an active term distinct from a rounded zero. Multiplying the
// consequent first can recover a perfectly representable contribution.
fn weighted_term(raw : Double, weight : Double, value : Double) -> Double {
  if raw == 0.0 || weight == 0.0 {
    return 0.0
  }
  let grade = raw * weight
  if grade < 1.0e-290 && value.abs() > 1.0 {
    raw * (weight * value)
  } else {
    grade * value
  }
}

///|
// A small result between opposite signs may consist entirely of the
// bits lost while multiplying, before compensated addition even starts.
// Replay only such outputs, in the original units, including both factors
// of the activation. The inputs and active consequents were checked above.
fn System::cancelled_average(
  self : System,
  output : String,
  values : Array[Double],
  activations : Array[RuleActivation],
) -> Double {
  let mut sum = rational(0.0)
  let mut total = rational(0.0)
  for i, r in self.rules {
    let grade = activations[i].antecedent_grade
    if grade == 0.0 || r.weight == 0.0 {
      continue
    }
    let value = match r.consequent {
      SugenoConstant(name, c) if name == output => rational(c)
      SugenoLinear(name, b, coefficients) if name == output =>
        exact_linear(b, coefficients, values)
      _ => continue
    }
    // A rounded 1/3 times 3/4 is not exactly 1/4. Recover the grade
    // before weighting it, using the same premise algebra as Mamdani.
    // If reconstruction exceeds its budget, prefer the displayed product
    // unless it underflowed, in which case both factors are still needed.
    let strength = match self.reconstructed_firing(r, values, extended=true) {
      Some(h) if h.n > 0N => h
      _ if activations[i].weighted_grade > 0.0 =>
        rational(activations[i].weighted_grade)
      _ => rational(grade) * rational(r.weight)
    }
    total = total + strength
    sum = sum + strength * value
  }
  (sum * ratio(total.d, total.n)).approx()
}

///|
/// Evaluate a first-order Sugeno system with weighted-average aggregation.
pub fn System::infer_sugeno(
  self : System,
  values : Array[Double],
) -> Result[Array[Double], FuzzyError] {
  let activations = match self.activations(values) {
    Err(error) => return Err(error)
    Ok(rows) => rows
  }
  let result = Array()
  for output in self.outputs {
    let mut peak = 0.0
    for i, r in self.rules {
      match r.consequent {
        SugenoConstant(name, _) | SugenoLinear(name, _, _) if name ==
          output.name => peak = or_max(peak, activations[i].weighted_grade)
        _ => ()
      }
    }
    let tiny = peak < 1.0e-290
    if tiny {
      peak = 0.0
      for i, r in self.rules {
        match r.consequent {
          SugenoConstant(name, _) | SugenoLinear(name, _, _) if name ==
            output.name =>
            peak = or_max(
              peak,
              relative_strength(activations[i], r.weight, true),
            )
          _ => ()
        }
      }
    }
    if peak == 0.0 {
      return Err(NoFiredRule(output.name))
    }
    let scale = if tiny || peak < 1.0e-100 { peak } else { 1.0 }
    let mut numerator = (0.0, 0.0)
    let mut large = (0.0, 0.0)
    let mut denominator = (0.0, 0.0)
    let mut lower = 1.7976931348623157e308
    let mut upper = -1.7976931348623157e308
    // Accumulate in two power-of-two units. Converting the entire sum to
    // the larger unit too early loses tiny terms even if large ones cancel.
    let small_unit = 7.458340731200207e-155
    let large_unit = 4294967296.0
    for i, r in self.rules {
      // Filter outputs before applying an output-specific scale.
      match r.consequent {
        SugenoConstant(name, _) | SugenoLinear(name, _, _) if name ==
          output.name => ()
        _ => continue
      }
      let weight = relative_strength(activations[i], r.weight, tiny) / scale
      if activations[i].antecedent_grade == 0.0 || r.weight == 0.0 {
        continue
      }
      let value = match r.consequent {
        SugenoConstant(name, constant) if name == output.name => constant
        SugenoLinear(name, bias, coefficients) if name == output.name => {
          if coefficients.length() != values.length() {
            return Err(CoefficientCount(output.name))
          }
          linear_value(bias, coefficients, values)
        }
        _ => continue
      }
      if !finite(value) {
        return Err(ValueOutsideDomain(output.name))
      }
      lower = and_min(lower, value)
      upper = or_max(upper, value)
      let big = value.abs() > 1.0e140
      let unit = if big { large_unit } else { small_unit }
      let term = if !tiny && activations[i].weighted_grade < 1.0e-290 {
        weighted_term(activations[i].antecedent_grade, r.weight, value / unit) /
        scale
      } else {
        weight * (value / unit)
      }
      if big {
        large = compensated_add(large, term)
      } else {
        numerator = compensated_add(numerator, term)
      }
      denominator = compensated_add(denominator, weight)
    }
    let factor = large_unit / small_unit
    let total = denominator.0 + denominator.1
    // Choose the unit for the quotient too. Even a small numerator can
    // become large when the fired rules carry very little total weight.
    let (sum, unit) = if large.0.abs() < 1.0e130 &&
      large.1.abs() < 1.0e130 &&
      (large.0 + large.1).abs() < 1.0e130 * total {
      let high = compensated_add(numerator, large.0 * factor)
      (compensated_add(high, large.1 * factor), small_unit)
    } else {
      let high = compensated_add(large, numerator.0 / factor)
      (compensated_add(high, numerator.1 / factor), large_unit)
    }
    let estimate = (sum.0 + sum.1) / total * unit
    // The threshold selects the arithmetic, not whether the result is zero.
    let mean = if lower < 0.0 &&
      upper > 0.0 &&
      estimate.abs() <= or_max(-lower, upper) / 65536.0 {
      self.cancelled_average(output.name, values, activations)
    } else {
      estimate
    }
    // A positive weighted average is bounded by the active values, not by
    // the declared output domain. At MAX_VALUE one rounding step can turn
    // that bound into infinity. Non-finite consequents were rejected above.
    if mean < lower {
      result.push(lower)
    } else if mean > upper {
      result.push(upper)
    } else if !finite(mean) {
      return Err(ValueOutsideDomain(output.name))
    } else {
      result.push(mean)
    }
  }
  Ok(result)
}

///|
/// Build an atomic antecedent, matching a named set on a named input.
pub fn is_set(variable_name : String, set_name : String) -> Antecedent {
  Is(variable_name, set_name)
}

///|
/// Build a conjunction of two fuzzy propositions.
pub fn both(left : Antecedent, right : Antecedent) -> Antecedent {
  And(left, right)
}

///|
/// Build a disjunction of two fuzzy propositions.
pub fn either(left : Antecedent, right : Antecedent) -> Antecedent {
  Or(left, right)
}

///|
/// Negate a fuzzy proposition using the standard complement.
pub fn negate(value : Antecedent) -> Antecedent {
  Not(value)
}

///|
/// Construct a Mamdani fuzzy-set consequent.
pub fn mamdani(output_name : String, set_name : String) -> Consequent {
  Mamdani(output_name, set_name)
}

///|
/// Construct a zero-order Sugeno constant consequent.
pub fn sugeno_constant(output_name : String, value : Double) -> Consequent {
  SugenoConstant(output_name, value)
}

///|
/// Construct a first-order Sugeno linear consequent.
pub fn sugeno_linear(
  output_name : String,
  bias : Double,
  coefficients : Array[Double],
) -> Consequent {
  SugenoLinear(output_name, bias, coefficients.copy())
}

///|
/// Select minimum-AND with maximum-OR.
pub fn min_max_connective() -> Connective {
  Minimum
}

///|
/// Select product-AND with probabilistic-sum OR.
pub fn product_probabilistic_connective() -> Connective {
  Product
}

///|
/// Select maximum for both AND and OR. This is a nonstandard connective,
/// not a t-norm: use it only when the model intentionally wants max-max.
pub fn max_connective() -> Connective {
  Maximum
}

///|
/// Alias for product-AND with probabilistic-sum OR.
pub fn probabilistic_connective() -> Connective {
  Product
}

///|
/// Create a symmetric Gaussian set with a positive standard-deviation scale.
pub fn gaussian(
  name : String,
  center : Double,
  spread : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(center) || !finite(spread) || spread <= 0.0 {
    return Err(InvalidShape)
  }
  Ok({ name, shape: Gaussian(center, spread), })
}

///|
/// Create a logistic S-curve. Positive slope is increasing; negative slope is decreasing.
pub fn sigmoid(
  name : String,
  slope : Double,
  center : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(center) || !finite(slope) || slope == 0.0 {
    return Err(InvalidShape)
  }
  Ok({ name, shape: Sigmoid(slope, center), })
}

///|
/// Create a left-shoulder set that remains fully active below its domain.
pub fn left_shoulder(
  name : String,
  plateau_end : Double,
  zero_start : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(plateau_end) ||
    !finite(zero_start) ||
    !finite(zero_start - plateau_end) ||
    plateau_end >= zero_start {
    return Err(InvalidShape)
  }
  Ok({ name, shape: LeftShoulder(plateau_end, zero_start), })
}

///|
/// Create a right-shoulder set that remains fully active above its domain.
pub fn right_shoulder(
  name : String,
  zero_end : Double,
  plateau_start : Double,
) -> Result[FuzzySet, FuzzyError] {
  if name == "" {
    return Err(EmptyName)
  }
  if !finite(zero_end) ||
    !finite(plateau_start) ||
    !finite(plateau_start - zero_end) ||
    zero_end >= plateau_start {
    return Err(InvalidShape)
  }
  Ok({ name, shape: RightShoulder(zero_end, plateau_start), })
}

///|
/// Fuzzify one crisp value into a vector ordered like the variable's set list.
pub fn LinguisticVariable::fuzzify(
  self : LinguisticVariable,
  value : Double,
) -> Array[Double] {
  let grades = Array()
  for set in self.sets {
    grades.push(set.membership(value))
  }
  grades
}

///|
/// Find the strongest linguistic labels for an input value, preserving ties.
pub fn LinguisticVariable::maximizers(
  self : LinguisticVariable,
  value : Double,
) -> Array[String] {
  self.strongest_labels(value, self.fuzzify(value))
}

///|
// Use the same comparison for label queries and classification. A rounded
// sigmoid tail need not equal a true plateau, or another rounded tail.
fn LinguisticVariable::strongest_labels(
  self : LinguisticVariable,
  value : Double,
  grades : Array[Double],
) -> Array[String] {
  let mut best = -1.0
  let mut best_loss = 0.0
  let labels = Array()
  for i in 0..<grades.length() {
    let grade = grades[i]
    let loss = if grade == 1.0 {
      self.sets[i].log_complement(value)
    } else {
      0.0
    }
    if grade > best || (grade == best && loss < best_loss) {
      best = grade
      best_loss = loss
      labels.clear()
    }
    if grade == best && loss == best_loss {
      labels.push(self.sets[i].name)
    }
  }
  labels
}

///|
/// Explain how strongly each rule fires for one ordered input vector.
pub struct RuleActivation {
  rule_index : Int32
  antecedent_grade : Double
  weighted_grade : Double
}

///|
/// Evaluate every rule antecedent and return its unweighted and weighted strength.
/// This is useful for debugging rule bases and explaining Mamdani or Sugeno results.
pub fn System::activations(
  self : System,
  values : Array[Double],
) -> Result[Array[RuleActivation], FuzzyError] {
  self.evaluate_rules(values, None)
}

///|
fn System::evaluate_rules(
  self : System,
  values : Array[Double],
  tails : Array[Double]?,
) -> Result[Array[RuleActivation], FuzzyError] {
  if values.length() != self.inputs.length() {
    return Err(InputCount(self.inputs.length(), values.length()))
  }
  match validate_finite_inputs(self.inputs, values) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let result = Array()
  let mut index = 0
  while index < self.rules.length() {
    let current_rule = self.rules[index]
    match
      evaluate_antecedent(
        current_rule.antecedent,
        self.inputs,
        values,
        self.connective,
        weight=current_rule.weight,
      ) {
      Err(error) => return Err(error)
      Ok(grade) => {
        if tails is Some(t) {
          t.push(grade.residue)
        }
        result.push({
          rule_index: index,
          antecedent_grade: grade.raw,
          weighted_grade: grade.weighted,
        })
      }
    }
    index = index + 1
  }
  Ok(result)
}

///|
/// Strategy for converting a sampled fuzzy output into one crisp value.
pub(all) enum Defuzzification {
  SampledCentroid
  Bisector
  MeanOfMaximum
}

///|
/// Errors specific to sampled-output defuzzification.
pub enum SampleError {
  SampleCountMismatch
  TooFewSamples
  NonIncreasingAxis
  GradeOutOfRange
  ZeroArea
}

///|
/// Defuzzify grades sampled at strictly increasing axis coordinates.
/// Centroid and bisector use trapezoidal segment areas; mean-of-maximum
/// averages coordinates that attain the maximum sampled grade.
pub fn defuzzify(
  axis : Array[Double],
  grades : Array[Double],
  strategy : Defuzzification,
) -> Result[Double, SampleError] {
  sampled_value(axis, grades, strategy, [], None)
}

///|
fn sampled_value(
  axis : Array[Double],
  grades : Array[Double],
  strategy : Defuzzification,
  mass_knots : Array[MassKnot],
  model : MassModel?,
) -> Result[Double, SampleError] {
  match validate_samples(axis, grades) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut maximum = 0.0
  for grade in grades {
    maximum = or_max(maximum, grade)
  }
  if maximum == 0.0 {
    return Err(ZeroArea)
  }
  // A common coordinate scale cancels in each method. Keep very small or
  // large first moments representable without changing the ordinary path.
  // Padded zero segments must not determine the scale of a local peak.
  let mut first = 0
  let mut last = axis.length() - 1
  while grades[first] == 0.0 && grades[first + 1] == 0.0 {
    first = first + 1
  }
  while grades[last] == 0.0 && grades[last - 1] == 0.0 {
    last = last - 1
  }
  let extent = or_max(axis[first].abs(), axis[last].abs())
  let scale = if extent < 1.0e-100 || extent > 1.0e100 { extent } else { 1.0 }

  match strategy {
    MeanOfMaximum => {
      let mut sum = (0.0, 0.0)
      let mut count = 0
      for j in first..<(last + 1) {
        if grades[j] == maximum {
          sum = compensated_add(sum, axis[j])
          count = count + 1
        }
      }
      if finite(sum.0 + sum.1) {
        return Ok((sum.0 + sum.1) / count.to_double())
      }
      sum = (0.0, 0.0)
      for j in first..<(last + 1) {
        if grades[j] == maximum {
          sum = compensated_add(sum, axis[j] / extent)
        }
      }
      Ok((sum.0 + sum.1) / count.to_double() * extent)
    }
    Bisector =>
      area_bisector(
        axis, grades, first, last, maximum, extent, mass_knots, model,
      )
    SampledCentroid => {
      // A positive common height factor does not change either abscissa.
      let grades = if maximum < 1.0e-100 {
        grades.map(g => g / maximum)
      } else {
        grades
      }
      let mut total_area = (0.0, 0.0)
      let mut moment = (0.0, 0.0)
      let mut j = first + 1
      while j <= last {
        let width = (axis[j] - axis[j - 1]) / scale
        let area = width * (grades[j - 1] + grades[j]) / 2.0
        total_area = compensated_add(total_area, area)
        if area > 0.0 {
          let center = axis[j - 1] / scale +
            width *
            (grades[j - 1] + 2.0 * grades[j]) /
            (3.0 * (grades[j - 1] + grades[j]))
          moment = compensated_add(moment, area * center)
        }
        j = j + 1
      }
      let total_area = total_area.0 + total_area.1
      if total_area == 0.0 {
        return Err(ZeroArea)
      }
      Ok((moment.0 + moment.1) / total_area * scale)
    }
  }
}

///|
// Keep the signed mass balance as a short floating-point expansion. Rounding
// a half-total alone can move a crossing to the other end of an empty gap.
fn balance_add(parts : Array[Double], value : Double) -> Unit {
  if value == 0.0 {
    return
  }
  let mut carry = value
  let mut used = 0
  for i in 0..<parts.length() {
    let (sum, residue) = compensated_add((carry, 0.0), parts[i])
    if residue != 0.0 {
      parts[used] = residue
      used = used + 1
    }
    carry = sum
  }
  while parts.length() > used {
    ignore(parts.pop())
  }
  if carry != 0.0 {
    parts.push(carry)
  }
}

///|
// Split the factors into high and low pieces so the rounding error of
// width * grade participates in the comparison too (Dekker's product).
fn balance_product(parts : Array[Double], x : Double, y : Double) -> Unit {
  if x == 0.0 || y == 0.0 {
    return
  }
  let p = x * y
  balance_add(parts, product_tail(x, y, p))
  balance_add(parts, p)
}

///|
fn split_high(x : Double) -> Double {
  let scale = if x.abs() > 1.0e299 { 4294967296.0 } else { 1.0 }
  let small = x / scale
  let s = small * 134217729.0
  let h = (s - (s - small)) * scale
  if finite(h) {
    h
  } else {
    x
  }
}

///|
fn product_tail(x : Double, y : Double, p : Double) -> Double {
  let a = split_high(x)
  let b = split_high(y)
  let low = (x - a) * (y - b) - (p - a * b - (x - a) * b - a * (y - b))
  if finite(low) {
    low
  } else {
    0.0
  }
}

///|
fn MassHeight::accumulate(
  self : MassHeight,
  parts : Array[Double],
  width : Double,
  factor : Double,
) -> Unit {
  if width == 0.0 {
    return
  }
  balance_product(parts, width, self.value * factor)
  if self.rest is Some(low) {
    for p in low {
      balance_product(parts, width, p * factor)
    }
  }
}

///|
// A linear ordinate such as 1/3 cannot be stored exactly in a Double or a
// finite binary expansion. Revisit only ambiguous gaps with rational heights.
// The floating-point fast path still locates the final sampled segment.
priv struct Ratio {
  n : BigInt
  d : BigInt
}

///|
fn ratio(n : BigInt, d : BigInt) -> Ratio {
  if n == 0N {
    return { n: 0N, d: 1N, }
  }
  let mut a = n.abs()
  let mut b = d.abs()
  while b != 0N {
    let r = a % b
    a = b
    b = r
  }
  let divisor = if d < 0N { -a } else { a }
  { n: n / divisor, d: d / divisor, }
}

///|
fn rational(x : Double) -> Ratio {
  if x == 0.0 {
    return { n: 0N, d: 1N, }
  }
  let bits = x.abs().reinterpret_as_int64()
  let exponent = (bits >> 52).to_int()
  let frac = bits & 0x000fffffffffffffL
  let significand = if exponent == 0 {
    frac
  } else {
    frac + 0x0010000000000000L
  }
  let shift = if exponent == 0 { -1074 } else { exponent - 1075 }
  let m = BigInt::from_int64(if x < 0.0 { -significand } else { significand })
  if shift >= 0 {
    { n: m << shift, d: 1N, }
  } else {
    ratio(m, 1N << -shift)
  }
}

///|
impl Add for Ratio with fn add(a, b) {
  if a.n == 0N {
    b
  } else if b.n == 0N {
    a
  } else {
    ratio(a.n * b.d + b.n * a.d, a.d * b.d)
  }
}

///|
impl Sub for Ratio with fn sub(a, b) {
  ratio(a.n * b.d - b.n * a.d, a.d * b.d)
}

///|
impl Mul for Ratio with fn mul(a, b) {
  ratio(a.n * b.n, a.d * b.d)
}

///|
fn Ratio::larger(self : Ratio, other : Ratio) -> Bool {
  self.n * other.d > other.n * self.d
}

///|
fn Ratio::approx(self : Ratio) -> Double {
  if self.n == 0N {
    return 0.0
  }
  // Round the quotient itself (ties to even), not two truncated operands.
  // The same denominator may represent a small residual or a full coordinate.
  let n = self.n.abs()
  let d = self.d
  let bits = n.bit_length() - d.bit_length()
  let below = if bits >= 0 { n < d << bits } else { n << -bits < d }
  let e = if below { bits - 1 } else { bits }
  if e > 1023 {
    return if self.n < 0N { -1.0 / 0.0 } else { 1.0 / 0.0 }
  }
  let shift = if e < -1022 { -1074 } else { e - 52 }
  let numerator = if shift < 0 { n << -shift } else { n }
  let denominator = if shift > 0 { d << shift } else { d }
  let m = numerator / denominator
  let twice = (numerator - m * denominator) << 1
  let carry = if twice > denominator || (twice == denominator && m % 2N != 0N) {
    1L
  } else {
    0L
  }
  let base = if e <= -1022 { 0L } else { (e + 1022).to_int64() << 52 }
  let q = (base + m.to_int64() + carry).reinterpret_as_double()
  if self.n < 0N {
    -q
  } else {
    q
  }
}

///|
priv struct MassModel {
  terms : Array[OutputTerm]
  implication : Implication
  aggregation : Aggregation
  indices : Array[Int32]
  segments : Int32
}

///|
// A sigmoid stride such as 1/6 is not the rounded label printed in the
// trace. Recover generated landmarks consistently for both peak and area
// comparisons, even when they coincide with a base-grid sample.
fn MassModel::landmarks(self : MassModel) -> Map[Int64, Ratio] {
  let landmarks : Map[Int64, Ratio] = Map([])
  for t in self.terms {
    if t.omit || t.firing == 0.0 {
      continue
    }
    match t.set.shape {
      Gaussian(c, _) | Sigmoid(_, c) =>
        ignore(smooth_knots(t.set.shape, c, Some(landmarks)))
      _ => ()
    }
  }
  landmarks
}

///|
fn MassModel::sample_position(
  self : MassModel,
  axis : Array[Double],
  k : Int32,
) -> Ratio {
  let i = self.indices[k]
  if i <= 0 || i == self.segments {
    return coordinate_ratio(axis[k])
  }
  let left = coordinate_ratio(axis[0])
  let right = coordinate_ratio(axis[axis.length() - 1])
  left +
  (right - left) * ratio(BigInt::from_int(i), BigInt::from_int(self.segments))
}

///|
fn FuzzySet::ramp(self : FuzzySet, x : Double) -> (Double, Double)? {
  match self.shape {
    Triangle(a, b, _) | Trapezoid(a, b, _, _) | RightShoulder(a, b) if a < x &&
      x < b => Some((a, b))
    Triangle(_, c, d) | Trapezoid(_, _, c, d) | LeftShoulder(c, d) if c < x &&
      x < d => Some((d, c))
    _ => None
  }
}

///|
// Geometry in a controller comes from declared coordinates. Keep the same
// decimal round-trip rule as the forward ramp. Raw sampled arrays, in
// contrast, are integrated exactly as supplied and never use this conversion.
fn coordinate_ratio(x : Double) -> Ratio {
  match decimal_span(x, 0.0, 1.0) {
    Some((n, d)) =>
      ratio(BigInt::from_int64(n.to_int64()), BigInt::from_int64(d.to_int64()))
    None => rational(x)
  }
}

///|
fn FuzzySet::linear_grade(self : FuzzySet, x : Double, at : Ratio) -> Ratio {
  guard self.ramp(x) is Some((zero, top)) else {
    return rational(self.membership(x))
  }
  let origin = coordinate_ratio(zero)
  let span = coordinate_ratio(top) - origin
  (at - origin) * ratio(span.d, span.n)
}

///|
fn weight_ratio(value : Double) -> Ratio {
  let (n, d) = weight_fraction(value)
  if d == 1.0 {
    rational(n)
  } else {
    ratio(BigInt::from_int64(n.to_int64()), BigInt::from_int64(d.to_int64()))
  }
}

///|
// Keep a grade as a quotient of short exponential sums. A Gaussian is
// exp(e); a sigmoid is either 1 or exp(e) divided by 1+exp(e), e <= 0.
// Combine equal powers before evaluation, including across rule boundaries.
priv struct ExpGrade {
  top : ExpSum
  bottom : ExpSum
  // One exponent for each factor 1 + exp(e), including multiplicity.
  factors : Array[Ratio]
}

///|
priv struct ExpSum {
  terms : Array[(Ratio, Ratio)]
}

///|
fn ExpSum::add_term(self : ExpSum, e : Ratio, c : Ratio) -> Bool {
  if c.n == 0N {
    return true
  }
  for i, pair in self.terms {
    let (key, weight) = pair
    if e.n == key.n && e.d == key.d {
      let combined = weight + c
      if combined.n.abs().bit_length() > 4096 || combined.d.bit_length() > 4096 {
        return false
      }
      if combined.n == 0N {
        let last = self.terms.pop().unwrap()
        if i < self.terms.length() {
          self.terms[i] = last
        }
      } else {
        self.terms[i] = (key, combined)
      }
      return true
    }
  }
  if self.terms.length() >= 32 {
    return false
  }
  self.terms.push((e, c))
  true
}

///|
fn ExpSum::multiply(a : ExpSum, b : ExpSum) -> ExpSum? {
  let out : ExpSum = { terms: [], }
  for p in a.terms {
    for q in b.terms {
      if p.0.d.bit_length() + q.0.d.bit_length() > 4096 ||
        p.1.d.bit_length() + q.1.d.bit_length() > 4096 ||
        p.1.n.abs().bit_length() + q.1.n.abs().bit_length() > 4096 {
        return None
      }
      let c = p.1 * q.1
      if !out.add_term(p.0 + q.0, c) {
        return None
      }
    }
  }

  Some(out)
}

///|
fn ExpSum::subtract(a : ExpSum, b : ExpSum) -> ExpSum? {
  let out : ExpSum = { terms: a.terms.copy(), }
  let zero = rational(0.0)
  for (e, c) in b.terms {
    if !out.add_term(e, zero - c) {
      return None
    }
  }
  Some(out)
}

///|
fn ExpSum::scalar(c : Ratio) -> ExpSum {
  if c.n == 0N {
    { terms: [], }
  } else {
    { terms: [(rational(0.0), c)], }
  }
}

///|
fn ExpGrade::constant(c : Ratio) -> ExpGrade {
  {
    top: ExpSum::scalar(c),
    bottom: ExpSum::scalar(rational(1.0)),
    factors: [],
  }
}

///|
fn ExpGrade::scaled(self : ExpGrade, c : Ratio) -> ExpGrade {
  if c.n == 0N {
    return ExpGrade::constant(c)
  }
  if c.n == c.d {
    return self
  }
  { ..self, top: { terms: self.top.terms.map(p => (p.0, p.1 * c)), }, }
}

///|
// Across a gap the two masses may be split into different numbers of
// terms. Prove an exact cancellation by cross multiplication. Never use
// the size of a rounded residual as evidence for a tie.
fn ExpGrade::difference(a : ExpGrade, b : ExpGrade) -> ExpGrade? {
  if b.top.terms.is_empty() {
    return Some(a)
  }
  if a.top.terms.is_empty() {
    return Some(b.scaled(rational(-1.0)))
  }
  if a.bottom.same(b.bottom) {
    guard a.top.subtract(b.top) is Some(top) else { return None }
    return Some({ ..a, top, })
  }
  // A routed signal may contribute dozens of endpoint values with the
  // same factors. Repeated cross products would exhaust the term limit
  // even though the least common denominator still has just a few terms.
  let factors = a.factors.copy()
  let used = Array::make(a.factors.length(), false)
  let mut left = a.top
  let mut right = b.top
  let mut bottom = a.bottom
  for e in b.factors {
    let mut found = false
    for i, k in a.factors {
      if !used[i] && e.n == k.n && e.d == k.d {
        used[i] = true
        found = true
        break
      }
    }
    if !found {
      let factor = sigmoid_divisor(e)
      guard left.multiply(factor) is Some(l) &&
        bottom.multiply(factor) is Some(d) else {
        return None
      }
      left = l
      bottom = d
      factors.push(e)
    }
  }
  for i, e in a.factors {
    if !used[i] {
      guard right.multiply(sigmoid_divisor(e)) is Some(r) else { return None }
      right = r
    }
  }
  guard left.subtract(right) is Some(top) else { return None }
  Some({ top, bottom, factors, })
}

///|
fn ExpSum::same(a : ExpSum, b : ExpSum) -> Bool {
  a.terms.length() == b.terms.length() &&
  a.terms
  .iter()
  .all(p => {
    b.terms
    .iter()
    .any(q => {
      p.0.n == q.0.n && p.0.d == q.0.d && p.1.n == q.1.n && p.1.d == q.1.d
    })
  })
}

///|
// For a probability union, multiply the two deficits instead. Every
// intermediate numerator and denominator has the same expansion budget.
fn ExpGrade::combine(a : ExpGrade, b : ExpGrade, both : Bool) -> ExpGrade? {
  guard a.bottom.multiply(b.bottom) is Some(bottom) else { return None }
  let factors = a.factors.copy()
  for e in b.factors {
    factors.push(e)
  }
  if both {
    guard a.top.multiply(b.top) is Some(top) else { return None }
    return Some({ top, bottom, factors, })
  }
  guard a.bottom.subtract(a.top) is Some(left) &&
    b.bottom.subtract(b.top) is Some(right) &&
    left.multiply(right) is Some(gap) &&
    bottom.subtract(gap) is Some(top) else {
    return None
  }
  Some({ top, bottom, factors, })
}

///|
// Compare products in the same exponent space, even when their factors
// straddle the rule boundary (a premise and a domain-limited consequent).
fn gaussian_exponent(at : Ratio, center : Double, width : Double) -> Ratio {
  let s = coordinate_ratio(width)
  let z = (at - coordinate_ratio(center)) * ratio(s.d, s.n)
  ratio(-z.n * z.n, 2N * z.d * z.d)
}

///|
fn exp_factor(e : Ratio, inverse : Bool) -> ExpGrade {
  let zero = rational(0.0)
  let one = rational(1.0)
  let top : ExpSum = { terms: [], }
  if inverse {
    ignore(top.add_term(zero, one))
  }
  ignore(top.add_term(e, if inverse { zero - one } else { one }))
  { top, bottom: ExpSum::scalar(one), factors: [], }
}

///|
fn sigmoid_divisor(e : Ratio) -> ExpSum {
  let one = rational(1.0)
  { terms: [(rational(0.0), one), (e, one)], }
}

///|
fn sigmoid_factor(
  at : Ratio,
  k : Double,
  c : Double,
  inverse : Bool,
) -> ExpGrade? {
  let z = (at - coordinate_ratio(c)) * coordinate_ratio(k)
  // Deep subnormal complements have a separate logarithmic comparison.
  if z.approx().abs() > -@math.ln(min_normal) {
    return None
  }
  let e = ratio(-z.n.abs(), z.d)
  let one = rational(1.0)
  if e.n == 0N {
    return Some(ExpGrade::constant(rational(0.5)))
  }
  let bottom = sigmoid_divisor(e)
  let top : ExpSum = if (z.n < 0N) != inverse {
    { terms: [(e, one)], }
  } else {
    ExpSum::scalar(one)
  }
  Some({ top, bottom, factors: [e], })
}

///|
// An endpoint may carry a factor even if its premise is entirely linear.
// Keep just the operand selected by minimum, or the whole product.
fn FuzzySet::peak_expression(self : FuzzySet, at : Ratio) -> ExpGrade? {
  match self.shape {
    Gaussian(c, s) => Some(exp_factor(gaussian_exponent(at, c, s), false))
    Sigmoid(k, c) => sigmoid_factor(at, k, c, false)
    _ => None
  }
}

///|
fn FuzzySet::implied_peak(
  self : FuzzySet,
  x : Double,
  at : Ratio,
  cap : Ratio,
  firing : ExpGrade?,
  implication : Implication,
) -> (Ratio, ExpGrade?) {
  let shape = self.peak_expression(at)
  let grade = if shape is Some(f) && f.evaluate() is Some(h) {
    h
  } else {
    self.peak_grade(x, at)
  }
  if implication is MinimumImplication {
    return if cap.larger(grade) { (grade, shape) } else { (cap, firing) }
  }
  match (firing, shape) {
    (Some(p), Some(q)) => {
      if p.combine(q, true) is Some(product) && product.evaluate() is Some(h) {
        return (h, Some(product))
      }
      (cap * grade, None)
    }
    (Some(p), None) => (cap * grade, Some(p.scaled(grade)))
    (None, Some(q)) => (cap * grade, Some(q.scaled(cap)))
    _ => (cap * grade, None)
  }
}

///|
fn exp_grade(
  steps : Array[PremiseStep],
  extended : Bool,
  product : Bool,
) -> ExpGrade? {
  let zero = rational(0.0)
  let one = rational(1.0)
  let stack : Array[ExpGrade] = []
  for step in steps {
    match step {
      Reduce(both, start) =>
        while stack.length() > start + 1 {
          let b = stack.pop().unwrap()
          let a = stack.pop().unwrap()
          if product {
            guard a.combine(b, both) is Some(out) else { return None }
            stack.push(out)
          } else {
            // min/max selects an existing factor; keep its original power.
            guard a.evaluate() is Some(x) && b.evaluate() is Some(y) else {
              return None
            }
            stack.push(if x.larger(y) == both { b } else { a })
          }
        }
      _ => {
        let s = match step {
          Leaf(set, x, inverse) if set.shape is Gaussian(center, spread) =>
            exp_factor(
              gaussian_exponent(coordinate_ratio(x), center, spread),
              inverse,
            )
          Leaf(set, x, inverse) if set.shape is Sigmoid(k, c) =>
            match sigmoid_factor(coordinate_ratio(x), k, c, inverse) {
              Some(h) => h
              None =>
                ExpGrade::constant(set.nonlinear_grade(x, inverse, extended~))
            }
          Leaf(set, x, inverse) => {
            let h = set.linear_grade(x, coordinate_ratio(x))
            ExpGrade::constant(if inverse { one - h } else { h })
          }
          GaussianLog(e, inverse) =>
            if finite(e) {
              exp_factor(rational(e), inverse)
            } else {
              ExpGrade::constant(if inverse { one } else { zero })
            }
          _ => return None
        }
        stack.push(s)
      }
    }
  }
  Some(stack[0])
}

///|
// Evaluate one nonpositive exponent in fixed point. After range reduction
// the alternating terms decrease by at least a factor of 256. The extra
// bits absorb truncation and the subsequent repeated squaring. This is
// only for comparing ambiguous peaks and masses, not for sampling.
fn exp_fixed(e : Ratio, bits : Int32) -> BigInt {
  let one = 1N << bits
  if e.n == 0N {
    return one
  }
  let x = -e.n
  if x >= e.d * BigInt::from_int(bits) {
    return 0N
  }
  let halves = (x.bit_length() - e.d.bit_length() + 9).max(0)
  let u = (x << (bits - halves)) / e.d
  let mut term = one
  let mut sum = one
  let mut i = 1
  while term > 0N {
    term = ((term * u) >> bits) / BigInt::from_int(i)
    sum = if i % 2 == 1 { sum - term } else { sum + term }
    i += 1
  }
  for _ in 0..<halves {
    sum = (sum * sum) >> bits
  }
  sum
}

///|
// Use the same approximation for a lone peak and for that peak plus
// another contribution. Keep significant bits at either end of [0,1].
fn exp_ratio(e : Ratio, bits : Int32) -> Ratio {
  let z = -e.approx()
  if z < min_normal {
    return rational(1.0)
  }
  if z > 1024.0 {
    return rational(0.0)
  }
  let extra = (e.d.bit_length() - e.n.abs().bit_length()).max(
    (1.5 * z).to_int(),
  )
  let precision = bits.max(128 + extra)
  ratio(exp_fixed(e, precision), 1N << precision)
}

///|
// The denominator is a product of positive (1 + exp(e)) factors,
// so cancellation only needs checking in the numerator and the gap.
fn ExpSum::value(self : ExpSum, bits : Int32) -> Ratio {
  let mut total = rational(0.0)
  for (e, c) in self.terms {
    total = total + (if e.n == 0N { c } else { c * exp_ratio(e, bits) })
  }
  total
}

///|
// Compare the difference, not two independently rounded quotients. Only
// a vanishing numerator proves a tie; retry cancellation with more bits.
fn ExpGrade::residual(self : ExpGrade) -> Ratio? {
  if self.top.terms.is_empty() {
    return Some(rational(0.0))
  }
  let mut growth = 0
  for (_, c) in self.top.terms {
    growth = growth.max(c.n.abs().bit_length() - c.d.bit_length())
  }
  let mut bits = 192
  while bits <= 1536 {
    let n = self.top.value(bits)
    if n.n != 0N &&
      n.n.abs().bit_length() > n.d.bit_length() + growth + 48 - bits {
      let d = self.bottom.value(bits)
      if d.n > 0N {
        return Some(n * ratio(d.d, d.n))
      }
    }
    bits *= 2
  }
  None
}

///|
fn grade_order(a : Ratio, lhs : ExpGrade?, b : Ratio, rhs : ExpGrade?) -> Int32 {
  let l = a.n * b.d
  let r = b.n * a.d
  // This window only triggers extra work. It never equates close values.
  if (lhs is Some(_) || rhs is Some(_)) && (l - r).abs() << 64 <= l + r {
    let p = match lhs {
      Some(x) => x
      None => ExpGrade::constant(a)
    }
    let q = match rhs {
      Some(y) => y
      None => ExpGrade::constant(b)
    }
    if p.difference(q) is Some(delta) && delta.residual() is Some(v) {
      return v.n.compare(0N)
    }
  }
  l.compare(r)
}

///|
fn ExpGrade::evaluate(self : ExpGrade) -> Ratio? {
  let mut growth = 0
  for (e, c) in self.top.terms {
    if e.n != 0N {
      growth = growth.max(c.n.abs().bit_length() - c.d.bit_length())
    }
  }
  let mut bits = 192
  while bits <= 1536 {
    let n = self.top.value(bits)
    let d = self.bottom.value(bits)
    guard d.n > 0N else { return None }
    let total = if d.n == d.d { n } else { n * ratio(d.d, d.n) }
    if self.top.terms.length() <= 1 ||
      (total.n == total.d && self.top.same(self.bottom)) {
      return if total.n < 0N || total.n > total.d { None } else { Some(total) }
    }
    // Recover guard bits for alternating sums such as (1-exp(e))^n.
    let threshold = total.d.bit_length() + growth + 104 - bits
    if total.n > 0N &&
      total.n < total.d &&
      total.n.bit_length() > threshold &&
      (total.d - total.n).bit_length() > threshold {
      return Some(total)
    }
    bits *= 2
  }
  None
}

///|
// Reconstruct a weighted strength from the original inputs, not its printed
// Double. S(a,b) in a premise and S(a,b) across rules must have the same
// value. Use an explicit stack; bound the extra work for long products.
fn System::firing_correction(
  self : System,
  rule : Rule,
  values : Array[Double],
  firing : Double,
  extended~ : Bool = false,
  powers~ : Array[ExpGrade] = [],
) -> Ratio? {
  guard self.reconstructed_firing(rule, values, extended~, powers~)
    is Some(precise) else {
    return None
  }
  let visible = rational(firing)
  if precise.n == visible.n && precise.d == visible.d {
    None
  } else {
    Some(precise)
  }
}

///|
fn System::reconstructed_firing(
  self : System,
  rule : Rule,
  values : Array[Double],
  extended~ : Bool,
  powers~ : Array[ExpGrade] = [],
) -> Ratio? {
  let stack : Array[Ratio] = []
  let one = rational(1.0)
  guard premise_steps(
      rule.antecedent,
      self.inputs,
      values,
      self.connective,
      group=false,
    )
    is Ok(steps) else {
    return None
  }
  if steps
    .iter()
    .any(s => {
      s is GaussianLog(_, _) ||
      (
        s is Leaf(set, _, _) &&
        (set.shape is Gaussian(_, _) || set.shape is Sigmoid(_, _))
      )
    }) &&
    exp_grade(steps, extended, self.connective is Product) is Some(g) &&
    g.evaluate() is Some(h) {
    let weight = weight_ratio(rule.weight)
    powers.push(g.scaled(weight))
    return Some(h * weight)
  }
  for step in steps {
    match step {
      GaussianLog(e, inverse) => {
        let h = nonlinear_ratio(@math.exp(e), -@math.expm1(e))
        stack.push(if inverse { one - h } else { h })
      }
      Leaf(set, x, inverse) =>
        if set.shape is Gaussian(_, _) || set.shape is Sigmoid(_, _) {
          stack.push(set.nonlinear_grade(x, inverse, extended~))
        } else {
          let h = if set.ramp(x) is Some(_) {
            set.linear_grade(x, coordinate_ratio(x))
          } else {
            rational(set.membership(x))
          }
          stack.push(if inverse { one - h } else { h })
        }
      Reduce(both, start) =>
        while stack.length() > start + 1 {
          let b = stack.pop().unwrap()
          let a = stack.pop().unwrap()
          if self.connective is Product {
            if a.d.bit_length() + b.d.bit_length() > 4096 {
              return None
            }
            stack.push(if both { a * b } else { a + b - a * b })
          } else {
            let smaller = both
            stack.push(if a.larger(b) == smaller { b } else { a })
          }
        }
    }
  }
  Some(stack[0] * weight_ratio(rule.weight))
}

///|
fn MassModel::exact_x(
  self : MassModel,
  axis : Array[Double],
  k : Int32,
  cut : (Double, Double, Double)?,
  landmarks : Map[Int64, Ratio],
) -> Ratio {
  let x = axis[k]
  match cut {
    None => {
      // A probability union can change its moving term at a shared
      // cut. Neither adjacent ramp owns this vertex by itself. Recover
      // the common fraction only when all matching cuts agree; a
      // clipped domain border is not necessarily a real crossing.
      let mut shared : Ratio? = None
      let mut count = 0
      if self.implication is MinimumImplication {
        for term in self.terms {
          // Gaussian and sigmoid clips retain the displacement from their
          // center in the peak span. The two reflected coordinates may
          // have different ulps, so do not subtract their rounded labels.
          if !term.omit &&
            (
              term.set.shape is Gaussian(_, _) ||
              term.set.shape is Sigmoid(_, _)
            ) &&
            term.top is Some(span) &&
            (span.lo == x || span.hi == x) &&
            span.lo != span.hi {
            let delta = if span.lo == x { span.left } else { span.right }
            // A cut owns the coordinate even when its offset happens to be
            // zero. Otherwise only one of two reflected cuts may be moved
            // onto a nearby smooth landmark with the same Double label.
            let at = coordinate_ratio(x) + delta
            if shared is Some(prev) && (prev.n != at.n || prev.d != at.d) {
              return coordinate_ratio(x)
            }
            shared = Some(at)
            count += 1
          }
          if !term.omit && term.cut_at(x) is Some((zero, top, h)) {
            let cap = match term.exact_firing {
              Some(f) => f
              None => rational(h)
            }
            let base = coordinate_ratio(zero)
            let at = base + (coordinate_ratio(top) - base) * cap
            if at.approx() != x {
              continue
            }
            if shared is Some(prev) && (prev.n != at.n || prev.d != at.d) {
              return coordinate_ratio(x)
            }
            shared = Some(at)
            count += 1
          }
        }
      }
      if count > 0 && k != 0 && k + 1 < axis.length() && shared is Some(at) {
        at
      } else if k > 0 &&
        k + 1 < axis.length() &&
        self.indices[k] == -1 &&
        landmarks.get(x.reinterpret_as_int64()) is Some(at) {
        at
      } else {
        self.sample_position(axis, k)
      }
    }
    Some((zero, top, h)) => {
      // Several caps on the same ramp can share one Double knot. The
      // upper envelope follows the strongest, not the first corrected
      // rule. Include exact binary activations with no residual, too.
      // Lower interior cuts are recovered separately in clipped_mass.
      let mut cap = rational(h)
      let mut found = false
      for term in self.terms {
        if !term.omit && term.cut_at(x) == cut {
          let value = match term.exact_firing {
            Some(f) => f
            None => rational(term.firing)
          }
          if !found || value.larger(cap) {
            cap = value
            found = true
          }
        }
      }
      let base = coordinate_ratio(zero)
      base + (coordinate_ratio(top) - base) * cap
    }
  }
}

///|
// Below this value a Double complement loses significant bits.
let min_normal : Double = 2.2250738585072014e-308

///|
// A shoulder, triangle or trapezoid uses the original coordinates on
// either side of a rule. Nonlinear near-unit grades retain the complement.
// The two rounded Double values for P and NOT P need not sum to
// exactly one. Use the smaller side (including its significant digits)
// as the common basis for both, in premises and in output peaks alike.
fn FuzzySet::nonlinear_grade(
  self : FuzzySet,
  x : Double,
  inverse : Bool,
  extended~ : Bool = false,
) -> Ratio {
  let g = self.grade_pair(x, inverse).0
  // Geometry can require the ratio of two subnormal complements. A
  // squared half-exponential preserves their relative significands;
  // peak ranking retains its separate logarithmic comparison.
  if extended && self.shape is Sigmoid(k, c) {
    let z = sigmoid_z(x, c, k)
    if logistic(-z.abs()) < min_normal {
      let half = rational(@math.exp(-0.5 * z.abs()))
      let tiny = half * half
      return if (z < 0.0) != inverse { tiny } else { rational(1.0) - tiny }
    }
  }
  if g <= 0.5 {
    return rational(g)
  }
  nonlinear_ratio(g, self.grade_pair(x, !inverse).0)
}

///|
fn nonlinear_ratio(g : Double, gap : Double) -> Ratio {
  if g <= 0.5 {
    rational(g)
  } else {
    let one = rational(1.0)
    if gap < min_normal {
      one
    } else {
      one - rational(gap)
    }
  }
}

///|
fn FuzzySet::peak_grade(
  self : FuzzySet,
  x : Double,
  at : Ratio,
  extended~ : Bool = false,
) -> Ratio {
  match self.shape {
    Gaussian(center, width) =>
      exp_ratio(gaussian_exponent(at, center, width), 192)
    Sigmoid(slope, center) => {
      if sigmoid_factor(at, slope, center, false) is Some(series) &&
        series.evaluate() is Some(h) {
        return h
      }
      if extended {
        return self.nonlinear_grade(x, false, extended=true)
      }
      let z = ((at - coordinate_ratio(center)) * coordinate_ratio(slope)).approx()
      nonlinear_ratio(logistic(z), logistic(-z))
    }
    _ => self.linear_grade(x, at)
  }
}

///|
// Called only for non-unit probabilistic peaks. Normalize first so
// even a product smaller than a Double retains its logarithm.
fn Ratio::log_gap(self : Ratio) -> Ratio {
  let gap = self.d - self.n
  let shift = self.d.bit_length() - gap.bit_length()
  let mantissa : Ratio = { n: gap << shift, d: self.d, }
  rational(@math.ln(mantissa.approx())) -
  rational(shift.to_double()) * rational(@math.ln(2.0))
}

///|
// A clipping point belongs to the same expression as the height of the
// plateau. Recover the affine position chosen by exact_x, not merely its
// evaluated fraction: multiplying two separately rounded copies of exp(e)
// is not interchangeable with evaluating exp(2e).
fn MassModel::moving_cut(self : MassModel, x : Double, at : Ratio) -> ExpGrade? {
  guard self.implication is MinimumImplication else { return None }
  for term in self.terms {
    if !term.omit &&
      term.expansion is Some(power) &&
      term.exact_firing is Some(h) &&
      term.cut_at(x) is Some((zero, top, _)) {
      let base = coordinate_ratio(zero)
      let span = coordinate_ratio(top) - base
      let knot = base + span * h
      if knot.n == at.n && knot.d == at.d {
        return power
          .scaled(span)
          .difference(ExpGrade::constant(rational(0.0) - base))
      }
    }
  }
  None
}

///|
fn MassModel::height(
  self : MassModel,
  x : Double,
  at : Ratio,
  incoming : Bool?,
  hidden~ : Array[Double] = [],
  relative~ : Array[Double] = [],
  exact_terms~ : Array[ExpGrade]? = None,
  moving~ : ExpGrade? = None,
) -> Ratio {
  let mut value = rational(0.0)
  let mut powers : ExpGrade? = None
  let mut expand = true
  for term in self.terms {
    if term.omit ||
      term.firing == 0.0 ||
      (incoming is Some(side) && term.vertical(x, side)) {
      continue
    }
    let implied = term.implied(x, self.implication, 1.0)
    if implied == 0.0 {
      continue
    }
    let nominal = match term.exact_firing {
      Some(f) => f
      None => rational(term.firing)
    }
    // Subtract the deficit from each factor before aggregation. Two
    // decompositions of the same union then scale a common rule equally.
    let cap = if incoming is None && @math.exp(term.firing_loss) >= min_normal {
      nominal * (rational(1.0) - rational(@math.exp(term.firing_loss)))
    } else {
      nominal
    }
    let firing = if cap.n == nominal.n && cap.d == nominal.d {
      term.expansion
    } else {
      None
    }
    // A clipped plateau carries the premise itself. At an interior ramp
    // knot compare both affine limits, not just its rounded plateau label.
    let (h, part) = if self.implication is MinimumImplication &&
      (incoming is None || term.set.ramp(x) is None) &&
      term.plateau is Some((lo, hi)) &&
      x >= lo &&
      x <= hi {
      (cap, firing)
    } else if incoming is None {
      term.set.implied_peak(x, at, cap, firing, self.implication)
    } else {
      let grade = term.set.linear_grade(x, at)
      if self.implication is ProductImplication {
        (grade * cap, firing.map(p => p.scaled(grade)))
      } else if grade.larger(cap) || (grade.n == cap.n && grade.d == cap.d) {
        (cap, firing)
      } else if moving is Some(pos) && term.set.ramp(x) is Some((z, t)) {
        // An overlapping slope also moves when its neighbour is clipped.
        let origin = coordinate_ratio(z)
        let span = coordinate_ratio(t) - origin
        let delta = pos.difference(ExpGrade::constant(origin))
        (grade, delta.map(d => d.scaled(ratio(span.d, span.n))))
      } else {
        (grade, None)
      }
    }
    // A sub-unit contribution may also carry an invisible loss, but
    // only when implication did not clip away that factor. For equal
    // nominal columns the remaining comparison is relative to 1-h.
    if incoming is None && implied < 1.0 {
      let loss = if self.implication is ProductImplication {
        let shape_loss = if term.set.membership(x) == 1.0 {
          term.set.log_complement(x)
        } else {
          -1.0 / 0.0
        }
        implied_loss(term.firing_loss, shape_loss, self.implication)
      } else if implied == term.firing {
        term.firing_loss
      } else {
        -1.0 / 0.0
      }
      if finite(loss) && @math.exp(loss) < min_normal {
        relative.push(loss + @math.ln(implied) - @math.ln_1p(-implied))
      }
    }
    if incoming is None && h.n == h.d && implied == 1.0 {
      let loss = implied_loss(
        term.firing_loss,
        term.set.log_complement(x),
        self.implication,
      )
      if finite(loss) {
        hidden.push(loss)
        continue
      }
    }
    if self.aggregation is MaximumAggregation {
      if grade_order(h, part, value, powers) > 0 {
        value = h
        powers = part
      }
    } else {
      // Use the same powers within a premise and across rules. If the
      // expansion exceeds its budget, fall back for the entire column.
      if expand && (powers is Some(_) || part is Some(_)) {
        let part = match part {
          Some(p) => p
          None => ExpGrade::constant(h)
        }
        powers = match powers {
          None if value.n == 0N => Some(part)
          None => ExpGrade::constant(value).combine(part, false)
          Some(prev) => prev.combine(part, false)
        }
        if powers is None {
          expand = false
        }
      }
      value = value + h - value * h
    }
  }
  if powers is Some(series) {
    if exact_terms is Some(terms) {
      terms.push(series)
    }
    if self.aggregation is ProbabilisticAggregation &&
      series.evaluate() is Some(result) {
      return result
    }
  } else if exact_terms is Some(terms) {
    terms.push(ExpGrade::constant(value))
  }
  value
}

///|
// A cap can lie strictly inside a ramp yet round onto its vertex.
// Reconstruct such knots in local fractional coordinates. Otherwise
// moving only one of two equal lobes to the origin can move the median
// across an entire empty gap. Public samples stay on their original grid.
fn MassModel::clipped_mass(
  self : MassModel,
  lo : Double,
  hi : Double,
  left : Ratio,
  right : Ratio,
) -> Ratio? {
  guard self.implication is MinimumImplication else { return None }
  let zero = rational(0.0)
  let one = rational(1.0)
  let cuts = [zero, one]
  let sides = Array()
  for term in self.terms {
    if term.omit || term.firing == 0.0 {
      continue
    }
    let cap = match term.exact_firing {
      Some(f) => f
      None => rational(term.firing)
    }
    let a = if term.vertical(lo, false) {
      zero
    } else {
      term.set.linear_grade(lo, left)
    }
    let b = if term.vertical(hi, true) {
      zero
    } else {
      term.set.linear_grade(hi, right)
    }
    let d = b - a
    sides.push((a, d, cap))
    if term.linear_side(lo, hi, ProductImplication) &&
      ((a.larger(cap) && cap.larger(b)) || (b.larger(cap) && cap.larger(a))) {
      cuts.push((cap - a) * ratio(d.d, d.n))
    }
  }
  guard cuts.length() > 2 else { return None }
  cuts.sort_by((a, b) => {
    if a.larger(b) {
      1
    } else if b.larger(a) {
      -1
    } else {
      0
    }
  })
  let mut previous = zero
  let mut before = zero
  let mut sum = zero
  for t in cuts {
    let mut height = zero
    for (a, d, cap) in sides {
      let g = a + d * t
      let h = if g.larger(cap) { cap } else { g }
      if self.aggregation is MaximumAggregation {
        if h.larger(height) {
          height = h
        }
      } else {
        height = height + h - height * h
      }
    }
    sum = sum + (t - previous) * (height + before)
    previous = t
    before = height
  }
  Some((right - left) * sum)
}

///|
// A clip height affects both the ordinate and the position of the cut.
// Use a common rational representative for provably equal caps before
// computing either one. Compare adjacent ranks, not all pairs of rules.
fn MassModel::shared_caps(self : MassModel) -> MassModel {
  let ranks : Array[(Ratio, Int32)] = []
  for i, t in self.terms {
    if !t.omit && t.expansion is Some(_) {
      let h = match t.exact_firing {
        Some(f) => f
        None => rational(t.firing)
      }
      ranks.push((h, i))
    }
  }
  if ranks.length() < 2 {
    return self
  }
  ranks.sort_by((a, b) => (a.0.n * b.0.d).compare(b.0.n * a.0.d))
  let terms = self.terms.copy()
  for i in 1..<ranks.length() {
    let (a, k) = ranks[i - 1]
    let (b, j) = ranks[i]
    if grade_order(a, terms[k].expansion, b, terms[j].expansion) == 0 {
      let shared = match terms[k].exact_firing {
        Some(h) => h
        None => a
      }
      terms[j] = {
        ..terms[j],
        exact_firing: Some(shared),
        expansion: terms[k].expansion,
      }
    }
  }
  { ..self, terms, }
}

///|
fn MassModel::gap_balance(
  self : MassModel,
  axis : Array[Double],
  knots : Array[MassKnot],
  first : Int32,
  last : Int32,
  pivot : Int32,
) -> Ratio? {
  // A decimal endpoint can change the sign of a nearly zero balance
  // even when every exposed height is exactly zero or one.
  let mut needed = false
  for i in first..<(last + 1) {
    if knots[i].skip {
      continue
    }
    if axis[i] != @math.round(axis[i]) ||
      (
        knots[i].cut is Some((z, t, _)) &&
        (z != @math.round(z) || t != @math.round(t))
      ) {
      needed = true
      break
    }
    for term in self.terms {
      if term.expansion is Some(_) ||
        term.exact_firing is Some(_) ||
        (
          self.implication is MinimumImplication &&
          term.firing > 0.0 &&
          term.firing < 1.0
        ) ||
        (
          term.set.ramp(axis[i]) is Some(_) &&
          !(self.implication is MinimumImplication &&
          term.plateau is Some((a, b)) &&
          axis[i] >= a &&
          axis[i] <= b)
        ) {
        needed = true
        break
      }
    }
    if needed {
      break
    }
  }
  if !needed {
    return None
  }
  let mut sum = rational(0.0)
  // Keep clipped positions, endpoint heights and mixed denominators
  // together until the two sums of trapezoid areas have been compared.
  let mut track = self.terms.iter().any(t => t.expansion is Some(_))
  let parts : Array[ExpGrade] = []
  let mut start = first
  let landmarks = self.landmarks()
  let mut left = self.exact_x(axis, first, knots[first].cut, landmarks)
  for end in (first + 1)..<(last + 1) {
    if end < last && knots[end].skip {
      continue
    }
    let right = self.exact_x(axis, end, knots[end].cut, landmarks)
    if knots[start].outgoing.value > 0.0 || knots[end].incoming.value > 0.0 {
      let mass = match self.clipped_mass(axis[start], axis[end], left, right) {
        Some(exact) => {
          if track {
            parts.push(
              ExpGrade::constant(
                if end <= pivot {
                  exact
                } else {
                  rational(0.0) - exact
                },
              ),
            )
          }
          exact
        }
        None => {
          let terms = Array()
          let exact_terms = if track { Some(terms) } else { None }
          let lo = if track { self.moving_cut(axis[start], left) } else { None }
          let hi = if track { self.moving_cut(axis[end], right) } else { None }
          let a = self.height(
            axis[start],
            left,
            Some(false),
            exact_terms~,
            moving=lo,
          )
          let b = self.height(
            axis[end],
            right,
            Some(true),
            exact_terms~,
            moving=hi,
          )
          let width = right - left
          if track && (lo is Some(_) || hi is Some(_)) {
            let l = lo.unwrap_or(ExpGrade::constant(left))
            let r = hi.unwrap_or(ExpGrade::constant(right))
            let span = if end <= pivot {
              r.difference(l)
            } else {
              l.difference(r)
            }
            for term in terms {
              if span is Some(w) && term.combine(w, true) is Some(part) {
                parts.push(part)
              } else {
                track = false
                break
              }
            }
          } else if track {
            let factor = if end <= pivot { width } else { left - right }
            for term in terms {
              if !term.top.terms.is_empty() {
                parts.push(term.scaled(factor))
              }
            }
          }
          width * (a + b)
        }
      }
      sum = if end <= pivot { sum + mass } else { sum - mass }
    }
    start = end
    left = right
  }
  if track && sum.n != 0N && !parts.is_empty() {
    let mut diff = ExpGrade::constant(rational(0.0))
    for part in parts {
      guard diff.difference(part) is Some(next) else { return Some(sum) }
      diff = next
    }
    // A symbolic zero, never a tolerance, proves the two masses equal.
    if diff.top.terms.is_empty() {
      return Some(rational(0.0))
    }
  }
  Some(sum)
}

///|
// In a deep but positive valley a tiny rounding error in a distant grid
// cell can outweigh every cell near the median. Re-evaluate ordinates at
// the original grid fractions, keeping rule weights and widths separate
// from the rounded public samples. This is still trapezoidal quadrature.
fn MassModel::valley_height(
  self : MassModel,
  x : Double,
  at : Ratio,
  incoming : Bool,
) -> Ratio {
  let mut height = rational(0.0)
  for term in self.terms {
    if term.omit || term.firing == 0.0 || term.vertical(x, incoming) {
      continue
    }
    let grade = match term.set.shape {
      Gaussian(c, s) =>
        rational(@math.exp(gaussian_exponent(at, c, s).approx()))
      Sigmoid(k, c) =>
        rational(
          logistic(((at - coordinate_ratio(c)) * coordinate_ratio(k)).approx()),
        )
      _ => term.set.linear_grade(x, at)
    }
    let cap = match term.exact_firing {
      Some(f) => f
      None => rational(term.firing)
    }
    let h = if self.implication is ProductImplication {
      grade * cap
    } else if grade.larger(cap) {
      cap
    } else {
      grade
    }
    if self.aggregation is MaximumAggregation {
      if h.larger(height) {
        height = h
      }
    } else {
      height = height + h - height * h
    }
  }
  height
}

///|
// Thresholds select a more accurate quadrature, never equality.
fn MassModel::needs_valley_review(
  self : MassModel,
  knots : Array[MassKnot],
  start : Int32,
  end : Int32,
  limit : Double,
  near_start : Bool,
  near_end : Bool,
) -> Bool {
  let weak = h => h > 0.0 && h < limit
  if (near_start && weak(knots[start].incoming.value)) ||
    (near_end && weak(knots[end].outgoing.value)) {
    return true
  }
  let a = knots[start].outgoing.value
  let b = knots[end].incoming.value
  if and_min(a, b) >= limit ||
    (!near_start && !near_end && or_max(a, b) >= limit) {
    return false
  }
  weak(a) ||
  weak(b) ||
  self.terms
  .iter()
  .any(t => {
    !t.omit &&
    t.firing > 0.0 &&
    (t.set.shape is Gaussian(_, _) || t.set.shape is Sigmoid(_, _))
  })
}

///|
fn MassModel::valley_bisector(
  self : MassModel,
  axis : Array[Double],
  knots : Array[MassKnot],
  first : Int32,
  last : Int32,
) -> Double? {
  // Rounded grid positions on linear slopes and minimum cuts can also
  // dominate the mass of a positive valley. Reconstruct those cells just
  // as for smooth consequents. Leave true zero gaps to gap_balance.
  let model = self.shared_caps()
  let landmarks = model.landmarks()
  let position = k => model.exact_x(axis, k, knots[k].cut, landmarks)
  let mut left = position(first)
  let mut a = model.valley_height(axis[first], left, false)
  let cells : Array[(Int32, Ratio)] = []
  let mut total = rational(0.0)
  for end in (first + 1)..<(last + 1) {
    // A display-only neighbour of a jump has no independent width.
    if end < last && self.indices[end] == -2 {
      continue
    }
    let right = position(end)
    let b = model.valley_height(axis[end], right, true)
    if left.larger(right) {
      return None
    }
    let area = (right - left) * (a + b)
    total = total + area
    cells.push((end, area))
    left = right
    a = if self.terms
      .iter()
      .any(t => t.vertical(axis[end], false) || t.vertical(axis[end], true)) {
      model.valley_height(axis[end], right, false)
    } else {
      b
    }
  }
  let mut remaining = total * rational(0.5)
  let mut start = first
  for (end, area) in cells {
    if area.n > 0N && !remaining.larger(area) {
      let fraction = (remaining * ratio(area.d, area.n)).approx()
      return Some(axis[start] + fraction * (axis[end] - axis[start]))
    }
    remaining = remaining - area
    start = end
  }
  None
}

///|
fn area_bisector(
  axis : Array[Double],
  grades : Array[Double],
  first : Int32,
  last : Int32,
  maximum : Double,
  extent : Double,
  mass_knots : Array[MassKnot],
  model : MassModel?,
) -> Result[Double, SampleError] {
  // Scaling by 2^600 keeps the product of two lifted subnormals normal.
  // The upper thresholds still leave room for split products.
  let power = 4.149515568880993e180
  let sx = if extent > 1.0e100 {
    1.0 / power
  } else if extent < 1.0e-100 {
    power
  } else {
    1.0
  }
  let sy = if maximum < 1.0e-100 { power } else { 1.0 }
  let parts : Array[Double] = Array()
  // First subtract every trapezoid, then add twice each prefix. The
  // highest remaining component decides the sign; exact zero wins early.
  let mut review_limit = 0.0
  for pass in 0..<2 {
    if pass == 1 && !parts.is_empty() {
      review_limit = review_limit + parts[parts.length() - 1].abs() * 1.0e-12
    }
    let factor = if pass == 0 { -sy } else { 2.0 * sy }
    let mut start = first
    for end in (first + 1)..<(last + 1) {
      if end < last && !mass_knots.is_empty() && mass_knots[end].skip {
        continue
      }
      // The leading component tells us the sign, not the distance to half.
      // Cancellation can leave several significant terms. Sum them from
      // small to large before mutating the expansion for the next cell.
      let mut previous = 0.0
      if pass == 1 {
        for part in parts {
          previous = previous + part
        }
      }
      let (width, tail) = compensated_add(
        (axis[end] * sx, 0.0),
        -axis[start] * sx,
      )
      let left : MassHeight = if mass_knots.is_empty() {
        { value: grades[start], rest: None, }
      } else {
        mass_knots[start].outgoing
      }
      let right : MassHeight = if mass_knots.is_empty() {
        { value: grades[end], rest: None, }
      } else {
        mass_knots[end].incoming
      }
      let a = left.value * factor
      let b = right.value * factor
      // A small width can lose many bits when its two decimal coordinates
      // are far from zero. Include the error scale of both original labels
      // in the trigger, not just that of their difference. This only asks
      // for a geometric replay; its result still determines strict order.
      if pass == 0 && model is Some(_) {
        let labels = axis[start].abs() * sx + axis[end].abs() * sx
        review_limit = review_limit +
          labels * 1.7763568394002505e-15 * (a + b).abs()
      }
      left.accumulate(parts, width, factor)
      right.accumulate(parts, width, factor)
      left.accumulate(parts, tail, factor)
      right.accumulate(parts, tail, factor)
      if !mass_knots.is_empty() {
        for boundary in 0..<2 {
          let k = if boundary == 0 { start } else { end }
          if mass_knots[k].cut is Some((zero, top, h)) {
            let delta = Array()
            balance_add(delta, zero * sx)
            balance_add(delta, -axis[k] * sx)
            balance_product(delta, top * sx, h)
            balance_product(delta, -zero * sx, h)
            for part in delta {
              let shift = if k == start { -part } else { part }
              left.accumulate(parts, shift, factor)
              right.accumulate(parts, shift, factor)
            }
          }
        }
      }
      if pass == 1 {
        // The limit selects an exact comparison, never a tie. A one-bit
        // weight difference must still select the strictly heavier side.
        if model is Some(m) &&
          end < last &&
          (a > 0.0 || b > 0.0) &&
          mass_knots[end].outgoing.value == 0.0 &&
          mass_knots[end + 1].incoming.value == 0.0 &&
          (parts.is_empty() || parts[parts.length() - 1].abs() <= review_limit) &&
          m.shared_caps().gap_balance(axis, mass_knots, first, last, end)
          is Some(exact) {
          if exact.n == 0N {
            return Ok(axis[end])
          }
          let residual = exact.approx() * sx * sy
          if finite(residual) && residual != 0.0 {
            parts.clear()
            parts.push(residual)
          }
        }
        // An almost balanced prefix can end on the high side of a
        // vertical edge. Check both one-sided heights before committing
        // to a cell; a tiny positive shelf is not an empty gap.
        if model is Some(m) &&
          (parts.is_empty() || parts[parts.length() - 1] > 0.0) &&
          (a > 0.0 || b > 0.0) &&
          m.needs_valley_review(
            mass_knots,
            start,
            end,
            maximum * 1.0e-4,
            previous.abs() <= review_limit,
            parts.is_empty() || parts[parts.length() - 1].abs() <= review_limit,
          ) &&
          m.valley_bisector(axis, mass_knots, first, last) is Some(median) {
          return Ok(median)
        }
        if parts.is_empty() {
          return Ok(axis[end])
        }
        if parts[parts.length() - 1] > 0.0 {
          // Locate the original sample segment even on a redundant ramp.
          // Only the comparison uses its endpoints; interpolation retains
          // the documented within-segment area-fraction approximation.
          let mut before = 0.0
          for k in (start + 1)..<(end + 1) {
            let endpoint = if k == end { b } else { grades[k] * factor }
            let after = (axis[k] - axis[start]) * sx * (a + endpoint)
            if after >= -previous || k == end {
              let fraction = if after > before {
                or_max(
                  0.0,
                  and_min(1.0, (-previous - before) / (after - before)),
                )
              } else {
                0.5
              }
              return Ok(axis[k - 1] + fraction * (axis[k] - axis[k - 1]))
            }
            before = after
          }
        }
      }
      start = end
    }
    if parts.is_empty() {
      return Err(ZeroArea)
    }
  }
  Ok(axis[last])
}

///|
/// Convenience wrapper for sampled centroid defuzzification.
pub fn defuzzify_centroid(
  axis : Array[Double],
  grades : Array[Double],
) -> Result[Double, SampleError] {
  defuzzify(axis, grades, SampledCentroid)
}

///|
/// Convenience wrapper for bisector defuzzification.
pub fn defuzzify_bisector(
  axis : Array[Double],
  grades : Array[Double],
) -> Result[Double, SampleError] {
  defuzzify(axis, grades, Bisector)
}

///|
/// Convenience wrapper for mean-of-maximum defuzzification.
pub fn defuzzify_mean_of_maximum(
  axis : Array[Double],
  grades : Array[Double],
) -> Result[Double, SampleError] {
  defuzzify(axis, grades, MeanOfMaximum)
}

///|
/// Check that all names within a group of variables are unique.
fn validate_variable_names(
  variables : Array[LinguisticVariable],
) -> Result[Unit, FuzzyError] {
  let mut i = 0
  while i < variables.length() {
    let mut j = i + 1
    while j < variables.length() {
      if variables[i].name == variables[j].name {
        return Err(DuplicateVariable(variables[i].name))
      }
      j = j + 1
    }
    let mut a = 0
    while a < variables[i].sets.length() {
      let mut b = a + 1
      while b < variables[i].sets.length() {
        if variables[i].sets[a].name == variables[i].sets[b].name {
          return Err(DuplicateSet(variables[i].name, variables[i].sets[a].name))
        }
        b = b + 1
      }
      a = a + 1
    }
    i = i + 1
  }
  Ok(())
}

///|
/// Validate every named proposition before evaluation begins.
fn validate_proposition(
  node : Antecedent,
  inputs : Array[LinguisticVariable],
) -> Result[Unit, FuzzyError] {
  let todo = [node]
  while !todo.is_empty() {
    match todo.pop().unwrap() {
      Is(name, label) =>
        match find_variable(inputs, name) {
          None => return Err(MissingInput(name))
          Some(i) =>
            if find_set(inputs[i], label) is None {
              return Err(MissingSet(name, label))
            }
        }
      Not(child) => todo.push(child)
      And(left, right) | Or(left, right) => {
        todo.push(right)
        todo.push(left)
      }
    }
  }
  Ok(())
}

///|
/// Validate rule references and consequent dimensions for a proposed system.
fn validate_rules(
  inputs : Array[LinguisticVariable],
  outputs : Array[LinguisticVariable],
  rules : Array[Rule],
) -> Result[Unit, FuzzyError] {
  for current_rule in rules {
    match validate_proposition(current_rule.antecedent, inputs) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    match current_rule.consequent {
      Mamdani(output_name, set_name) =>
        match find_variable(outputs, output_name) {
          None => return Err(MissingOutput(output_name))
          Some(index) =>
            match find_set(outputs[index], set_name) {
              None => return Err(MissingConsequent(output_name, set_name))
              Some(_) => ()
            }
        }
      SugenoConstant(output_name, _) =>
        if find_variable(outputs, output_name) is None {
          return Err(MissingOutput(output_name))
        }
      SugenoLinear(output_name, _, coefficients) => {
        if find_variable(outputs, output_name) is None {
          return Err(MissingOutput(output_name))
        }
        if coefficients.length() != inputs.length() {
          return Err(CoefficientCount(output_name))
        }
      }
    }
  }
  Ok(())
}

///|
/// A finite grid representation of a fuzzy set over a requested interval.
pub struct SampledCurve {
  axis : Array[Double]
  grades : Array[Double]
}

///|
/// Sample one fuzzy set over an inclusive interval using exactly resolution points.
/// Endpoints are exact; a grid that collapses at Double precision is rejected.
pub fn sample_set(
  set : FuzzySet,
  minimum : Double,
  maximum : Double,
  resolution : Int32,
) -> Result[SampledCurve, FuzzyError] {
  let axis = match uniform_axis(minimum, maximum, resolution) {
    Err(error) => return Err(error)
    Ok(axis) => axis
  }
  let grades = axis.map(x => set.membership(x))
  Ok({ axis, grades, })
}

///|
/// Return the sampled area under a validated membership curve.
pub fn SampledCurve::area(self : SampledCurve) -> Result[Double, SampleError] {
  match validate_samples(self.axis, self.grades) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let span = self.axis[self.axis.length() - 1] - self.axis[0]
  let unit = if span < 1.0e-100 || (finite(span) && span > 1.0e100) {
    span
  } else {
    1.0
  }
  let mut peak = 0.0
  for g in self.grades {
    peak = or_max(peak, g)
  }
  let height = if peak > 0.0 && peak < 1.0e-100 { peak } else { 1.0 }
  let mut total = (0.0, 0.0)
  for index in 1..<self.axis.length() {
    let width = (self.axis[index] - self.axis[index - 1]) / unit
    let average = (self.grades[index - 1] + self.grades[index]) / height * 0.5
    total = compensated_add(total, width * average)
  }
  let area = (total.0 + total.1) * unit * height
  if finite(area) {
    Ok(area)
  } else {
    Err(NonIncreasingAxis)
  }
}

///|
/// Find the closed interval spanning sampled points at or above alpha.
pub fn SampledCurve::alpha_cut(
  self : SampledCurve,
  alpha : Double,
) -> Result[(Double, Double)?, SampleError] {
  if !finite(alpha) || alpha < 0.0 || alpha > 1.0 {
    return Err(GradeOutOfRange)
  }
  match validate_samples(self.axis, self.grades) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  if self.axis.length() != self.grades.length() {
    return Err(SampleCountMismatch)
  }
  if self.axis.length() < 2 {
    return Err(TooFewSamples)
  }
  let mut first = -1
  let mut last = -1
  let mut i = 0
  while i < self.axis.length() {
    if i > 0 && self.axis[i] <= self.axis[i - 1] {
      return Err(NonIncreasingAxis)
    }
    if self.grades[i] < 0.0 || self.grades[i] > 1.0 {
      return Err(GradeOutOfRange)
    }
    if self.grades[i] >= alpha {
      if first < 0 {
        first = i
      }
      last = i
    }
    i = i + 1
  }
  if first < 0 {
    Ok(None)
  } else {
    Ok(Some((self.axis[first], self.axis[last])))
  }
}

///|
/// Compute a sampled Jaccard-style similarity between two fuzzy sets.
pub fn fuzzy_jaccard(
  left : FuzzySet,
  right : FuzzySet,
  minimum : Double,
  maximum : Double,
  resolution : Int32,
) -> Result[Double, FuzzyError] {
  match sample_set(left, minimum, maximum, resolution) {
    Err(error) => Err(error)
    Ok(left_curve) =>
      match sample_set(right, minimum, maximum, resolution) {
        Err(error) => Err(error)
        Ok(right_curve) => {
          // The span, peak grade and trapezoid factor 1/2 cancel in the
          // ratio. Do not form two physical areas that may both round to
          // zero or infinity even for a nonempty set compared with itself.
          let mut peak = 0.0
          for i in 0..<resolution {
            peak = or_max(
              peak,
              or_max(left_curve.grades[i], right_curve.grades[i]),
            )
          }
          if peak == 0.0 {
            return Err(NoMembershipArea)
          }
          let mut intersection = 0.0
          let mut union = 0.0
          for index in 1..<resolution {
            let width = (left_curve.axis[index] - left_curve.axis[index - 1]) /
              (maximum - minimum)
            let left_low = left_curve.grades[index - 1] / peak
            let left_high = left_curve.grades[index] / peak
            let right_low = right_curve.grades[index - 1] / peak
            let right_high = right_curve.grades[index] / peak
            intersection = intersection +
              width *
              (and_min(left_low, right_low) + and_min(left_high, right_high))
            union = union +
              width *
              (or_max(left_low, right_low) + or_max(left_high, right_high))
          }
          if union == 0.0 {
            Err(NoMembershipArea)
          } else {
            Ok(intersection / union)
          }
        }
      }
  }
}

///|
/// How each Mamdani rule firing strength modifies its consequent set.
pub enum Implication {
  MinimumImplication
  ProductImplication
}

///|
/// How clipped rule consequents are combined into one output set.
pub enum Aggregation {
  MaximumAggregation
  ProbabilisticAggregation
}

///|
/// Select minimum t-norm Mamdani implication.
pub fn minimum_implication() -> Implication {
  MinimumImplication
}

///|
/// Select product Mamdani implication.
pub fn product_implication() -> Implication {
  ProductImplication
}

///|
/// Select maximum-s-norm consequent aggregation.
pub fn maximum_aggregation() -> Aggregation {
  MaximumAggregation
}

///|
/// Select probabilistic-sum consequent aggregation.
pub fn probabilistic_aggregation() -> Aggregation {
  ProbabilisticAggregation
}

///|
/// Summary of empirical rule-base coverage over caller-supplied samples.
pub struct CoverageReport {
  sample_count : Int32
  covered_samples : Int32
  uncovered_indices : Array[Int32]
  weakest_strength : Double
  average_strength : Double
}

///|
/// Errors produced when a coverage request is not meaningful.
pub enum CoverageError {
  EmptySamples
  InvalidCoverageThreshold
  CoverageEvaluation(FuzzyError)
}

///|
/// Measure how often at least one rule reaches the requested weighted strength.
pub fn System::coverage(
  self : System,
  samples : Array[Array[Double]],
  threshold : Double,
) -> Result[CoverageReport, CoverageError] {
  if samples.length() == 0 {
    return Err(EmptySamples)
  }
  if !finite(threshold) || threshold < 0.0 || threshold > 1.0 {
    return Err(InvalidCoverageThreshold)
  }
  let uncovered = Array()
  let mut covered = 0
  let mut weakest = 1.0
  let mut total = (0.0, 0.0)
  let mut sample_index = 0
  while sample_index < samples.length() {
    let activations = match self.activations(samples[sample_index]) {
      Err(error) => return Err(CoverageEvaluation(error))
      Ok(items) => items
    }
    let mut strongest = 0.0
    for activation in activations {
      if activation.weighted_grade > strongest {
        strongest = activation.weighted_grade
      }
    }
    total = compensated_add(total, strongest)
    if strongest >= threshold {
      covered = covered + 1
    } else {
      uncovered.push(sample_index)
    }
    if strongest < weakest {
      weakest = strongest
    }
    sample_index = sample_index + 1
  }
  Ok({
    sample_count: samples.length(),
    covered_samples: covered,
    uncovered_indices: uncovered,
    weakest_strength: weakest,
    average_strength: quotient_pair(total, (samples.length().to_double(), 0.0)).0,
  })
}

///|
/// One rule's weighted contribution to a Sugeno output.
pub struct SugenoContribution {
  rule_index : Int32
  firing_strength : Double
  consequent_value : Double
  weighted_value : Double
}

///|
/// Explain each rule's contribution to one named Sugeno output.
pub fn System::sugeno_contributions(
  self : System,
  output_name : String,
  values : Array[Double],
) -> Result[Array[SugenoContribution], FuzzyError] {
  if values.length() != self.inputs.length() {
    return Err(InputCount(self.inputs.length(), values.length()))
  }
  match validate_finite_inputs(self.inputs, values) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  if find_variable(self.outputs, output_name) is None {
    return Err(MissingOutput(output_name))
  }
  let contributions = Array()
  let mut index = 0
  while index < self.rules.length() {
    let current_rule = self.rules[index]
    let output = match current_rule.consequent {
      SugenoConstant(name, value) if name == output_name => value
      SugenoLinear(name, bias, coefficients) if name == output_name => {
        if coefficients.length() != values.length() {
          return Err(CoefficientCount(output_name))
        }
        linear_value(bias, coefficients, values)
      }
      _ => {
        index = index + 1
        continue
      }
    }
    let grade = match
      evaluate_antecedent(
        current_rule.antecedent,
        self.inputs,
        values,
        self.connective,
        weight=current_rule.weight,
      ) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    if grade.raw > 0.0 && current_rule.weight > 0.0 && !finite(output) {
      return Err(ValueOutsideDomain(output_name))
    }
    contributions.push({
      rule_index: index,
      firing_strength: grade.weighted,
      consequent_value: output,
      weighted_value: if grade.weighted < 1.0e-290 {
        weighted_term(grade.raw, current_rule.weight, output)
      } else {
        grade.weighted * output
      },
    })
    index = index + 1
  }
  Ok(contributions)
}

///|
/// A best-label decision with a normalized ambiguity score.
pub struct Classification {
  labels : Array[String]
  maximum_grade : Double
  ambiguity : Double
}

///|
/// Select all strongest labels and estimate overlap ambiguity with normalized Gini.
/// Ambiguity is zero for one dominant label and approaches one for evenly split grades.
pub fn LinguisticVariable::classify(
  self : LinguisticVariable,
  value : Double,
) -> Result[Classification, FuzzyError] {
  if self.sets.length() == 0 {
    return Err(NoLinguisticLabels(self.name))
  }
  let grades = self.fuzzify(value)
  let mut maximum = 0.0
  let mut sum = 0.0
  for grade in grades {
    if grade > maximum {
      maximum = grade
    }
    sum = sum + grade
  }
  if sum == 0.0 {
    return Err(NoLabelMatches(self.name))
  }
  let labels = self.strongest_labels(value, grades)
  // 1 - sum(p_i^2) = 2 sum_{j<i} p_i*p_j. The latter does not lose
  // minority labels when the largest normalized grade rounds to one.
  let mut pairs = 0.0
  let mut prefix = 0.0
  let mut index = 0
  while index < grades.length() {
    let probability = grades[index] / sum
    pairs = pairs + prefix * probability
    prefix = prefix + probability
    index = index + 1
  }
  let count = grades.length().to_double()
  let maximum_gini = 1.0 - 1.0 / count
  let ambiguity = if count <= 1.0 {
    0.0
  } else {
    and_min(1.0, 2.0 * pairs / maximum_gini)
  }
  Ok({ labels, maximum_grade: maximum, ambiguity, })
}

///|
/// A sampled interval where no label reaches a required membership threshold.
pub struct CoverageGap {
  start : Double
  end : Double
  sample_count : Int32
}

///|
/// Scan a variable's domain and return contiguous sampled regions with weak labels.
/// Gap endpoints are grid coordinates, not interpolated analytical boundaries.
pub fn LinguisticVariable::partition_gaps(
  self : LinguisticVariable,
  resolution : Int32,
  minimum_grade : Double,
) -> Result[Array[CoverageGap], FuzzyError] {
  if self.sets.length() == 0 {
    return Err(NoLinguisticLabels(self.name))
  }
  if resolution < 2 {
    return Err(InvalidResolution)
  }
  if !finite(minimum_grade) || minimum_grade <= 0.0 || minimum_grade > 1.0 {
    return Err(InvalidShape)
  }
  let gaps = Array()
  let axis = match uniform_axis(self.minimum, self.maximum, resolution) {
    Err(error) => return Err(error)
    Ok(axis) => axis
  }
  let mut gap_start = 0.0
  let mut gap_length = 0
  let mut index = 0
  while index < resolution {
    let x = axis[index]
    let mut strongest = 0.0
    for set in self.sets {
      let grade = set.membership(x)
      if grade > strongest {
        strongest = grade
      }
    }
    if strongest < minimum_grade {
      if gap_length == 0 {
        gap_start = x
      }
      gap_length = gap_length + 1
    } else if gap_length > 0 {
      gaps.push({
        start: gap_start,
        end: axis[index - 1],
        sample_count: gap_length,
      })
      gap_length = 0
    }
    index = index + 1
  }
  if gap_length > 0 {
    gaps.push({ start: gap_start, end: self.maximum, sample_count: gap_length, })
  }
  Ok(gaps)
}

///|
// Search the representable coordinates, not a fixed count of neighbours.
// Crossing zero once leaves at most 63 magnitude bits. The inside anchor
// remains valid throughout, even after severe cancellation near the origin.
fn inward_edge(
  outside : Double,
  inside : Double,
  valid : (Double) -> Bool,
) -> Double {
  let mut a = outside
  let mut b = inside
  for _ in 0..<64 {
    let mid = if (a < 0.0 && b > 0.0) || (b < 0.0 && a > 0.0) {
      0.0
    } else {
      let u = a.abs().reinterpret_as_int64()
      let v = b.abs().reinterpret_as_int64()
      let m = (u + (v - u) / 2L).reinterpret_as_double()
      if a < 0.0 || b < 0.0 {
        -m
      } else {
        m
      }
    }
    if mid == a || mid == b {
      break
    }
    if valid(mid) {
      b = mid
    } else {
      a = mid
    }
  }
  b
}

///|
// All linear terms share one coordinate system. In particular two opposing
// slopes cut at 1/3 can meet between Doubles. Never round each side inward
// independently when placing knots on the controller's analytic curve.
fn linear_contact(zero : Double, top : Double, h : Ratio) -> Double {
  let base = coordinate_ratio(zero)
  let point = (base + (coordinate_ratio(top) - base) * h).approx()
  if zero != top && point == zero && h.n > 0N {
    exterior_neighbor(zero, top > zero)
  } else {
    and_min(or_max(zero, top), or_max(and_min(zero, top), point))
  }
}

///|
// A normalized grade can be a recurring fraction even for a simple grid
// point. Restore a short coordinate only if it maps to exactly that grade;
// snapping by distance alone could also capture an adjacent input.
fn inverse_tick(
  zero : Double,
  plateau : Double,
  alpha : Double,
  crossing : Double,
) -> Double {
  let mut d = 1.0
  while d <= 1.0e15 && crossing.abs() * d <= 1.0e15 {
    let candidate = @math.round(crossing * d) / d
    if candidate == crossing {
      break
    }
    if candidate > and_min(zero, plateau) &&
      candidate < or_max(zero, plateau) &&
      ramp_pair(candidate, zero, plateau, false).0 == alpha {
      return candidate
    }
    d *= 10.0
  }
  crossing
}

///|
// Interpolate from the nearer endpoint. In particular, alpha=1 must return
// the declared plateau exactly, not two rounded values on opposite sides.
fn alpha_crossing(zero : Double, plateau : Double, alpha : Double) -> Double {
  if alpha == 1.0 {
    return plateau
  }
  if zero == plateau {
    return plateau
  }
  let crossing = if (zero < 0.0) != (plateau < 0.0) &&
    ramp_pair(0.0, zero, plateau, false).0 == alpha {
    0.0
  } else {
    linear_contact(zero, plateau, weight_ratio(alpha))
  }
  let crossing = inverse_tick(zero, plateau, alpha, crossing)
  // Select a representable closed boundary even when inversion rounds
  // back onto the foot or one step below the requested grade.
  let accepted = x => {
    x == plateau || (x != zero && ramp_pair(x, zero, plateau, false).0 >= alpha)
  }
  if accepted(crossing) {
    crossing
  } else {
    inward_edge(crossing, plateau, accepted)
  }
}

///|
// ln(h) - ln(1-h) loses the distance to the midpoint when the two
// logarithms nearly coincide. Use the same inverse for spans and cuts.
fn sigmoid_logit(h : Double) -> Double {
  if h >= 0.25 && h <= 0.75 {
    let t = (h - 0.5) * 2.0
    @math.ln_1p(t) - @math.ln_1p(-t)
  } else {
    @math.ln(h) - @math.ln_1p(-h)
  }
}

///|
// Correct small round-trip errors of exp/log in the inverse itself, not
// at the caller's clipping edge. A near-saturated tail can round to the
// same grade over a macroscopic interval. Keep its analytical crossing
// rather than inferring a new plateau from those equal rounded samples.
fn FuzzySet::inverse_edge(
  self : FuzzySet,
  x : Double,
  lower : Bool,
  alpha : Double,
) -> Double {
  if !finite(x) || alpha == 1.0 || (alpha == 0.5 && self.shape is Sigmoid(_, _)) {
    return x
  }
  let center = match self.shape {
    Gaussian(c, _) | Sigmoid(_, c) => c
    _ => return x
  }
  let limit = 1.7976931348623157e308
  let inside = if self.membership(center) >= alpha {
    center
  } else if lower {
    limit
  } else {
    -limit
  }
  if self.membership(inside) < alpha {
    return x
  }
  // Search one fixed monotone branch, not a fixed number of neighbours
  // around the inverse. Translation and cancellation can make the latter
  // window arbitrarily small. Nested acceptance predicates now give nested
  // closed cuts independently of the caller's clipping endpoints.
  let valid = v => self.membership(v) >= alpha
  // Where the complement has lost more than ten bits of relative
  // precision (or the grade is subnormal), equal rounded grades can span
  // a significant part of a tail. Keep the analytical limit on the
  // outside and only correct it inwards when it fails the forward test.
  let outside = if 1.0 - alpha < 0.0009765625 || alpha < 2.2250738585072014e-308 {
    x
  } else if lower {
    -limit
  } else {
    limit
  }
  if valid(outside) {
    outside
  } else {
    inward_edge(outside, inside, valid)
  }
}

///|
/// Compute a closed-form alpha-cut, clipped to caller-supplied domain bounds.
/// Alpha must be in (0, 1]; the interval is None if the set does not meet it.
pub fn FuzzySet::alpha_cut(
  self : FuzzySet,
  alpha : Double,
  minimum : Double,
  maximum : Double,
) -> Result[(Double, Double)?, FuzzyError] {
  self.cut(alpha, minimum, maximum, false)
}

///|
// A closed diagnostic boundary may move to a neighbouring representable
// point whose forward grade still passes. Such points are not extra width
// on the continuous plateau used by the maximum-based controller.
fn FuzzySet::cut(
  self : FuzzySet,
  alpha : Double,
  minimum : Double,
  maximum : Double,
  geometric : Bool,
) -> Result[(Double, Double)?, FuzzyError] {
  if !finite(alpha) || alpha <= 0.0 || alpha > 1.0 {
    return Err(InvalidShape)
  }
  if !finite(minimum) ||
    !finite(maximum) ||
    !finite(maximum - minimum) ||
    minimum >= maximum {
    return Err(EmptyDomain)
  }
  let interval = match self.shape {
    Triangle(left, peak, right) =>
      Some(
        (alpha_crossing(left, peak, alpha), alpha_crossing(right, peak, alpha)),
      )
    Trapezoid(left, shoulder_left, shoulder_right, right) =>
      Some(
        (
          alpha_crossing(left, shoulder_left, alpha),
          alpha_crossing(right, shoulder_right, alpha),
        ),
      )
    Singleton(value) => if alpha <= 1.0 { Some((value, value)) } else { None }
    Gaussian(center, spread) => {
      let factor = @math.pow(-2.0 * @math.ln(alpha), 0.5)
      let radius = spread * factor
      if finite(radius) {
        Some((center - radius, center + radius))
      } else {
        let half = spread * 0.5 * factor
        Some(((center * 0.5 - half) * 2.0, (center * 0.5 + half) * 2.0))
      }
    }
    Sigmoid(slope, center) =>
      if alpha == 1.0 {
        None
      } else {
        let logit = sigmoid_logit(alpha)
        let offset = logit / slope
        let crossing = if finite(offset) {
          center + offset
        } else {
          (center * 0.5 + logit * 0.5 / slope) * 2.0
        }
        if slope > 0.0 {
          Some((crossing, maximum))
        } else {
          Some((minimum, crossing))
        }
      }
    LeftShoulder(plateau_end, zero_start) =>
      Some((minimum, alpha_crossing(zero_start, plateau_end, alpha)))
    RightShoulder(zero_end, plateau_start) =>
      Some((alpha_crossing(zero_end, plateau_start, alpha), maximum))
  }
  match interval {
    None => Ok(None)
    Some((start, end)) => {
      let (start, end) = if geometric {
        (start, end)
      } else {
        match self.shape {
          Gaussian(_, _) =>
            (
              self.inverse_edge(start, true, alpha),
              self.inverse_edge(end, false, alpha),
            )
          Sigmoid(slope, _) =>
            if slope > 0.0 {
              (self.inverse_edge(start, true, alpha), end)
            } else {
              (start, self.inverse_edge(end, false, alpha))
            }
          _ => (start, end)
        }
      }
      // Compare a clipped peak in grade space before relying on an inverse
      // rounded through a different expression. Full-height cuts retain their
      // exact geometric definition even when a tail rounds to one.
      if alpha < 1.0 {
        let edge = match self.shape {
          Sigmoid(slope, _) => if slope > 0.0 { maximum } else { minimum }
          LeftShoulder(_, _) => minimum
          RightShoulder(_, _) => maximum
          Triangle(_, p, _)
          | Trapezoid(_, p, _, _)
          | Gaussian(p, _)
          | Singleton(p) => and_min(maximum, or_max(minimum, p))
        }
        let attainable = self.membership(edge)
        if attainable < alpha {
          return Ok(None)
        }
        // A linear inverse can round just beyond a clipped domain, even
        // though its endpoint attained the requested Double grade. Keep
        // that contact, without adding width to a controller plateau.
        if !geometric && (start > maximum || end < minimum) {
          match self.shape {
            Triangle(_, _, _)
            | Trapezoid(_, _, _, _)
            | LeftShoulder(_, _)
            | RightShoulder(_, _) => return Ok(Some((edge, edge)))
            _ => ()
          }
        }
      }
      let clipped_start = if start < minimum { minimum } else { start }
      let clipped_end = if end > maximum { maximum } else { end }
      if clipped_start > maximum ||
        clipped_end < minimum ||
        clipped_start > clipped_end {
        Ok(None)
      } else {
        Ok(Some((clipped_start, clipped_end)))
      }
    }
  }
}

///|
/// Evaluate one set for an ordered slice of crisp values.
pub fn FuzzySet::membership_many(
  self : FuzzySet,
  values : Array[Double],
) -> Array[Double] {
  let grades = Array()
  for value in values {
    grades.push(self.membership(value))
  }
  grades
}

///|
/// Fuzzify an ordered batch while preserving the variable's set ordering.
pub fn LinguisticVariable::fuzzify_many(
  self : LinguisticVariable,
  values : Array[Double],
) -> Array[Array[Double]] {
  let matrix = Array()
  for value in values {
    matrix.push(self.fuzzify(value))
  }
  matrix
}

///|
/// Evaluate a batch of independent input vectors with the Sugeno engine.
pub fn System::infer_sugeno_batch(
  self : System,
  samples : Array[Array[Double]],
) -> Result[Array[Array[Double]], FuzzyError] {
  let outputs = Array()
  for sample in samples {
    match self.infer_sugeno(sample) {
      Err(error) => return Err(error)
      Ok(values) => outputs.push(values)
    }
  }
  Ok(outputs)
}

///|
/// Evaluate a batch of independent input vectors with configured Mamdani inference.
pub fn System::infer_mamdani_batch(
  self : System,
  samples : Array[Array[Double]],
  resolution : Int32,
) -> Result[Array[Array[Double]], FuzzyError] {
  if resolution < 2 {
    return Err(InvalidResolution)
  }
  let outputs = Array()
  for sample in samples {
    match self.infer_mamdani(sample, resolution) {
      Err(error) => return Err(error)
      Ok(values) => outputs.push(values)
    }
  }
  Ok(outputs)
}

///|
/// Map a crisp domain value linearly to the unit interval without clamping.
pub fn LinguisticVariable::normalize(
  self : LinguisticVariable,
  value : Double,
) -> Result[Double, FuzzyError] {
  if !finite(value) || value < self.minimum || value > self.maximum {
    return Err(ValueOutsideDomain(self.name))
  }
  Ok(ramp_pair(value, self.minimum, self.maximum, false).0)
}

///|
/// Map a unit-interval value linearly into this variable's crisp domain.
pub fn LinguisticVariable::denormalize(
  self : LinguisticVariable,
  normalized : Double,
) -> Result[Double, FuzzyError] {
  if !finite(normalized) || normalized < 0.0 || normalized > 1.0 {
    return Err(ValueOutsideUnitInterval)
  }
  if normalized == 0.0 {
    return Ok(self.minimum)
  }
  if normalized == 1.0 {
    return Ok(self.maximum)
  }
  let x = unit_position(self.minimum, self.maximum, normalized)
  Ok(inverse_tick(self.minimum, self.maximum, normalized, x))
}

///|
/// Verify input count and that each crisp value lies within its declared domain.
pub fn System::validate_input(
  self : System,
  values : Array[Double],
) -> Result[Unit, FuzzyError] {
  if values.length() != self.inputs.length() {
    return Err(InputCount(self.inputs.length(), values.length()))
  }
  let mut index = 0
  while index < values.length() {
    let variable = self.inputs[index]
    if !finite(values[index]) ||
      values[index] < variable.minimum ||
      values[index] > variable.maximum {
      return Err(ValueOutsideDomain(variable.name))
    }
    index = index + 1
  }
  Ok(())
}

///|
/// Interpolate a sampled membership grade, returning None outside its axis.
pub fn SampledCurve::membership_at(
  self : SampledCurve,
  value : Double,
) -> Result[Double?, SampleError] {
  match validate_samples(self.axis, self.grades) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  if !finite(value) {
    return Err(NonIncreasingAxis)
  }
  if value < self.axis[0] || value > self.axis[self.axis.length() - 1] {
    return Ok(None)
  }
  for i in 0..<self.axis.length() {
    if value == self.axis[i] {
      return Ok(Some(self.grades[i]))
    }
    if value < self.axis[i] {
      let left = value - self.axis[i - 1]
      let right = self.axis[i] - value
      let span = self.axis[i] - self.axis[i - 1]
      let a = self.grades[i - 1]
      let b = self.grades[i]
      return Ok(
        Some(
          if left <= right {
            a + left / span * (b - a)
          } else {
            b + right / span * (a - b)
          },
        ),
      )
    }
  }
  Ok(Some(self.grades[self.grades.length() - 1]))
}

///|
// IEEE-754: finite values subtract from themselves to zero; NaN and infinities do not.
fn finite(value : Double) -> Bool {
  value - value == 0.0
}

///|
// Snapshot the sole mutable payload in a consequent, including direct enum construction.
fn snapshot_consequent(value : Consequent) -> Consequent {
  match value {
    SugenoLinear(name, bias, coefficients) =>
      SugenoLinear(name, bias, coefficients.copy())
    _ => value
  }
}

///|
fn validate_finite_inputs(
  inputs : Array[LinguisticVariable],
  values : Array[Double],
) -> Result[Unit, FuzzyError] {
  let mut index = 0
  while index < values.length() {
    if !finite(values[index]) {
      return Err(ValueOutsideDomain(inputs[index].name))
    }
    index = index + 1
  }
  Ok(())
}

///|
// Validate every knot before a public operation can return an interpolated or empty result.
fn validate_samples(
  axis : Array[Double],
  grades : Array[Double],
) -> Result[Unit, SampleError] {
  if axis.length() != grades.length() {
    return Err(SampleCountMismatch)
  }
  if axis.length() < 2 {
    return Err(TooFewSamples)
  }
  let mut index = 0
  while index < axis.length() {
    if !finite(axis[index]) {
      return Err(NonIncreasingAxis)
    }
    if index > 0 &&
      (axis[index] <= axis[index - 1] || !finite(axis[index] - axis[index - 1])) {
      return Err(NonIncreasingAxis)
    }
    if !finite(grades[index]) || grades[index] < 0.0 || grades[index] > 1.0 {
      return Err(GradeOutOfRange)
    }
    index = index + 1
  }
  Ok(())
}

///|
fn snapshot_variable(value : LinguisticVariable) -> LinguisticVariable {
  {
    name: value.name,
    minimum: value.minimum,
    maximum: value.maximum,
    sets: value.sets.copy(),
  }
}

///|
fn snapshot_rule(value : Rule) -> Rule {
  {
    antecedent: value.antecedent,
    consequent: snapshot_consequent(value.consequent),
    weight: value.weight,
  }
}
