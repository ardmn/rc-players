import Testing

@testable import RcCreation

/// A view tree and its environment hold and copy many lengths and colours, so the usual ones need
/// no memory of their own to be copied.
@Suite struct RemoteValueStorageSpaceTests {
  private static let numbers: [Float] = [
    0, -0, 1, 0.5, 16, -273.15, .infinity, .leastNonzeroMagnitude, .greatestFiniteMagnitude, .nan,
  ]

  @Test(arguments: numbers)
  func aConstantNumberIsHeldInPlace(number: Float) {
    let length = RemoteFloat(number)

    let storedBits = withUnsafeBytes(of: length) { $0.loadUnaligned(as: UInt32.self) }

    #expect(storedBits == number.bitPattern)
  }

  private static let colours: [RemoteColor] = [
    .fixed(.hex(0x3D5AFE)), .adaptive(light: .black, dark: .white), .secondary,
    RemoteColor(RemoteVariable("accent", default: .blue)),
    RemoteColor(RemoteVariable("accent", default: .blue)).opacity(0.5),
  ]

  @Test(arguments: colours)
  func aColourIsOneReference(colour: RemoteColor) {
    #expect(MemoryLayout.size(ofValue: colour) == MemoryLayout<UnsafeRawPointer>.size)
  }
}
