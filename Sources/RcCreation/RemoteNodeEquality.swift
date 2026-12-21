/// A node of any kind, so one walk compares a string tree that holds a number or a condition.
private enum EitherNode {
  case integer(RemoteInt.Node)
  case float(RemoteFloat.Node)
  case string(RemoteString.Node)
}

extension RemoteInt.Node {
  /// Whether `other` is the same tree. Written with an explicit stack: the synthesized `==` of an
  /// `indirect enum` recurses once per level, so two equal sums of about 650 terms overflow a
  /// 512 KiB stack in Debug.
  func isSameTree(as other: Self) -> Bool { areSameTree(.integer(self), .integer(other)) }
}

extension RemoteFloat.Node {
  /// Whether `other` is the same tree, without recursion; see ``RemoteInt/Node/isSameTree(as:)``.
  func isSameTree(as other: Self) -> Bool { areSameTree(.float(self), .float(other)) }
}

extension RemoteString.Node {
  /// Whether `other` is the same tree, without recursion; see ``RemoteInt/Node/isSameTree(as:)``.
  func isSameTree(as other: Self) -> Bool { areSameTree(.string(self), .string(other)) }
}

private func areSameTree(_ lhs: EitherNode, _ rhs: EitherNode) -> Bool {
  var pending = [(lhs, rhs)]
  while let (left, right) = pending.popLast() {
    guard let operands = operandPairs(left, right) else { return false }
    pending.append(contentsOf: operands)
  }
  return true
}

/// The pairs of operands to compare next when `lhs` and `rhs` agree apart from them, none for a
/// leaf, or `nil` when they differ in kind, operator or leaf value.
private func operandPairs(_ lhs: EitherNode, _ rhs: EitherNode) -> [(EitherNode, EitherNode)]? {
  switch (lhs, rhs) {
  case (.integer(let left), .integer(let right)):
    switch (left, right) {
    case (.floatView(let left), .floatView(let right)): [(.float(left), .float(right))]
    case (.byID(let left), .byID(let right)): [(.integer(left), .integer(right))]
    case (.unary(let leftOperator, let left), .unary(let rightOperator, let right)):
      leftOperator == rightOperator ? [(.integer(left), .integer(right))] : nil
    case (
      .binary(let leftOperator, let left1, let left2),
      .binary(let rightOperator, let right1, let right2)
    ):
      leftOperator == rightOperator
        ? [(.integer(left1), .integer(right1)), (.integer(left2), .integer(right2))] : nil
    case (.floatView, _), (.byID, _), (.unary, _), (.binary, _): nil
    // A leaf has no operands; it equals another node only when that is the same leaf.
    default: left == right ? [] : nil
    }
  case (.float(let left), .float(let right)):
    switch (left, right) {
    case (.integerView(let left), .integerView(let right)): [(.integer(left), .integer(right))]
    case (.unary(let leftOperator, let left), .unary(let rightOperator, let right)):
      leftOperator == rightOperator ? [(.float(left), .float(right))] : nil
    case (
      .binary(let leftOperator, let left1, let left2),
      .binary(let rightOperator, let right1, let right2)
    ):
      leftOperator == rightOperator
        ? [(.float(left1), .float(right1)), (.float(left2), .float(right2))] : nil
    case (.integerView, _), (.unary, _), (.binary, _): nil
    default: left == right ? [] : nil
    }
  case (.string(let left), .string(let right)):
    switch (left, right) {
    case (
      .number(let leftNumber, let leftIntegerDigits, let leftDecimals, let leftZeroPadded),
      .number(let rightNumber, let rightIntegerDigits, let rightDecimals, let rightZeroPadded)
    ):
      leftIntegerDigits == rightIntegerDigits && leftDecimals == rightDecimals
        && leftZeroPadded == rightZeroPadded ? [(.float(leftNumber), .float(rightNumber))] : nil
    case (.concatenation(let left1, let left2), .concatenation(let right1, let right2)):
      [(.string(left1), .string(right1)), (.string(left2), .string(right2))]
    case (
      .select(let leftCondition, let leftIfTrue, let leftIfFalse),
      .select(let rightCondition, let rightIfTrue, let rightIfFalse)
    ):
      [
        (.integer(leftCondition), .integer(rightCondition)),
        (.string(leftIfTrue), .string(rightIfTrue)),
        (.string(leftIfFalse), .string(rightIfFalse)),
      ]
    case (.number, _), (.concatenation, _), (.select, _): nil
    default: left == right ? [] : nil
    }
  case (.integer, _), (.float, _), (.string, _): nil
  }
}
