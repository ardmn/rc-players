import Testing

@testable import RcNativePlayerCore

/// Wire decoding and runtime evaluation tests for AndroidX alpha26
/// `PropertyBundleModifierOperation` (95) and `PropertyBundleLookupOperation` (96).
struct NativeSwiftPropertyBundleTests {
  private typealias Op = NativeSwiftWireOpcode
  private typealias Key = NativeSwiftPropertyKey

  @Test func propertyBundleDecodeLookupAndMutation() throws {
    let writer = Writer()
    writer.header(width: 200, height: 200)
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.layoutBox).int(10).int(-1).int(0).int(0)
    // PropertyBundleModifierOperation (version=0, bundleId=1, parentBundleId=-1, count=2)
    writer.u8(Op.modifierPropertyBundle)
      .int(Key.wireVersion).int(1).int(-1).int(2)
      .int(Key.focused).int(1)
      .int(Key.pressed).int(0)
    // Self lookup inside Box -> outputID 50
    writer.u8(Op.propertyBundleLookup)
      .int(Key.wireVersion).int(50).int(Key.selfComponentID).int(Key.focused).int(-1)
    // LayoutContent (componentID=11) with self lookup -> resolves parent Box (10)
    writer.u8(Op.layoutContent).int(11)
    writer.u8(Op.propertyBundleLookup)
      .int(Key.wireVersion).int(51).int(Key.selfComponentID).int(Key.pressed).int(99)
    writer.u8(Op.containerEnd)  // end LayoutContent
    writer.u8(Op.containerEnd)  // end Box
    // Explicit lookup by componentID=10 for missing key -> defaultValue=77
    writer.u8(Op.propertyBundleLookup)
      .int(Key.wireVersion).int(52).int(10).int(Key.canFocus).int(77)
    // Explicit lookup for unknown componentID=999 -> defaultValue=88
    writer.u8(Op.propertyBundleLookup)
      .int(Key.wireVersion).int(53).int(999).int(Key.focused).int(88)
    writer.u8(Op.containerEnd)  // end Root

    let session = try NativeSwiftDocumentSession.open(data: writer.data)
    _ = try session.snapshot()

    #expect(session.integers[50] == 1)
    #expect(session.integers[51] == 0)
    #expect(session.integers[52] == 77)
    #expect(session.integers[53] == 88)

    #expect(session.setComponentProperty(componentID: 10, propertyID: Key.pressed, value: 1))
    #expect(session.componentProperty(componentID: 10, propertyID: Key.pressed) == 1)
    _ = try session.snapshot()
    #expect(session.integers[51] == 1)
  }

  @Test func propertyBundleRejectsBadVersionAndEnforcesEntryCap() throws {
    let badVersion = Writer()
    badVersion.header(width: 100, height: 100)
    badVersion.u8(Op.layoutRoot).int(1)
    badVersion.u8(Op.modifierPropertyBundle).int(1).int(0).int(-1).int(0)
    badVersion.u8(Op.containerEnd)
    #expect(throws: Error.self) {
      _ = try NativeSwiftDocumentSession.open(data: badVersion.data)
    }

    let badCount = Writer()
    badCount.header(width: 100, height: 100)
    badCount.u8(Op.layoutRoot).int(1)
    badCount.u8(Op.modifierPropertyBundle).int(0).int(0).int(-1).int(Key.maxEntries + 1)
    badCount.u8(Op.containerEnd)
    #expect(throws: Error.self) {
      _ = try NativeSwiftDocumentSession.open(data: badCount.data)
    }

    let empty = Writer()
    empty.header(width: 100, height: 100)
    empty.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: empty.data)
    for key in 0..<Key.maxEntries {
      #expect(session.setComponentProperty(componentID: 10, propertyID: key, value: key * 2))
    }
    #expect(!session.setComponentProperty(componentID: 10, propertyID: 9999, value: 1))
    #expect(session.setComponentProperty(componentID: 10, propertyID: 0, value: 123))
    #expect(session.componentProperty(componentID: 10, propertyID: 0, defaultValue: -1) == 123)
  }

  @Test func propertyBundleLookupInsideConditionalBody() throws {
    let writer = Writer()
    writer.header(width: 200, height: 200)
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.layoutBox).int(10).int(-1).int(0).int(0)
    writer.u8(Op.modifierPropertyBundle)
      .int(Key.wireVersion).int(1).int(-1).int(1)
      .int(Key.focused).int(1)
    // True conditional (0 == 0) holding a SELF propertyBundleLookup
    writer.u8(Op.conditionalOperations).u8(NativeSwiftConditionalType.equal).float(0).float(0)
    writer.u8(Op.propertyBundleLookup)
      .int(Key.wireVersion).int(50).int(Key.selfComponentID).int(Key.focused).int(-1)
    writer.u8(Op.containerEnd)  // end conditional
    writer.u8(Op.containerEnd)  // end Box
    writer.u8(Op.containerEnd)  // end Root

    let session = try NativeSwiftDocumentSession.open(data: writer.data)
    _ = try session.snapshot()
    #expect(session.integers[50] == 1)
  }
}
