import RcCreation
import RcCreationAppleUI
import RcWireOperations
import Testing

private let documentSide = 100.0
private let halfOpacity = 0.5

/// Two ways to write one colour, by UIKit's numbers.
private enum EqualColors: CaseIterable {
  case primaryAndLabel, secondaryAndSecondaryLabel
  /// 0.6 at half is 0.3.
  case secondaryAndTertiaryLabel
  /// A `.primary` inside the faded level is that level.
  case nestedLevelAndSecondaryLabel
  case readLevelAndSecondary

  /// The foreground both are drawn in.
  private var foregroundAround: RemoteColor? {
    switch self {
    case .primaryAndLabel, .secondaryAndSecondaryLabel, .secondaryAndTertiaryLabel: nil
    case .nestedLevelAndSecondaryLabel: .secondary.opacity(halfOpacity)
    case .readLevelAndSecondary: .secondary
    }
  }

  private func colors(read: RemoteColor) -> [RemoteColor] {
    switch self {
    case .primaryAndLabel: [.primary.opacity(halfOpacity), .label.opacity(halfOpacity)]
    case .secondaryAndSecondaryLabel:
      [.secondary.opacity(halfOpacity), .secondaryLabel.opacity(halfOpacity)]
    case .secondaryAndTertiaryLabel: [.secondary.opacity(halfOpacity), .tertiaryLabel]
    case .nestedLevelAndSecondaryLabel: [.primary, .secondaryLabel.opacity(halfOpacity)]
    case .readLevelAndSecondary: [read.opacity(halfOpacity), .secondary.opacity(halfOpacity)]
    }
  }

  /// A document whose content gets the two colours, in this order or the other one.
  func document(
    isReversed: Bool, _ content: @escaping @Sendable (RemoteColor, RemoteColor) -> AnyRemoteView
  ) -> RemoteDocument {
    let painted = AnyRemoteView(
      RemoteEnvironmentReader { environment in
        let colors = self.colors(read: environment.foregroundStyle)
        return isReversed ? content(colors[1], colors[0]) : content(colors[0], colors[1])
      })
    return RemoteDocument(width: documentSide, height: documentSide) {
      if let foregroundAround {
        RemoteHStack { painted }.foregroundStyle(foregroundAround)
      } else {
        painted
      }
    }
  }
}

/// Equal colours are written once, however the author came to them.
@Suite struct RemoteLabelLevelSharedColorTests {
  @Test(arguments: EqualColors.allCases, [false, true])
  private func twoTextsInEqualColorsShareOneColorTheme(colors: EqualColors, isReversed: Bool)
    throws
  {
    let document = colors.document(isReversed: isReversed) { first, second in
      AnyRemoteView(
        RemoteVStack {
          RemoteText("First").foregroundStyle(first)
          RemoteText("Second").foregroundStyle(second)
        })
    }

    #expect(try count(of: .colorTheme, in: document) == 1)
  }

  @Test(arguments: EqualColors.allCases, [false, true])
  private func alternatingFillsInEqualColorsShareOnePaint(colors: EqualColors, isReversed: Bool)
    throws
  {
    let document = colors.document(isReversed: isReversed) { first, second in
      AnyRemoteView(
        RemoteCanvas { context, size in
          for color in [first, second, first, second] {
            context.fill(.rect(size.bounds), with: color)
          }
        })
    }

    #expect(try count(of: .colorTheme, in: document) == 1)
    #expect(try count(of: .paintData, in: document) == 1)
  }

  private func count(of opCode: OpCode, in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.count { $0.opCode == opCode }
  }
}
