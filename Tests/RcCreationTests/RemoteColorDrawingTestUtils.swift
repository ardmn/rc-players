import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

// The parts of an ARGB word.
let maxChannel = 255.0
let rgbMask: UInt32 = 0x00FF_FFFF
let alphaShift: UInt32 = 24

/// AndroidX `Utils.toARGB` rounds a channel to its byte by adding a half and truncating.
private let byteRounding: Float = 0.5

/// The theme the host asks the player for.
enum Appearance: CaseIterable, Sendable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }
}

/// Where a colour under test is drawn.
enum ColorUsage: CaseIterable, Sendable {
  case foregroundStyle, background, view
}

@RemoteViewBuilder func colorSubject(_ color: RemoteColor, as usage: ColorUsage) -> some RemoteView
{
  switch usage {
  case .foregroundStyle: RemoteText("text").foregroundStyle(color)
  case .background: RemoteText("text").background(color)
  case .view: color.frame(width: 10, height: 10)
  }
}

/// A document drawing `color`, under `container` as the foreground style when there is one.
func colorDocument(
  _ color: RemoteColor, as usage: ColorUsage, in container: RemoteColor? = nil
) -> RemoteDocument {
  RemoteDocument(width: 100, height: 100) {
    if let container {
      RemoteVStack { colorSubject(color, as: usage) }.foregroundStyle(container)
    } else {
      RemoteVStack { colorSubject(color, as: usage) }
    }
  }
}

extension NativeSwiftDocumentSession {
  /// The one colour the subject is drawn in.
  func drawnColor(as usage: ColorUsage) throws -> UInt32 {
    let nodes = try flatten(snapshot().root)
    let colors =
      usage == .foregroundStyle
      ? nodes.compactMap(\.text?.colorARGB) : nodes.compactMap(\.backgroundARGB)
    try #require(colors.count == 1)
    return colors[0]
  }
}

/// The byte a wire colour keeps for a channel between 0 and 1.
func channelByte(_ channel: Double) -> UInt32 {
  UInt32(Float(channel) * Float(maxChannel) + byteRounding)
}

func expectColor(
  _ argb: UInt32, rgb: UInt32, opacity: Double, _ context: Comment,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  #expect(argb >> alphaShift == channelByte(opacity), context, sourceLocation: sourceLocation)
  // A clear colour has no visible hue to compare.
  if opacity > 0 {
    #expect(argb & rgbMask == rgb, context, sourceLocation: sourceLocation)
  }
}
