import RcWireOperations

extension RemoteWriter {
  /// The operation `action` writes, or `nil` for a write SwiftUI drops.
  func operation(_ action: RemoteAction) throws(RemoteEncodingError) -> WireOperation? {
    switch action.kind {
    case .host(let id):
      return .hostAction(HostAction(actionId: try Self.int32(id)))
    case .hostNamed(let name, let value):
      let nameID = textID(ByteExactText(name))
      let type: Int32
      let valueID: Int32
      switch value {
      case .none: (type, valueID) = (HostNamedAction.noneType, IdEncoding.noId)
      case .float(let float):
        (type, valueID) = (HostNamedAction.floatType, try floatID(float))
        if hasParts { try Self.refuseParts(of: float.node) }
      case .int(let int): (type, valueID) = (HostNamedAction.intType, try intID(int))
      case .string(let string):
        (type, valueID) = (HostNamedAction.stringType, try stringID(string))
        if hasParts { try Self.refuseParts(of: string.node) }
      }
      return .hostNamedAction(HostNamedAction(textId: nameID, type: type, valueId: valueID))
    case .setDouble(let variable, let value):
      return .valueFloatChangeActionOperation(
        ValueFloatChangeActionOperation(
          targetValueId: try floatID(RemoteFloat(variable).node),
          value: try Self.finite(Float(value))))
    case .setInt(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(
          targetValueId: try intID(variable), value: try Self.int32(value)))
    case .setVisibility(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(targetValueId: try intID(variable), value: value.wire))
    case .setBool(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(
          targetValueId: try intID(RemoteBool(variable).int.node), value: value ? 1 : 0))
    case .toggle(let variable):
      let current = RemoteBool(variable)
      return .valueIntegerExpressionChangeActionOperation(
        ValueIntegerExpressionChangeActionOperation(
          targetValueId: Self.longID(try intID(current.int.node)),
          valueExpressionId: Self.longID(try intID((!current).int.node))))
    case .setDoubleTo(let variable, let value):
      return try floatChange(of: RemoteFloat(variable).node, to: value)
    case .setFloatState(let target, let newValue):
      return try floatChange(of: target, to: newValue)
    case .setIntTo(let variable, let value):
      let target = try intID(variable)
      if case .constant(let constant) = value.node {
        return .valueIntegerChangeActionOperation(
          ValueIntegerChangeActionOperation(targetValueId: target, value: try Self.int32(constant)))
      }
      return .valueIntegerExpressionChangeActionOperation(
        ValueIntegerExpressionChangeActionOperation(
          targetValueId: Self.longID(target),
          valueExpressionId: Self.longID(try intExpressionID(value.node)))
      )
    case .setString(let variable, let value):
      return try stringChange(of: RemoteString(variable).node, to: value)
    case .setStringState(let target, let newText):
      return try stringChange(of: target, to: newText)
    case .droppedStateWrite:
      return nil
    }
  }

  private func floatID(_ value: RemoteFloat) throws(RemoteEncodingError) -> Int32 {
    try floatID(value.node)
  }
}
