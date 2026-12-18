import Testing

@testable import RcNativePlayerCore

/// Measure version 5 (AndroidX `LayoutManager.COMPOSITIONAL_MEASURE`) is what `CoreDocument` uses
/// when the header declares no `FEATURE_MEASURE_VERSION`, and it reads a component's modifiers as
/// a chain, so the snapshot keeps them in declaration order.
struct NativeSwiftMeasureVersionTests {
  private typealias Op = NativeSwiftWireOpcode

  /// A box with `width(50)`, `widthIn(100, 200)`, `padding(4)` and a required height constraint.
  private static func document(measureVersion: Int?) -> Writer {
    let writer = Writer()
    if let measureVersion {
      writer.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(3)
      writer.u16(NativeSwiftHeaderKey.documentWidth).u16(4).int(400)
      writer.u16(NativeSwiftHeaderKey.documentHeight).u16(4).int(400)
      writer.u16(NativeSwiftHeaderKey.featureMeasureVersion).u16(4).int(measureVersion)
    } else {
      writer.header(width: 400, height: 400)
    }
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.layoutBox).int(5).int(-1).int(1).int(1)
    writer.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(50)
    writer.u8(Op.modifierWidthIn).float(100).float(200)
    writer.u8(Op.modifierPadding).float(4).float(4).float(4).float(4)
    let requiredVertical = NativeSwiftDimensionConstraintType.requiredVertical
    writer.u8(Op.modifierDimensionConstraints).u8(requiredVertical).float(10).float(-1)
    writer.u8(Op.layoutContent).int(-1).u8(Op.containerEnd)
    writer.u8(Op.containerEnd).u8(Op.containerEnd)
    return writer
  }

  private static func box(_ writer: Writer) throws -> NativeSwiftNodeSnapshot {
    try #require(
      try NativeSwiftDocumentSession.open(data: writer.data).snapshot().root.node(
        withComponentID: 5))
  }

  @Test func aDocumentThatDeclaresNoVersionMeasuresCompositionally() throws {
    #expect(
      try Self.box(Self.document(measureVersion: nil)).measureVersion
        == NativeSwiftMeasureVersion.compositional)
  }

  @Test func aDeclaredVersionIsKept() throws {
    for version in NativeSwiftMeasureVersion.legacy...NativeSwiftMeasureVersion.compositional {
      #expect(try Self.box(Self.document(measureVersion: version)).measureVersion == version)
    }
  }

  /// `defaultMeasureVersion`: the host picks the version of a document that declares none.
  @Test func theHostDefaultAppliesOnlyWhenTheDocumentDeclaresNone() throws {
    func version(declared: Int?, hostDefault: Int?) throws -> (session: Int, snapshot: Int) {
      let session = try NativeSwiftDocumentSession.open(
        data: Self.document(measureVersion: declared).data)
      if let hostDefault { session.setDefaultMeasureVersion(hostDefault) }
      let box = try #require(try session.snapshot().root.node(withComponentID: 5))
      return (session.effectiveMeasureVersion, box.measureVersion)
    }
    let legacy = NativeSwiftMeasureVersion.enforceConstraints
    let compositional = NativeSwiftMeasureVersion.compositional

    // No key 17: the host's default, 5 unless it says otherwise.
    #expect(try version(declared: nil, hostDefault: nil) == (compositional, compositional))
    #expect(try version(declared: nil, hostDefault: legacy) == (legacy, legacy))
    // An explicit key 17 always wins over the host's default.
    #expect(try version(declared: legacy, hostDefault: compositional) == (legacy, legacy))
    #expect(
      try version(declared: compositional, hostDefault: legacy) == (compositional, compositional))
    // A value that names no measure version is ignored.
    #expect(try version(declared: nil, hostDefault: 9) == (compositional, compositional))
    #expect(try version(declared: nil, hostDefault: -1) == (compositional, compositional))
  }

  @Test func theHostDefaultReachesASnapshotAlreadyTakenAndADetachedCopy() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.document(measureVersion: nil).data)
    _ = try session.snapshot()
    session.setDefaultMeasureVersion(NativeSwiftMeasureVersion.enforceConstraints)
    let box = try #require(try session.snapshot().root.node(withComponentID: 5))
    #expect(box.measureVersion == NativeSwiftMeasureVersion.enforceConstraints)
    #expect(
      session.detachedCopy().effectiveMeasureVersion
        == NativeSwiftMeasureVersion.enforceConstraints)
  }

  @Test func aPreparedDocumentReportsWhetherItDeclaresAVersion() throws {
    #expect(
      try NativeSwiftPreparedDocument.decode(data: Self.document(measureVersion: nil).data)
        .declaredMeasureVersion == nil)
    #expect(
      try NativeSwiftPreparedDocument.decode(data: Self.document(measureVersion: 4).data)
        .declaredMeasureVersion == 4)
  }

  @Test func theModifiersAreKeptInDeclarationOrder() throws {
    let box = try Self.box(Self.document(measureVersion: nil))

    #expect(
      box.layoutModifiers == [
        .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 50),
        .constraint(horizontal: true, required: false, minimum: 100, maximum: 200),
        .padding(left: 4, top: 4, right: 4, bottom: 4),
        .constraint(horizontal: false, required: true, minimum: 10, maximum: -1),
      ])
    // The collapsed fields earlier versions read are unchanged: the first width wins.
    #expect(box.widthValue == 50)
  }

  /// `fillMaxWidth()` writes its fraction as a NaN with no id (`Utils.isNanId` is false), which
  /// AndroidX's `clampFillFraction` reads as the whole axis — not as a read of variable 0.
  @Test func aFillWithAnUnsetFractionTakesTheWholeAxis() throws {
    let writer = Writer()
    writer.header(width: 400, height: 400)
    writer.u8(Op.layoutRoot).int(1)
    writer.u8(Op.layoutBox).int(5).int(-1).int(1).int(1)
    writer.u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill)
      .float(Float.nan)
    writer.u8(Op.layoutContent).int(-1).u8(Op.containerEnd)
    writer.u8(Op.containerEnd).u8(Op.containerEnd)

    #expect(
      try Self.box(writer).layoutModifiers == [
        .dimension(horizontal: true, type: NativeSwiftDimensionType.fill, value: 1)
      ])
  }
}
