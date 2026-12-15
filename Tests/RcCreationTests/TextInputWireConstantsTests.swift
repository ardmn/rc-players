import RcWireOperations
import Testing

@testable import RcNativePlayerCore

/// The native player's `TextInputLayout` attribute ids and opcode are the ones the Swift writer
/// puts on the wire (generated from the operation schema).
@Suite struct TextInputWireConstantsTests {
  @Test func attributeIDsMatchTheWriter() {
    typealias Writer = TextInputLayout.SparseParameterID
    typealias Player = NativeSwiftTextInputAttribute
    #expect(Writer.keyboardType == Player.keyboardType.rawValue)
    #expect(Writer.imeAction == Player.imeAction.rawValue)
    #expect(Writer.inputFlags == Player.inputFlags.rawValue)
    #expect(Writer.maxLength == Player.maxLength.rawValue)
    #expect(Writer.filter == Player.filter.rawValue)
    #expect(Writer.hintId == Player.hintID.rawValue)
    #expect(Writer.contentType == Player.contentType.rawValue)
  }

  @Test func theOpcodeMatchesTheWriter() {
    #expect(Int(TextInputLayout.opCode.rawValue) == NativeSwiftWireOpcode.layoutTextInput)
  }
}
