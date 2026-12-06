import Foundation
import RcCreationSwiftUI
import RcNativePlayerCore
import RcWireOperations
import Testing

@Suite struct SwiftUIThemeParityTests {
  @Test func colorThemeDeclaresTheAndroidXOperationProfile() throws {
    let adaptiveThemeProfile: Int64 = 0x200
    let color = RemoteColor.adaptive(light: .black, dark: .white)
    let adaptive = RemoteDocument(width: 24, height: 24) { color }
    let fixed = RemoteDocument(width: 24, height: 24) { RemoteColor.black }
    let adaptiveWire = try WireDocument.load(from: adaptive.encode())
    let fixedWire = try WireDocument.load(from: fixed.encode())

    #expect(adaptiveWire.minorVersion == HeaderConstants.defaultMinorVersion)
    #expect(adaptiveWire.capabilities == adaptiveThemeProfile)
    #expect(adaptiveWire.operations.contains { if case .colorTheme = $0 { true } else { false } })
    #expect(fixedWire.capabilities == 0)
    #expect(!fixedWire.properties.contains { $0.key == HeaderProperty.docProfiles })
  }

  @Test func hostColorChangesTheInheritedThemeWithoutChangingAnOverride() throws {
    let initialTrack: UInt32 = 0xFF12_3456
    let updatedTrack: UInt32 = 0xFF56_3412
    let overrideTrack: UInt32 = 0xFF32_1678
    let track = RemoteVariable("app.toggle.track", default: RemoteColorValue.hex(0x123456))
    let theme = RemoteAppleTheme(toggleOn: .variable(track))
    let override = RemoteAppleTheme(toggleOn: .hex(0x321678))
    let document = RemoteDocument(width: 240, height: 120) {
      RemoteVStack(spacing: 8) {
        RemoteToggle("Inherited", isOn: RemoteVariable("inherited", default: true))
        RemoteToggle("Override", isOn: RemoteVariable("override", default: true))
          .appleTheme(override)
      }
      .appleTheme(theme)
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))

    let firstFrame = visibleNodes(try session.snapshot().root)
    let before = firstFrame.compactMap(\.backgroundARGB)
    #expect(before.contains(initialTrack))
    #expect(before.contains(overrideTrack))

    #expect(session.setColor(updatedTrack, for: track.name))
    let updatedFrame = visibleNodes(try session.snapshot().root)
    let after = updatedFrame.compactMap(\.backgroundARGB)
    #expect(after.contains(updatedTrack))
    #expect(after.contains(overrideTrack))
    #expect(!after.contains(initialTrack))

    let clickable = updatedFrame.filter(\.isClickable)
    #expect(clickable.compactMap { $0.accessibility?.stateDescription } == ["On", "On"])
    let inheritedToggle = try #require(clickable.first)
    _ = try session.click(componentID: inheritedToggle.componentID, timeSeconds: 0)
    let afterTap = visibleNodes(try session.snapshot().root).filter(\.isClickable)
    #expect(afterTap.compactMap { $0.accessibility?.stateDescription } == ["Off", "On"])
  }

  @Test func anAdaptiveThemeRoleFollowsThePlayersAppearance() throws {
    let lightTrack: UInt32 = 0xFF12_3456
    let darkTrack: UInt32 = 0xFF43_6587
    let theme = RemoteAppleTheme(toggleOn: .adaptive(light: .hex(0x123456), dark: .hex(0x436587)))
    let document = RemoteDocument(width: 240, height: 70) {
      RemoteToggle("Adaptive", isOn: RemoteVariable("selected", default: true)).appleTheme(theme)
    }
    let session = try NativeSwiftDocumentSession.open(data: Data(document.encode()))

    session.setRequestedTheme(NativeSwiftTheme.light)
    #expect(
      try visibleNodes(session.snapshot().root).compactMap(\.backgroundARGB).contains(lightTrack))
    session.setRequestedTheme(NativeSwiftTheme.dark)
    #expect(
      try visibleNodes(session.snapshot().root).compactMap(\.backgroundARGB).contains(darkTrack))
  }

  private func visibleNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    guard node.visibility == NativeSwiftVisibility.visible else { return [] }
    return [node] + node.children.flatMap(visibleNodes)
  }
}
