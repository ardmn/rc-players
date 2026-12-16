#if canImport(UIKit)
  import Foundation
  import ObjectiveC
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A document view tells VoiceOver its elements changed exactly when the list it publishes as
  /// `accessibilityElements` (the objects, in order) differs from the list it published last.
  @MainActor @Suite struct NativeAccessibilityAnnouncementTests {
    typealias Identity = NativeComponentViewIdentityTests
    typealias Op = NativeSwiftWireOpcode

    /// `AccessibleComponent.Mode.MERGE`'s ordinal (SET, CLEAR_AND_SET, MERGE), the byte
    /// `CoreSemantics.write` stores: the component merges and hides its descendants.
    static let semanticModeMerge = 2

    /// The box that merges its text child's semantics, its text child, and the string it shows.
    static let mergingBoxID = 60
    static let mergedTextID = 61
    static let shownStringID = 62
    /// The text component that no ancestor merges.
    static let plainTextID = 63
    /// The string an image draw's content description reads.
    static let imageDescriptionID = 64
    static let firstImageDescription = "x"
    static let secondImageDescription = "y"
    /// An empty string: a text showing it gives its merging ancestor no label.
    static let noText = ""
    static let firstText = "a"
    static let secondText = "b"

    /// Two click areas, each with its description string.
    static let doorAreaID = 70
    static let windowAreaID = 71
    static let doorLabelID = 72
    static let windowLabelID = 73
    static let doorLabel = "Door"
    static let windowLabel = "Window"
    /// The side of each click area; they sit side by side from the document's origin.
    static let clickAreaSide: Float = 20
    /// `ClickArea`'s metadata text id when there is none.
    static let noMetadataID = 0
    /// The metadata a click reports for an area with ``noMetadataID``.
    static let noMetadata = ""
    static let doorArea = (id: doorAreaID, labelID: doorLabelID, label: doorLabel)
    static let windowArea = (id: windowAreaID, labelID: windowLabelID, label: windowLabel)
    /// How many frames a test moves its click areas for.
    static let framesOfMotion = 3
    /// The door's area relabelled with the window's description.
    static let doorAreaReadingWindow = (id: doorAreaID, labelID: windowLabelID, label: windowLabel)

    /// The integer the described box's visibility reads.
    static let visibilityVariableID = 74
    /// A plain box in documents that list no element.
    static let plainBoxID = 75

    // MARK: - Documents

    /// A text component `id` showing string `stringID`, which draws that string `extraDrawnTexts`
    /// more times, so it shows `1 + extraDrawnTexts` text labels.
    static func textComponent(
      into wire: NativeTestWire, id: Int, showing stringID: Int, text: String,
      extraDrawnTexts: Int
    ) {
      // TextLayout: component, animation, text, colour, size, style, weight, family, alignment,
      // overflow, maximum lines (as `NativeTestWire.text(id:reading:)` writes it).
      wire.u8(Op.layoutText).int(id).int(0).int(stringID).int(NativeTestDocuments.opaqueBlack)
      wire.float(Identity.textSize).int(0).float(Identity.normalFontWeight).int(-1).int(1).int(1)
        .int(1)
      for _ in 0..<extraDrawnTexts {
        // DrawText: text, start, end, context start, context end, x, y, right to left.
        wire.u8(Op.drawText).int(stringID).int(0).int(text.utf16.count).int(0)
          .int(text.utf16.count).float(0).float(0).u8(0)
      }
      wire.end()
    }

    /// A box that merges its descendants (no description, no role) around a text showing `text`,
    /// which draws it `extraDrawnTexts` more times.
    static func mergingBox(text: String, extraDrawnTexts: Int = 0) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.u8(Op.dataText).int(shownStringID).utf8(text)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(mergingBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(NativeTestWire.noContentDescriptionID)
        .u8(Identity.noSemanticRole).int(NativeTestWire.noContentDescriptionID)
        .int(NativeTestWire.noContentDescriptionID).u8(semanticModeMerge).u8(1).u8(0)
      wire.u8(Op.layoutContent).int(mergingBoxID + Identity.contentIDOffset)
      textComponent(
        into: wire, id: mergedTextID, showing: shownStringID, text: text,
        extraDrawnTexts: extraDrawnTexts)
      // Closes the content, the box and the root.
      wire.end(3)
      return wire.data
    }

    /// A text showing `text` under no merging ancestor, drawing it `extraDrawnTexts` more times.
    static func plainText(_ text: String, extraDrawnTexts: Int = 0) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.u8(Op.dataText).int(shownStringID).utf8(text)
      wire.beginRoot()
      textComponent(
        into: wire, id: plainTextID, showing: shownStringID, text: text,
        extraDrawnTexts: extraDrawnTexts)
      wire.end()
      return wire.data
    }

    /// An image component that also draws its bitmap described as `description`, or undescribed
    /// when nil.
    static func imageWithADraw(describedAs description: String?) throws -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      if let description { wire.u8(Op.dataText).int(imageDescriptionID).utf8(description) }
      wire.inlinePNG(
        id: Identity.bitmapID, try Identity.redPNG(), width: Identity.bitmapSide,
        height: Identity.bitmapSide)
      wire.beginRoot()
      wire.u8(Op.layoutImage).int(Identity.imageComponentID).int(NativeTestWire.noAnimationID)
        .int(Identity.bitmapID).int(NativeSwiftImageScaleType.fillBounds).float(1)
      // `NativeTestWire.drawBitmapScaled` with a content description: image, source, destination,
      // scale type, scale factor, description.
      wire.u8(Op.drawBitmapScaled).int(Identity.bitmapID)
      let wholeBitmap: [Float] = [0, 0, Float(Identity.bitmapSide), Float(Identity.bitmapSide)]
      for edge in wholeBitmap + Identity.impulseRect { wire.float(edge) }
      wire.int(NativeSwiftImageScaleType.fillBounds).float(1)
        .int(description == nil ? NativeTestWire.noContentDescriptionID : imageDescriptionID)
      // Closes the image component and the root.
      wire.end(2)
      return wire.data
    }

    /// A plain box and the document-level click areas `areas`, side by side in this order from
    /// slot `firstSlot` (slots are ``clickAreaSide`` wide); the areas at the indices in `collapsed`
    /// have no width.
    static func clickAreas(
      _ areas: [(id: Int, labelID: Int, label: String)], firstSlot: Int = 0,
      collapsed: Set<Int> = []
    ) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      for (index, area) in areas.enumerated() {
        wire.u8(Op.dataText).int(area.labelID).utf8(area.label)
        let left = Float(firstSlot + index) * clickAreaSide
        let width = collapsed.contains(index) ? 0 : clickAreaSide
        // ClickArea: id, description, left, top, right, bottom, metadata.
        wire.u8(Op.clickArea).int(area.id).int(area.labelID).float(left).float(0)
          .float(left + width).float(clickAreaSide).int(noMetadataID)
      }
      wire.beginRoot()
      wire.box(id: plainBoxID, size: Identity.boxSide)
      wire.end()
      return wire.data
    }

    /// The box ``Identity/tappableBoxID`` described as ``Identity/boxLabel``, its visibility
    /// `visibility`.
    static func describedBox(visibility: Int) -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.u8(Op.dataText).int(Identity.labelTextID).utf8(Identity.boxLabel)
      wire.u8(Op.dataInt).int(visibilityVariableID).int(visibility)
      wire.beginRoot()
      wire.u8(Op.layoutBox).int(Identity.tappableBoxID).int(NativeTestWire.noAnimationID).int(1)
        .int(1)
      // Content description, role, no text, no state description, mode, enabled, not clickable.
      wire.u8(Op.accessibilitySemantics).int(Identity.labelTextID).u8(Identity.noSemanticRole)
        .int(NativeTestWire.noContentDescriptionID).int(NativeTestWire.noContentDescriptionID)
        .u8(Identity.semanticModeSet).u8(1).u8(0)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Identity.boxSide)
      }
      wire.u8(Op.modifierVisibility).int(visibilityVariableID)
      wire.u8(Op.layoutContent).int(Identity.tappableBoxID + Identity.contentIDOffset)
      // Closes the content, the box and the root.
      wire.end(3)
      return wire.data
    }

    /// The card's and the button's click metadata.
    static let cardMetadataID = 76
    static let cardMetadata = "open://card"
    static let buttonMetadataID = 77
    static let buttonMetadata = "open://button"

    /// A card area (``doorAreaID``) over the whole document and, inside it, a button area
    /// (`buttonAreaID`) one slot from the corner, so the button's centre is also on the card.
    static func buttonAreaOnACardArea(buttonAreaID: Int = windowAreaID) -> Data {
      let side = Float(Identity.documentSide)
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      for (id, text) in [
        (doorLabelID, doorLabel), (windowLabelID, windowLabel), (cardMetadataID, cardMetadata),
        (buttonMetadataID, buttonMetadata),
      ] {
        wire.u8(Op.dataText).int(id).utf8(text)
      }
      // ClickArea: id, description, left, top, right, bottom, metadata.
      wire.u8(Op.clickArea).int(doorAreaID).int(doorLabelID).float(0).float(0).float(side)
        .float(side).int(cardMetadataID)
      let (near, far) = (clickAreaSide, clickAreaSide * 2)
      wire.u8(Op.clickArea).int(buttonAreaID).int(windowLabelID).float(near).float(near)
        .float(far).float(far).int(buttonMetadataID)
      wire.beginRoot()
      wire.box(id: plainBoxID, size: Identity.boxSide)
      wire.end()
      return wire.data
    }

    /// A root holding one plain box: nothing for VoiceOver.
    static func plainBox() -> Data {
      let wire = NativeTestWire()
      wire.header(width: Identity.documentSide, height: Identity.documentSide)
      wire.beginRoot()
      wire.box(id: plainBoxID, size: Identity.boxSide)
      wire.end()
      return wire.data
    }

    // MARK: - Showing and observing

    /// A laid-out document view, its registry, and its announcements.
    @MainActor struct Shown {
      let view: NativeDocumentView
      let registry: RemoteComposeNativeCustomComponentRegistry
      let announcements: Identity.AnnouncementLog
      let clicks: Identity.ClickLog
      /// The announcements the construction and first layout made.
      let announcementsAtConstruction: Int

      var announcementsSinceConstruction: Int {
        announcements.count - announcementsAtConstruction
      }

      /// Updates the view in place to `data`'s first frame, standing for a later frame of the shown
      /// document; returns whether the view accepted it.
      func update(to data: Data) async throws -> Bool {
        try await Identity.update(view, toBytes: data, customComponents: registry)
      }

      /// Updates the view in place to `data`'s first frame and leaves it waiting for its next
      /// layout, as a frame the player installs does; returns whether the view accepted it.
      func updateBeforeLayout(to data: Data) async throws -> Bool {
        let document = try await Identity.firstFrameModel(of: data)
        return view.update(
          document: document, resources: try resourceStore(of: document),
          customComponents: registry)
      }
    }

    static func show(_ data: Data) async throws -> Shown {
      let registry = RemoteComposeNativeCustomComponentRegistry()
      let announcements = Identity.AnnouncementLog()
      let clicks = Identity.ClickLog()
      let view = try await Identity.documentView(
        showing: data, customComponents: registry, announcements: announcements, clicks: clicks)
      return Shown(
        view: view, registry: registry, announcements: announcements, clicks: clicks,
        announcementsAtConstruction: announcements.count)
    }

    /// The objects the view publishes for VoiceOver, in order.
    static func published(_ view: NativeDocumentView) -> [NSObject] {
      (view.accessibilityElements ?? []).compactMap { $0 as? NSObject }
    }

    /// Whether `first` and `second` hold the same objects in the same order.
    static func isSameList(_ first: [NSObject], _ second: [NSObject]) -> Bool {
      first.count == second.count && zip(first, second).allSatisfy { $0 === $1 }
    }

    /// What VoiceOver reads for each published object: a `UILabel` with no explicit label reads its
    /// text, which UIKit only exposes as `accessibilityLabel` while an assistive technology runs.
    static func labels(_ view: NativeDocumentView) -> [String] {
      published(view).compactMap { $0.accessibilityLabel ?? ($0 as? UILabel)?.text }
    }

    // MARK: - A. Semantics

    @Test func aMergingBoxWhoseTextAppearsBecomesAnElementAndAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.mergingBox(text: Self.noText))
      try #require(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")

      let accepted = try await shown.update(to: Self.mergingBox(text: Identity.boxLabel))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Identity.boxLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aMergingBoxWhoseTextDisappearsStopsBeingAnElementAndAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.mergingBox(text: Identity.boxLabel))
      try #require(Self.labels(shown.view) == [Identity.boxLabel], "\(Self.labels(shown.view))")

      let accepted = try await shown.update(to: Self.mergingBox(text: Self.noText))

      #expect(accepted)
      #expect(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func addingAContentDescriptionAnnouncesOnce() async throws {
      let shown = try await Self.show(Identity.box(isDescribed: false))

      let accepted = try await shown.update(to: Identity.box(isDescribed: true))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Identity.boxLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func removingAContentDescriptionAnnouncesOnce() async throws {
      let shown = try await Self.show(Identity.box(isDescribed: true))
      try #require(Self.labels(shown.view) == [Identity.boxLabel])

      let accepted = try await shown.update(to: Identity.box(isDescribed: false))

      #expect(accepted)
      #expect(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")
      #expect(shown.announcementsSinceConstruction == 1)
    }

    // MARK: - B. Image descriptions

    @Test func anImageDrawGainingADescriptionAnnouncesOnce() async throws {
      let shown = try await Self.show(try Self.imageWithADraw(describedAs: nil))
      try #require(!Self.labels(shown.view).contains(Self.firstImageDescription))

      let accepted = try await shown.update(
        to: try Self.imageWithADraw(describedAs: Self.firstImageDescription))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.firstImageDescription])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func anImageDrawLosingItsDescriptionAnnouncesOnce() async throws {
      let shown = try await Self.show(
        try Self.imageWithADraw(describedAs: Self.firstImageDescription))
      try #require(Self.labels(shown.view) == [Self.firstImageDescription])

      let accepted = try await shown.update(to: try Self.imageWithADraw(describedAs: nil))

      #expect(accepted)
      #expect(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func anImageDrawWhoseDescriptionChangesAnnouncesNothing() async throws {
      let shown = try await Self.show(
        try Self.imageWithADraw(describedAs: Self.firstImageDescription))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.firstImageDescription])

      let accepted = try await shown.update(
        to: try Self.imageWithADraw(describedAs: Self.secondImageDescription))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.secondImageDescription])
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    // MARK: - C. Texts under a merging ancestor

    @Test func aSecondTextUnderAMergingBoxAnnouncesNothing() async throws {
      let shown = try await Self.show(Self.mergingBox(text: Identity.boxLabel))
      let before = Self.published(shown.view)
      try #require(!before.isEmpty, "the merging box lists no element")

      let accepted = try await shown.update(
        to: Self.mergingBox(text: Identity.boxLabel, extraDrawnTexts: 1))

      #expect(accepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    @Test func aTextFewerUnderAMergingBoxAnnouncesNothing() async throws {
      let shown = try await Self.show(
        Self.mergingBox(text: Identity.boxLabel, extraDrawnTexts: 1))
      let before = Self.published(shown.view)
      try #require(!before.isEmpty, "the merging box lists no element")

      let accepted = try await shown.update(to: Self.mergingBox(text: Identity.boxLabel))

      #expect(accepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    // MARK: - D. Texts under no merging ancestor

    @Test func aSecondDrawnTextListsANewLabelAndAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.plainText(Self.firstText))
      try #require(
        Self.labels(shown.view) == [Self.firstText], "published: \(Self.published(shown.view))")

      let accepted = try await shown.update(to: Self.plainText(Self.firstText, extraDrawnTexts: 1))

      #expect(accepted)
      #expect(Self.published(shown.view).count == 2, "\(Self.labels(shown.view))")
      #expect(Self.labels(shown.view).contains(Self.firstText))
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aTextWhoseContentChangesKeepsItsElementAndAnnouncesNothing() async throws {
      let shown = try await Self.show(Self.plainText(Self.firstText))
      let before = Self.published(shown.view)
      try #require(
        Self.labels(shown.view) == [Self.firstText], "published: \(Self.published(shown.view))")

      let accepted = try await shown.update(to: Self.plainText(Self.secondText))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.secondText])
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    // MARK: - E. Reorder

    /// A same-tree update cannot reorder component elements, so the reorder swaps click areas.
    @Test func swappingTwoClickAreasAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea, Self.windowArea]))
      try #require(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])

      let accepted = try await shown.update(to: Self.clickAreas([Self.windowArea, Self.doorArea]))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.windowLabel, Self.doorLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    // MARK: - F. Helpers rebuilt, same list

    @Test func aDrawingOnlyFrameKeepsTheListAndAnnouncesNothing() async throws {
      let shown = try await Identity.engineAndView(frameAt: Identity.beforeTheImpulse)
      let before = Self.published(shown.view)
      let announcementsBefore = shown.announcements.count
      try #require(!before.isEmpty, "the tappable box lists no element")

      _ = try await shown.update(toFrameAt: Identity.insideTheImpulse)
      let canvasesInside = Identity.canvasCount(in: shown.view)
      _ = try await shown.update(toFrameAt: Identity.afterTheImpulse)

      try #require(canvasesInside > 0, "the frame inside the impulse draws nothing")
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcements.count == announcementsBefore)
    }

    @Test func anUndescribedImageViewMoreKeepsTheListAndAnnouncesNothing() async throws {
      let shown = try await Identity.engineAndView(
        showing: try Identity.imageDrawingASecondBitmapInTheImpulse(),
        frameAt: Identity.beforeTheImpulse)
      let before = Self.published(shown.view)
      let announcementsBefore = shown.announcements.count
      let component = try Identity.componentView(Identity.imageComponentID, in: shown.view)

      _ = try await shown.update(toFrameAt: Identity.insideTheImpulse)
      let imageViewsInside = component.subviews.filter { $0 is NativeImageView }.count

      try #require(imageViewsInside == 2, "image views inside the impulse: \(imageViewsInside)")
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcements.count == announcementsBefore)
    }

    // MARK: - G. New documents

    @Test func aNewDocumentViewAnnouncesOnce() async throws {
      let shown = try await Self.show(Identity.box(isDescribed: true))

      #expect(Self.labels(shown.view) == [Identity.boxLabel])
      #expect(shown.announcements.count == 1)
    }

    @Test func aNewDocumentViewWithNoElementsAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.plainBox())

      #expect(Self.published(shown.view).isEmpty, "\(Self.labels(shown.view))")
      #expect(shown.announcements.count == 1)
    }

    @Test func aFrameWithTheSameElementsAnnouncesNothing() async throws {
      let shown = try await Self.show(Identity.box(isDescribed: true))
      let before = Self.published(shown.view)

      let accepted = try await shown.update(to: Identity.box(isDescribed: true))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Identity.boxLabel])
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    // MARK: - H. Click areas

    @Test func unchangedClickAreasKeepTheirElementsAndAnnounceNothing() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea, Self.windowArea]))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])

      let accepted = try await shown.update(to: Self.clickAreas([Self.doorArea, Self.windowArea]))

      #expect(accepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    @Test func anAddedClickAreaAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea]))
      try #require(Self.labels(shown.view) == [Self.doorLabel])

      let accepted = try await shown.update(to: Self.clickAreas([Self.doorArea, Self.windowArea]))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aRemovedClickAreaAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea, Self.windowArea]))
      try #require(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])

      let accepted = try await shown.update(to: Self.clickAreas([Self.doorArea]))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Self.doorLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func twoClickAreasSharingAnIdKeepTheirElementsAndAnnounceNothingOverFrames()
      async throws
    {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea, Self.doorAreaReadingWindow]))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])

      for slot in 1...Self.framesOfMotion {
        let accepted = try await shown.update(
          to: Self.clickAreas([Self.doorArea, Self.doorAreaReadingWindow], firstSlot: slot))
        try #require(accepted)
      }

      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])
      #expect(shown.announcementsSinceConstruction == 0)
    }

    @Test func aMovingClickAreaKeepsItsElementAndAnnouncesNothing() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea]))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.doorLabel])

      let accepted = try await shown.update(to: Self.clickAreas([Self.doorArea], firstSlot: 1))

      #expect(accepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }

    @Test func aRelabelledClickAreaKeepsItsElementReadsItsNewLabelAndAnnouncesNothing()
      async throws
    {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea]))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.doorLabel])

      let accepted = try await shown.update(
        to: Self.clickAreas([Self.doorAreaReadingWindow]))

      #expect(accepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(Self.labels(shown.view) == [Self.windowLabel])
      #expect(shown.announcementsSinceConstruction == 0)
    }

    @Test func aClickAreaThatCollapsesKeepsItsElementFromASiblingWithItsID() async throws {
      let areas = [Self.doorArea, Self.doorAreaReadingWindow]
      let shown = try await Self.show(Self.clickAreas(areas))
      let before = Self.published(shown.view)
      try #require(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])

      try #require(try await shown.update(to: Self.clickAreas(areas, collapsed: [0])))
      let whileCollapsed = Self.published(shown.view)
      try #require(try await shown.update(to: Self.clickAreas(areas)))

      #expect(Self.isSameList(whileCollapsed, [before[1]]))
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(Self.labels(shown.view) == [Self.doorLabel, Self.windowLabel])
    }

    // AndroidX's ClickAreaView calls CoreDocument.performClick(id, metadata): the host is told the
    // area's id and nothing is clicked at a point (CoreDocument.java:1843-1866 at 4cd983e99fe1).
    @Test func aMovedClickAreaActivatedBeforeTheNextLayoutReportsItsId() async throws {
      let shown = try await Self.show(Self.clickAreas([Self.doorArea]))
      let door = try #require(Self.published(shown.view).last)

      let moved = Self.clickAreas([Self.doorArea], firstSlot: 1)
      try #require(try await shown.updateBeforeLayout(to: moved))
      let activated = door.accessibilityActivate()

      #expect(activated)
      #expect(shown.clicks.points.isEmpty)
      #expect(
        shown.clicks.areaActions
          == [Identity.AreaAction(areaID: Self.doorAreaID, occurrence: 0)])
    }

    // AndroidX keeps both areas (ClickAreaRepresentation.equals compares the metadata too,
    // CoreDocument.java:1137-1151) and reports whichever its HashSet yields first; we report the
    // activated one.
    @Test func activatingTheSecondAreaSharingAnIdReportsItsOwnMetadata() async throws {
      var events: [RemoteComposeNativePlayerEvent] = []
      let shown = try await NativeDocumentChangeTests.player(
        showing: Self.buttonAreaOnACardArea(buttonAreaID: Self.doorAreaID),
        onEvent: { events.append($0) })
      let view = try NativeDocumentChangeTests.documentView(of: shown.player)
      let button = try #require(
        Self.published(view).first { $0.accessibilityLabel == Self.windowLabel })

      #expect(button.accessibilityActivate())
      try await NativeDocumentChangeTests.settle(shown.player)

      #expect(events == [.actionWithMetadata(id: Self.doorAreaID, metadata: Self.buttonMetadata)])
    }

    @Test func activatingAButtonAreaOnACardAreaReportsOnlyTheButton() async throws {
      var events: [RemoteComposeNativePlayerEvent] = []
      let shown = try await NativeDocumentChangeTests.player(
        showing: Self.buttonAreaOnACardArea(), onEvent: { events.append($0) })
      let view = try NativeDocumentChangeTests.documentView(of: shown.player)
      let button = try #require(
        Self.published(view).first { $0.accessibilityLabel == Self.windowLabel })

      #expect(button.accessibilityActivate())
      try await NativeDocumentChangeTests.settle(shown.player)

      #expect(events == [.actionWithMetadata(id: Self.windowAreaID, metadata: Self.buttonMetadata)])
    }

    @Test func anAreaOfTheTreeKeptUnderAFailedDocumentDoesNotActInIt() async throws {
      // No metadata, so its action costs one unit of work, as each haptic does.
      let shownFirst = Self.clickAreas([Self.doorArea])
      let failing = Self.withTwoFrameHaptics(shownFirst)
      // One unit over the frame's work: the two haptics fail the first frame, one action fits.
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumFrameWork: try await Self.frameWork(of: failing) + 1)
      var events: [RemoteComposeNativePlayerEvent] = []
      let shown = try await NativeDocumentChangeTests.player(
        showing: shownFirst, executionLimits: limits, onEvent: { events.append($0) })
      let view = try NativeDocumentChangeTests.documentView(of: shown.player)
      let door = try #require(Self.published(view).last)
      try #require(door.accessibilityLabel == Self.doorLabel)
      shown.player.load(failing)
      try await NativeDocumentChangeTests.settle(shown.player)
      try #require(
        try NativeDocumentChangeTests.documentView(of: shown.player) === view,
        "the failed document replaced the tree")

      #expect(door.accessibilityActivate())
      try await NativeDocumentChangeTests.settle(shown.player)

      #expect(events.isEmpty)
    }

    /// `document` with two haptics in its first frame, outside any action container.
    static func withTwoFrameHaptics(_ document: Data) -> Data {
      var withHaptics = document
      // The root's closing CONTAINER_END goes back after them.
      let rootEnd = withHaptics.removeLast()
      for _ in 0..<2 { withHaptics.append(NativeTestWire().u8(Op.hapticFeedback).int(1).data) }
      withHaptics.append(rootEnd)
      return withHaptics
    }

    /// The work of `document`'s first frame, its events not counted.
    static func frameWork(of document: Data) async throws -> Int {
      let (_, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)
      return try NativeDocument(frame: frame, timeSeconds: 0, limits: .init()).executionBudget.work
    }

    @Test func aCollapsedClickAreaActivatedInThePlayerReachesTheHostAsItsAction() async throws {
      var events: [RemoteComposeNativePlayerEvent] = []
      let shown = try await NativeDocumentChangeTests.player(
        showing: Identity.canvasWithAnImpulse(clickArea: .leftEdgeAtTheAnimationTime),
        onEvent: { events.append($0) })
      let door = try Identity.clickAreaElement(
        in: NativeDocumentChangeTests.documentView(of: shown.player))

      // The area's left edge is the animation time, past its right edge by then.
      shown.player.renderFrame(at: Self.pastTheMovingAreasRightEdge)
      try await NativeDocumentChangeTests.settle(shown.player)
      #expect(door.accessibilityActivate())
      try await NativeDocumentChangeTests.settle(shown.player)

      #expect(
        events == [.actionWithMetadata(id: Identity.clickAreaID, metadata: Self.noMetadata)])
    }

    /// A time as large as the document's width, past every area's right edge, so an area whose
    /// left edge is the animation time has collapsed.
    static let pastTheMovingAreasRightEdge = TimeInterval(Identity.documentSide)

    @Test func pairingClickAreasSharingAnIDReadsEachPreviousElementOnce() {
      /// Element storage that counts the reads and the moves made in it.
      struct CountingElements: RandomAccessCollection, RangeReplaceableCollection {
        final class Log { var operations = 0 }
        var elements: [Int] = []
        var log = Log()

        var startIndex: Int { elements.startIndex }
        var endIndex: Int { elements.endIndex }
        subscript(position: Int) -> Int {
          log.operations += 1
          return elements[position]
        }
        mutating func replaceSubrange<C: Collection>(_ subrange: Range<Int>, with new: C)
        where C.Element == Int {
          // Every element after the range moves.
          log.operations += new.count + elements.count - subrange.upperBound
          elements.replaceSubrange(subrange, with: new)
        }
      }
      let areaCount = 1_000
      let area = NativeSwiftClickAreaSnapshot(
        id: Self.doorAreaID, contentDescription: nil, left: 0, top: 0, right: Self.clickAreaSide,
        bottom: Self.clickAreaSide, metadata: nil)
      let previous = CountingElements(elements: Array(0..<areaCount))
      let newElement = -1

      let paired = NativeDocumentView.pairedElements(
        for: Array(repeating: area, count: areaCount), previous: [Self.doorAreaID: previous]
      ) { _ in newElement }

      #expect(paired == Array(0..<areaCount))
      #expect(previous.log.operations == areaCount, "pairing is not linear in the areas")
    }

    // MARK: - I. Visibility

    @Test func aDescribedComponentGoingGoneAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.describedBox(visibility: NativeSwiftVisibility.visible))
      try #require(Self.labels(shown.view) == [Identity.boxLabel])

      let accepted = try await shown.update(
        to: Self.describedBox(visibility: NativeSwiftVisibility.gone))

      #expect(accepted)
      #expect(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aGoneDescribedComponentShownAgainAnnouncesOnce() async throws {
      let shown = try await Self.show(Self.describedBox(visibility: NativeSwiftVisibility.gone))
      try #require(Self.labels(shown.view).isEmpty, "\(Self.labels(shown.view))")

      let accepted = try await shown.update(
        to: Self.describedBox(visibility: NativeSwiftVisibility.visible))

      #expect(accepted)
      #expect(Self.labels(shown.view) == [Identity.boxLabel])
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aComponentHiddenOutsideADocumentUpdateAnnouncesAtTheNextLayout() async throws {
      let shown = try await Self.show(Identity.box(isDescribed: true))
      let box = try Identity.componentView(Identity.tappableBoxID, in: shown.view)
      try #require(Self.labels(shown.view) == [Identity.boxLabel])

      // As a container does when only it lays out again (a text size change, say).
      box.isHidden = true
      box.refreshSemanticElements()
      shown.view.layoutIfNeeded()

      #expect(Self.published(shown.view).isEmpty)
      #expect(shown.announcementsSinceConstruction == 1)
    }

    @Test func aNewDocumentViewWhoseLayoutHidesAnElementAnnouncesOnce() async throws {
      let shown = try await Identity.engineAndView(
        showing: Identity.fitBoxHidingATappableAlternativeBesideAnImpulseCanvas(),
        frameAt: Identity.beforeTheImpulse)

      #expect(try Identity.componentView(Identity.tooWideBoxID, in: shown.view).isHidden)
      #expect(shown.announcements.count == 1)
    }

    @Test func aFirstLayoutThatRefinesItsBoundGeometryAnnouncesOnce() async throws {
      let document = ScrollMetricsDocument.paged
      let (_, frame) = try await NativePlayerEngine.open(
        data: document.encodedBytes,
        maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
      let announcements = Identity.AnnouncementLog()
      var handOffs: [NativeScrollLayoutHandOff] = []
      let view = try documentView(
        of: frame, sizedAs: document,
        onAccessibilityElementsChange: { announcements.count += 1 },
        onScrollLayout: { handOff in
          handOffs.append(handOff)
          return true
        })

      view.layoutIfNeeded()
      view.layoutIfNeeded()

      try #require(handOffs.map(\.isShown) == [true], "the first layout was not refined")
      #expect(announcements.count == 1)
    }

    @Test func aFrameOfAFitBoxDocumentIsLaidOutInOnePass() async throws {
      let shown = try await Identity.engineAndView(
        showing: Identity.fitBoxHidingATappableAlternativeBesideAnImpulseCanvas(),
        frameAt: Identity.beforeTheImpulse)
      let frame = try await shown.engine.frame(at: Identity.insideTheImpulse, wallClock: nil)
      let document = try Identity.model(of: frame, at: Identity.insideTheImpulse)
      let resources = try resourceStore(of: document)

      let passes = try DocumentLayoutPasses.count(of: shown.view) {
        _ = shown.view.update(
          document: document, resources: resources, customComponents: shown.customComponents)
        shown.view.layoutIfNeeded()
      }

      #expect(passes == 1)
    }

    // MARK: - J. Repeat publishes

    @Test func repeatedIdenticalUpdatesAndLayoutPassesAnnounceNothing() async throws {
      let document = Self.clickAreas([Self.doorArea, Self.windowArea])
      let shown = try await Self.show(document)
      let before = Self.published(shown.view)
      try #require(!before.isEmpty, "the click areas list no element")

      let firstAccepted = try await shown.update(to: document)
      let secondAccepted = try await shown.update(to: document)
      shown.view.setNeedsLayout()
      shown.view.layoutIfNeeded()
      shown.view.layoutIfNeeded()

      #expect(firstAccepted && secondAccepted)
      #expect(Self.isSameList(Self.published(shown.view), before))
      #expect(shown.announcementsSinceConstruction == 0)
    }
  }

  /// Counts the layout passes of one document view, as UIKit runs them.
  @MainActor enum DocumentLayoutPasses {
    /// The number of times `view` lays out while `body` runs.
    static func count(of view: NativeDocumentView, during body: () throws -> Void) throws -> Int {
      typealias LayoutSubviews = @convention(c) (AnyObject, Selector) -> Void
      let selector = #selector(UIView.layoutSubviews)
      let method = try #require(class_getInstanceMethod(NativeDocumentView.self, selector))
      let original = method_getImplementation(method)
      let callOriginal = unsafeBitCast(original, to: LayoutSubviews.self)
      var passes = 0
      let counting: @convention(block) (AnyObject) -> Void = { laidOut in
        if laidOut === view { passes += 1 }
        callOriginal(laidOut, selector)
      }
      method_setImplementation(method, imp_implementationWithBlock(counting))
      defer { method_setImplementation(method, original) }
      try body()
      return passes
    }
  }
#endif
