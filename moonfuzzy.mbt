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
  match self.shape {
    Triangle(a, b, c) =>
      if value < a || value > c {
        0.0
      } else if value == b {
        1.0
      } else if value < b {
        (value - a) / (b - a)
      } else {
        (c - value) / (c - b)
      }
    Trapezoid(a, b, c, d) =>
      if value < a || value > d {
        0.0
      } else if value >= b && value <= c {
        1.0
      } else if value < b {
        (value - a) / (b - a)
      } else {
        (d - value) / (d - c)
      }
    Singleton(x) => if value == x { 1.0 } else { 0.0 }
    Gaussian(center, spread) => {
      let z = gaussian_z(value, center, spread)
      @math.exp(-0.5 * z * z)
    }
    Sigmoid(slope, center) => logistic(sigmoid_z(value, center, slope))
    LeftShoulder(plateau_end, zero_start) =>
      if value <= plateau_end {
        1.0
      } else if value >= zero_start {
        0.0
      } else {
        (zero_start - value) / (zero_start - plateau_end)
      }
    RightShoulder(zero_end, plateau_start) =>
      if value <= zero_end {
        0.0
      } else if value >= plateau_start {
        1.0
      } else {
        (value - zero_end) / (plateau_start - zero_end)
      }
  }
}

///|
// A finite pair can have an unrepresentable difference. Scale the two
// terms separately only in that case, retaining ordinary close differences.
fn gaussian_z(x : Double, center : Double, spread : Double) -> Double {
  let d = x - center
  if finite(d) {
    d / spread
  } else {
    x / spread - center / spread
  }
}

///|
fn sigmoid_z(x : Double, center : Double, slope : Double) -> Double {
  let d = x - center
  if finite(d) {
    d * slope
  } else {
    x * slope - center * slope
  }
}

///|
fn logistic(z : Double) -> Double {
  if z >= 0.0 {
    let e = @math.exp(-z)
    1.0 - e / (1.0 + e)
  } else {
    let e = @math.exp(z)
    e / (1.0 + e)
  }
}

///|
// Evaluate small complements directly instead of subtracting a rounded 1.
fn FuzzySet::complement(self : FuzzySet, x : Double) -> Double {
  match self.shape {
    Sigmoid(slope, center) => logistic(-sigmoid_z(x, center, slope))
    Gaussian(center, spread) => {
      let z = gaussian_z(x, center, spread)
      -@math.expm1(-0.5 * z * z)
    }
    Triangle(a, b, _) if x > a && x < b => (b - x) / (b - a)
    Triangle(_, b, c) if x > b && x < c => (x - b) / (c - b)
    Trapezoid(a, b, _, _) | RightShoulder(a, b) if x > a && x < b =>
      (b - x) / (b - a)
    Trapezoid(_, _, c, d) | LeftShoulder(c, d) if x > c && x < d =>
      (x - c) / (d - c)
    _ => 1.0 - self.membership(x)
  }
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
  // Keep the absorbing element 1 exact, without erasing small unions.
  if left + right <= 1.0 {
    // The rounded sum may already equal the larger input. Subtracting
    // the product must never lower the union below either operand.
    or_max(or_max(left, right), left + right - left * right)
  } else if left >= right {
    left + (1.0 - left) * right
  } else {
    right + (1.0 - right) * left
  }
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
  loss : Double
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
  // Negations travel to the leaves. Each outermost run of the same
  // operator reduces a contiguous suffix once, independent of parentheses.
  // The explicit stack also handles long chains without host recursion.
  let todo : Array[(Antecedent, Bool, Bool?, Int32)] = [(node, false, None, -1)]
  let results : Array[(Double, Double, Double)] = []
  let exact = -1.0 / 0.0
  while !todo.is_empty() {
    let (current, inverted, parent, start) = todo.pop().unwrap()
    match current {
      Is(name, label) => {
        let i = match find_variable(variables, name) {
          None => return Err(MissingInput(name))
          Some(i) => i
        }
        let set = match find_set(variables[i], label) {
          None => return Err(MissingSet(name, label))
          Some(set) => set
        }
        let g = if inverted {
          set.complement(values[i])
        } else {
          set.membership(values[i])
        }
        let loss = if !log_loss || g != 1.0 {
          exact
        } else if inverted {
          set.log_membership(values[i])
        } else {
          set.log_complement(values[i])
        }
        results.push((g, loss, 0.0))
      }
      Not(child) => todo.push((child, !inverted, parent, -1))
      And(left, right) | Or(left, right) => {
        let is_and = if connective is Maximum {
          inverted
        } else {
          (current is And(_, _)) != inverted
        }
        if start < 0 {
          if parent != Some(is_and) {
            todo.push((current, inverted, parent, results.length()))
          }
          todo.push((right, inverted, Some(is_and), -1))
          todo.push((left, inverted, Some(is_and), -1))
        } else {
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
                0.0,
              )
            } else if combine_grade(acc.0, other.0, Minimum, is_and) == other.0 {
              acc = other
            }
          }
          results.push(acc)
        }
      }
    }
  }
  let (raw, loss, tail) = results[0]
  let weighted = if tail == 0.0 || weight == 1.0 {
    raw * weight
  } else {
    combine_precise((raw, tail), (weight, 0.0), true).0
  }
  Ok({ raw, weighted, loss, })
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
  firing_loss : Double
  plateau : (Double, Double)?
  top : PeakSpan?
  omit : Bool
  grades : Array[Double]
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
  let grade = self.set.membership(x)
  match implication {
    MinimumImplication =>
      match self.plateau {
        Some((lo, hi)) if x >= lo && x <= hi => self.firing
        _ => clipped_height(self.firing, grade, unit)
      }
    ProductImplication => self.firing * grade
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
// A cut is at zero + h*(top-zero). Retain this representation for area
// comparisons: translating a shape can round its two cuts differently.
priv struct MassKnot {
  skip : Bool
  incoming : Double
  outgoing : Double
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
) -> (Double, Double) {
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
  (grade, if column.length() > 1 { -1.0 } else { rank })
}

///|
fn MassSweep::advance(
  self : MassSweep,
  terms : Array[OutputTerm],
  axis : Array[Double],
  grades : Array[Double],
  point : Int32,
  best : Double,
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
  let (incoming, before) = if rising {
    self.side_limit(terms, x, true, implication, aggregation, unit)
  } else {
    (grades[point], best)
  }
  let (outgoing, after) = if falling {
    self.side_limit(terms, x, false, implication, aggregation, unit)
  } else {
    (grades[point], best)
  }
  // A ramp ending under a vertical wall still reaches its left limit.
  // Close that run before beginning the independent outgoing one. This
  // prevents the artificial exterior neighbor from splitting the ramp.
  for j, term in terms {
    let enters = self.ranks[j] == before && !(rising && term.vertical(x, true))
    let exits = self.ranks[j] == after && !(falling && term.vertical(x, false))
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
  if point > 0 {
    let prev = self.knots[point - 1]
    let continuous = prev.incoming == grades[point - 1] &&
      prev.outgoing == grades[point - 1]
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
  let activations = match self.activations(values) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  let outputs = Array()
  let contributions = Array()
  for output in self.outputs {
    let base_axis = match
      uniform_axis(output.minimum, output.maximum, resolution) {
      Err(error) => return Err(error)
      Ok(axis) => axis
    }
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
          let plateau = if level == 1.0 &&
            !firing_loss.is_inf() &&
            implication is MinimumImplication {
            near_unit_cut(set, output, firing_loss)
          } else {
            maximum_interval(set, output, level, implication, defuzzification)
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
              base_axis.push(left)
              base_axis.push(right)
            }
            if defuzzification is MeanOfMaximum {
              let peak = consequent_peak(
                set, output, firing, firing_loss, implication, plateau, unit,
              )
              if peak.height > 0.0 {
                top = Some(peak.span)
                peaks.push(peak)
                base_axis.push(peak.span.lo)
                base_axis.push(peak.span.hi)
              }
            }
          }
          let grades = Array()
          terms.push({
            set,
            firing,
            firing_loss,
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
    base_axis.sort()
    let axis = Array()
    for x in base_axis {
      if axis.length() == 0 || x > axis[axis.length() - 1] {
        axis.push(x)
      }
    }
    let aggregate_grades = Array::make(axis.length(), 0.0)
    // Only a non-saturating, multi-rule probability union needs sampled
    // maximization. Keep its complement to distinguish rounded unit grades.
    let sampled_union = defuzzification is MeanOfMaximum &&
      aggregation is ProbabilisticAggregation &&
      peaks.length() > 1 &&
      !peaks.iter().any(p => p.height == 1.0 && p.log_loss.is_inf())
    let samples = Array()
    // S(a,b) = 1 - (1-a)(1-b) is associative over reals but not in
    // floating point. Reduce each column in a canonical order, not rule
    // order: one rounding bit can otherwise pick a different winning peak.
    let column = Array()
    let losses = Array()
    let shortfalls = Array()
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
          samples.push(union_sample(column, losses, shortfalls, common))
        }
      }
      aggregate_grades[point] = grade
      if defuzzification is Bisector {
        // A probability union of overlapping terms is not a linear ramp.
        let surface = if aggregation is ProbabilisticAggregation &&
          column.length() > 1 {
          -1.0
        } else {
          best
        }
        mass.advance(
          terms, axis, aggregate_grades, point, surface, implication, tiny, aggregation,
          unit,
        )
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
// Include intrinsic support/peak/plateau landmarks of active consequents. The
// requested uniform base grid remains intact; inactive rules cannot refine it.
fn add_shape_knots(
  axis : Array[Double],
  shape : MembershipShape,
  minimum : Double,
  maximum : Double,
) -> Unit {
  let knots = match shape {
    Triangle(a, b, c) => polygon_knots(a, b, b, c)
    Trapezoid(a, b, c, d) => polygon_knots(a, b, c, d)
    Singleton(x) => polygon_knots(x, x, x, x)
    Gaussian(center, _) | Sigmoid(_, center) => {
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
      let mut i = 1
      while i <= 1024 {
        let distance = step * i.to_double()
        points.push(center - distance)
        points.push(center + distance)
        if i >= 40 && shape is Gaussian(_, _) {
          break
        }
        i = if i < 8 { i + 1 } else { i * 2 }
      }
      points
    }
    LeftShoulder(a, b) | RightShoulder(a, b) => [a, b]
  }
  for x in knots {
    if finite(x) && x >= minimum && x <= maximum {
      axis.push(x)
    }
  }
}

///|
// A minimum cap strictly below one may round to one. Compute the narrow
// plateau from its log deficit rather than treating it as an exact unit cut.
fn near_unit_cut(
  set : FuzzySet,
  output : LinguisticVariable,
  loss : Double,
) -> (Double, Double)? {
  let min = output.minimum
  let max = output.maximum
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
      // sqrt(2*delta) is accurate to a rounding step in this range.
      let radius = spread * (@math.exp(0.5 * loss) * 1.4142135623730951)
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
// The closed cut describes where a rule reaches its firing strength.
// Product implication scales the natural top instead of clipping it.
fn maximum_interval(
  set : FuzzySet,
  output : LinguisticVariable,
  firing : Double,
  implication : Implication,
  strategy : Defuzzification,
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
    match set.alpha_cut(level, output.minimum, output.maximum) {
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
  left : Double
  right : Double
}

///|
fn span_of(lo : Double, hi : Double) -> PeakSpan {
  { lo, hi, left: 0.0, right: 0.0, }
}

///|
fn PeakSpan::intersection(self : PeakSpan, p : PeakSpan) -> PeakSpan {
  let left = if self.lo == p.lo {
    or_max(self.left, p.left)
  } else if self.lo > p.lo {
    self.left
  } else {
    p.left
  }
  let right = if self.hi == p.hi {
    and_min(self.right, p.right)
  } else if self.hi < p.hi {
    self.right
  } else {
    p.right
  }
  { lo: or_max(self.lo, p.lo), hi: and_min(self.hi, p.hi), left, right, }
}

///|
// Recover the low bits of a clipped linear boundary relative to its
// public coordinate. The expansion avoids both cancellation near zero
// and a lost sub-ulp interval after translating the same ramp.
fn cut_offset(
  zero : Double,
  top : Double,
  h : Double,
  delta : Double,
  x : Double,
) -> Double {
  if h == 1.0 {
    return top - x + (zero - top) * delta
  }
  let parts = Array()
  balance_add(parts, zero)
  balance_add(parts, -x)
  balance_product(parts, top, h)
  balance_product(parts, -zero, h)
  let mut offset = 0.0
  for part in parts {
    offset = offset + part
  }
  offset
}

///|
fn peak_span(
  set : FuzzySet,
  output : LinguisticVariable,
  h : Double,
  loss : Double,
  lo : Double,
  hi : Double,
) -> PeakSpan {
  if h == 1.0 && loss.is_inf() {
    return span_of(lo, hi)
  }
  let delta = if h == 1.0 { @math.exp(loss) } else { 1.0 - h }
  let (left, right) = match set.shape {
    Triangle(a, b, d) =>
      (cut_offset(a, b, h, delta, lo), cut_offset(d, b, h, delta, hi))
    Trapezoid(a, b, c, d) =>
      (cut_offset(a, b, h, delta, lo), cut_offset(d, c, h, delta, hi))
    LeftShoulder(a, b) => (0.0, cut_offset(b, a, h, delta, hi))
    RightShoulder(a, b) => (cut_offset(a, b, h, delta, lo), 0.0)
    Gaussian(center, spread) => {
      let radius = if h == 1.0 {
        spread * (@math.exp(0.5 * loss) * 1.4142135623730951)
      } else {
        spread * @math.pow(-2.0 * @math.ln(h), 0.5)
      }
      (center - lo - radius, center - hi + radius)
    }
    _ => (0.0, 0.0)
  }
  let left = if !finite(left) ||
    (lo == output.minimum && left < 0.0) ||
    (lo == output.maximum && left > 0.0) {
    0.0
  } else {
    left
  }
  let right = if !finite(right) ||
    (hi == output.maximum && right > 0.0) ||
    (hi == output.minimum && right < 0.0) {
    0.0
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
    Gaussian(center, spread) => {
      let z = gaussian_z(x, center, spread)
      -0.5 * z * z
    }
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
  set : FuzzySet,
  output : LinguisticVariable,
  firing : Double,
  firing_loss : Double,
  implication : Implication,
  cut : (Double, Double)?,
  unit : Double,
) -> PeakRegion {
  // An attained height has zero deficit, i.e. log(0) = -infinity.
  let exact = -1.0 / 0.0
  if cut is Some((lo, hi)) {
    let span = if implication is MinimumImplication && unit == 1.0 {
      peak_span(set, output, firing, firing_loss, lo, hi)
    } else {
      span_of(lo, hi)
    }
    return { height: firing, log_loss: @math.ln(firing) + firing_loss, span, }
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
    ProductImplication => firing * grade
  }
  // A rounded 1 is not an attained 1 (e.g. a sigmoid tail). Compare
  // representable deficits before treating two such maxima as equal.
  let log_loss = if grade == 1.0 {
    @math.ln(firing) +
    implied_loss(firing_loss, set.log_complement(x), implication)
  } else if implication is ProductImplication {
    @math.ln(height) + firing_loss
  } else {
    exact
  }
  { height, log_loss, span: span_of(x, x), }
}

///|
// Measure the union of the winning closed intervals, not the sum of their
// lengths. If they are all points, each distinct coordinate has one vote.
fn region_mean(regions : Array[PeakSpan]) -> Double {
  regions.sort_by((a, b) => {
    if a.lo == b.lo {
      a.left.compare(b.left)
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
      if next.lo > last.hi || (next.lo == last.hi && next.left > last.right) {
        break
      }
      if next.hi > last.hi || (next.hi == last.hi && next.right > last.right) {
        last = next
      }
      i = i + 1
    }
    let width = last.hi - start + (last.right - first.left)
    if width > 0.0 {
      let mid = start + (first.left + 0.5 * width)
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
}

///|
// S(u,g) = u*(1-g)+g. Keep the low bits of the product and sum for
// ranking only: rounding a column to Double can merge two distant peaks.
// The public trace still uses the ordinary probability-union reduction.
fn union_sample(
  column : Array[Double],
  losses : Array[Double],
  shortfalls : Array[Double],
  span : PeakSpan,
) -> UnionSample {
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
  { height, residue, log_loss, span, }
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
) -> Result[Double, SampleError] {
  if !(strategy is MeanOfMaximum) {
    return sampled_value(axis, grades, strategy, mass_knots)
  }
  let regions = Array()
  let mut peak = 0.0
  let mut best_log_loss = 0.0
  if samples.length() == 0 {
    // max_i f_i reaches its maximum on the union of all winning regions.
    // A probabilistic union reaches one exactly where some rule reaches one.
    for p in peaks {
      if p.height > peak || (p.height == peak && p.log_loss < best_log_loss) {
        peak = p.height
        best_log_loss = p.log_loss
        regions.clear()
      }
      if p.height == peak && p.log_loss == best_log_loss {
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
    // Even several rules can share one true maximizer. A neighboring
    // sample rounded to the same height must not stretch it into a plateau.
    // Each left endpoint is already an axis knot; include it just once.
    for i, sample in samples {
      if sample.compare_peak(best) == 0 {
        if sample.span.lo > sample.span.hi ||
          (
            sample.span.lo == sample.span.hi &&
            sample.span.left > sample.span.right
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
      if samples[i].compare_peak(best) == 0 {
        let start = axis[i]
        while i + 1 < grades.length() && samples[i + 1].compare_peak(best) == 0 {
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
  let step = (maximum - minimum) / (resolution - 1).to_double()
  let mut index = 0
  while index < resolution {
    let x = if index == 0 {
      minimum
    } else if index == resolution - 1 {
      maximum
    } else {
      minimum + index.to_double() * step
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
fn linear_value(
  bias : Double,
  coefficients : Array[Double],
  values : Array[Double],
) -> Double {
  // Separate very large and very small products. A common divisor based
  // only on the coefficients can still overflow on large inputs, and can
  // erase an ordinary term when the large products cancel. 2^544 on both
  // factors leaves enough headroom even for Int32.MAX products of MAX_VALUE.
  let power = 5.758609657015292e163
  let mut large = (0.0, 0.0)
  let mut middle = (0.0, 0.0)
  let mut small = (0.0, 0.0)
  if bias.abs() > 1.0e290 {
    large = (bias / power / power, 0.0)
  } else {
    middle = (bias, 0.0)
  }
  for i, x in values {
    let a = coefficients[i]
    let product = a * x
    if product.abs() > 1.0e290 {
      large = compensated_add(large, a / power * (x / power))
    } else if product.abs() < 1.0e-290 && a != 0.0 && x != 0.0 {
      small = compensated_add(small, a * power * (x * power))
    } else {
      middle = compensated_add(middle, product)
    }
  }
  let normal = middle.0 + middle.1
  if large.0 + large.1 != 0.0 {
    let combined = compensated_add(large, normal / power / power)
    (combined.0 + combined.1) * power * power
  } else if normal.abs() < 1.0e-100 {
    let combined = compensated_add(small, normal * power * power)
    (combined.0 + combined.1) / power / power
  } else {
    normal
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
    let mean = (sum.0 + sum.1) / total * unit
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
      Ok(grade) =>
        result.push({
          rule_index: index,
          antecedent_grade: grade.raw,
          weighted_grade: grade.weighted,
        })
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
  sampled_value(axis, grades, strategy, [])
}

///|
fn sampled_value(
  axis : Array[Double],
  grades : Array[Double],
  strategy : Defuzzification,
  mass_knots : Array[MassKnot],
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
      area_bisector(axis, grades, first, last, maximum, extent, mass_knots)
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
  let sx = x * 134217729.0
  let sy = y * 134217729.0
  let a = sx - (sx - x)
  let b = sy - (sy - y)
  let low = (x - a) * (y - b) - (p - a * b - (x - a) * b - a * (y - b))
  balance_add(parts, low)
  balance_add(parts, p)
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
  let parts = Array()
  // First subtract every trapezoid, then add twice each prefix. The
  // highest remaining component decides the sign; exact zero wins early.
  for pass in 0..<2 {
    let factor = if pass == 0 { -sy } else { 2.0 * sy }
    let mut start = first
    for end in (first + 1)..<(last + 1) {
      if end < last && !mass_knots.is_empty() && mass_knots[end].skip {
        continue
      }
      let previous = if parts.is_empty() {
        0.0
      } else {
        parts[parts.length() - 1]
      }
      let (width, tail) = compensated_add(
        (axis[end] * sx, 0.0),
        -axis[start] * sx,
      )
      let a = (if mass_knots.is_empty() {
          grades[start]
        } else {
          mass_knots[start].outgoing
        }) *
        factor
      let b = (if mass_knots.is_empty() {
          grades[end]
        } else {
          mass_knots[end].incoming
        }) *
        factor
      balance_product(parts, width, a)
      balance_product(parts, width, b)
      balance_product(parts, tail, a)
      balance_product(parts, tail, b)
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
              balance_product(parts, shift, a)
              balance_product(parts, shift, b)
            }
          }
        }
      }
      if pass == 1 {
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
  let mut total = 0.0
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
    total = total + strongest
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
    average_strength: total / samples.length().to_double(),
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
// Interpolate from the nearer endpoint. In particular, alpha=1 must return
// the declared plateau exactly, not two rounded values on opposite sides.
fn alpha_crossing(zero : Double, plateau : Double, alpha : Double) -> Double {
  if alpha == 1.0 {
    return plateau
  }
  let crossing = if alpha == 0.5 && finite(zero + plateau) {
    (zero + plateau) * 0.5
  } else if (zero < 0.0) != (plateau < 0.0) {
    // Avoid losing the low bits of the span when crossing zero.
    (1.0 - alpha) * zero + alpha * plateau
  } else if alpha > 0.5 {
    plateau + (1.0 - alpha) * (zero - plateau)
  } else {
    zero + alpha * (plateau - zero)
  }
  // No positive cut can contain a zero-grade foot. Round inward only if
  // interpolation collapsed onto that foot; vertical sides stay closed.
  if crossing == zero && zero != plateau {
    exterior_neighbor(zero, plateau > zero)
  } else {
    crossing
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
        let logit = @math.ln(alpha) - @math.ln_1p(-alpha)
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
        if start >= maximum || end <= minimum {
          return Ok(Some((edge, edge)))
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
  Ok((value - self.minimum) / (self.maximum - self.minimum))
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
  Ok(self.minimum + normalized * (self.maximum - self.minimum))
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
