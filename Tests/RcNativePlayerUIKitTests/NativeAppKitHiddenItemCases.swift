#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  // MARK: - Matrix

  /// What shows only some of its children.
  enum HidingContainer: CaseIterable {
    case collapsibleRow, collapsibleColumn, flowOfOneLine, fitBox
    /// A collapsible row too small for any child, which therefore hides itself.
    case emptiedCollapsibleRow
  }

  /// Where the hidden item and the merging button are.
  enum ButtonPlacement: CaseIterable {
    // A wrapper between container and item cannot be the button of an item with no wrapper.
    case containerOfDirectItem, ancestorOfDirectItem
    case containerOfWrappedItem, ancestorOfWrappedItem, wrapperOfItem
    /// No merging button, so the item has an element of its own.
    case noButtonAboveDirectItem, noButtonAboveWrappedItem

    static let withMergingButton: [ButtonPlacement] = [
      .containerOfDirectItem, .ancestorOfDirectItem, .containerOfWrappedItem,
      .ancestorOfWrappedItem, .wrapperOfItem,
    ]

    /// Those where the hidden item, or its wrapper, is an element of its own.
    static let withElementOfTheHiddenItem: [ButtonPlacement] = [
      .wrapperOfItem, .noButtonAboveDirectItem, .noButtonAboveWrappedItem,
    ]

    var wrapsItem: Bool {
      self != .containerOfDirectItem && self != .ancestorOfDirectItem
        && self != .noButtonAboveDirectItem
    }

    var buttonIsContainer: Bool {
      self == .containerOfDirectItem || self == .containerOfWrappedItem
    }

    var buttonIsAncestor: Bool {
      self == .ancestorOfDirectItem || self == .ancestorOfWrappedItem
    }
  }

  /// The sizes the one player has had, the first being the one it opened with.
  enum ResizeHistory: CaseIterable {
    case openedWithItemHidden, madeSmall, madeSmallThenLargeAgain

    var endsHidden: Bool { self != .madeSmallThenLargeAgain }
  }

  /// The role a document gives a component.
  enum WireRole {
    case none, button, toggleSwitch, tab, checkbox, radioButton, image, carousel

    var byte: Int {
      switch self {
      case .none: NativeSwiftAccessibilityRole.unknown
      case .button: NativeSwiftAccessibilityRole.button
      case .toggleSwitch: NativeSwiftAccessibilityRole.switchRole
      case .tab: NativeSwiftAccessibilityRole.tab
      case .checkbox: NativeSwiftAccessibilityRole.checkbox
      case .radioButton: NativeSwiftAccessibilityRole.radioButton
      case .image: NativeSwiftAccessibilityRole.image
      case .carousel: NativeSwiftAccessibilityRole.carousel
      }
    }

    /// What VoiceOver on the Mac is told; `none` here is a component without a click.
    var onTheMac: RoleAndSubrole {
      switch self {
      case .none: RoleAndSubrole(role: .staticText, subrole: nil)
      case .button: RoleAndSubrole(role: .button, subrole: nil)
      case .toggleSwitch:
        RoleAndSubrole(role: .checkBox, subrole: NSAccessibility.Subrole(rawValue: "AXSwitch"))
      case .tab:
        RoleAndSubrole(
          role: .radioButton, subrole: NSAccessibility.Subrole(rawValue: "AXTabButton"))
      case .checkbox: RoleAndSubrole(role: .checkBox, subrole: nil)
      case .radioButton: RoleAndSubrole(role: .radioButton, subrole: nil)
      case .image: RoleAndSubrole(role: .image, subrole: nil)
      case .carousel: RoleAndSubrole(role: .group, subrole: nil)
      }
    }
  }

  struct RoleAndSubrole: Equatable {
    let role: NSAccessibility.Role?
    let subrole: NSAccessibility.Subrole?
  }

  /// The roles the document gives the merging button and the two items.
  struct DocumentRoles {
    let mergingButton: WireRole
    let alwaysShownItem: WireRole
    let hiddenItem: WireRole

    static let allButtons = DocumentRoles(
      mergingButton: .button, alwaysShownItem: .button, hiddenItem: .button)
  }

  /// What a press returns and sends.
  struct Press: Equatable {
    let performed: Bool
    let actions: [RemoteComposeNativePlayerEvent]

    static func of(performed: Bool) -> Press {
      Press(performed: performed, actions: performed ? [.action(id: HiddenLabelIDs.extra)] : [])
    }
  }

  struct HiddenItemCase: CustomTestStringConvertible {
    let container: HidingContainer
    let placement: ButtonPlacement
    let history: ResizeHistory
    let measureVersion: Int
    let roles: DocumentRoles
    /// The item to be hidden is disabled and has a state description.
    var hiddenItemIsDisabledAndStateful = false

    var testDescription: String {
      "\(container), \(placement), \(history), measure version \(measureVersion), "
        + "shown item's role \(roles.alwaysShownItem)"
    }

    private static let measureVersions = [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ]

    // Every container here exists under both versions, so no cell is left out for version 4.
    static let all = cells(
      containers: HidingContainer.allCases, placements: ButtonPlacement.withMergingButton,
      histories: ResizeHistory.allCases)

    private static func cells(
      containers: [HidingContainer], placements: [ButtonPlacement], histories: [ResizeHistory],
      roles: DocumentRoles = .allButtons
    ) -> [HiddenItemCase] {
      containers.flatMap { container in
        placements.flatMap { placement in
          histories.flatMap { history in
            measureVersions.map {
              HiddenItemCase(
                container: container, placement: placement, history: history, measureVersion: $0,
                roles: roles)
            }
          }
        }
      }
    }

    static let elementsOfTheHiddenItem = cells(
      containers: HidingContainer.allCases,
      placements: ButtonPlacement.withElementOfTheHiddenItem,
      histories: [.madeSmall, .madeSmallThenLargeAgain])

    /// The container merges and has no role; the item it hides is a switch.
    static let buttonsWithoutARole = [WireRole.tab, .none].flatMap { shownRole in
      cells(
        containers: [.fitBox, .collapsibleRow], placements: [.containerOfDirectItem],
        histories: ResizeHistory.allCases,
        roles: DocumentRoles(
          mergingButton: .none, alwaysShownItem: shownRole, hiddenItem: .toggleSwitch))
    }.filter { !$0.showsTwoRoles }

    static let directItemElements = elementsOfTheHiddenItem.filter {
      $0.placement == .noButtonAboveDirectItem
    }

    static let buttonsOverADisabledStatefulItem = cells(
      containers: [.fitBox, .collapsibleRow], placements: [.containerOfDirectItem],
      histories: ResizeHistory.allCases
    ).map {
      var testCase = $0
      testCase.hiddenItemIsDisabledAndStateful = true
      return testCase
    }

    /// A FitBox shows one alternative, and the emptied row none.
    var keepsTheShownItem: Bool {
      !history.endsHidden ? container != .fitBox : container != .emptiedCollapsibleRow
    }

    /// Whether two displayed children have a role: which of them the button takes is no matter of
    /// what is displayed.
    private var showsTwoRoles: Bool {
      container != .fitBox && !history.endsHidden && roles.alwaysShownItem != .none
    }

    /// The cells of one history whose button stays listed whatever its container shows.
    static func buttonAboveContainer(_ history: ResizeHistory) -> [HiddenItemCase] {
      all.filter { $0.placement == .ancestorOfWrappedItem && $0.history == history }
    }

    /// Those whose player opens showing every item and is resized after.
    static let buttonAboveResizedContainer =
      buttonAboveContainer(.madeSmall) + buttonAboveContainer(.madeSmallThenLargeAgain)

    /// Those with an element to keep, which open showing every item and are resized after.
    static let keptAcrossAResize = buttonAboveResizedContainer + elementsOfTheHiddenItem

    /// The player's side when it shows every item.
    var largeSide: Int { HiddenLabelSides.large }

    /// The player's side when the container hides the item.
    var smallSide: Int {
      container == .emptiedCollapsibleRow
        ? HiddenLabelSides.tooSmallForAnyItem : HiddenLabelSides.smallForOneItem
    }

    /// A kept button stays an element; an element of the hidden item only while it is shown.
    var keptElementIsAnElement: Bool { placement.buttonIsAncestor || !history.endsHidden }

    var expectedPressOfKeptElement: Press { .of(performed: !history.endsHidden) }

    /// The role of the one displayed child that has a role.
    var expectedRoleOfButton: RoleAndSubrole {
      (history.endsHidden ? roles.alwaysShownItem : roles.hiddenItem).onTheMac
    }

    /// The labels of every element, sorted, and the press of each but the next-frame control.
    var expected: (labels: [String], presses: [String: [Press]]) {
      let hidden = history.endsHidden
      let emptied = hidden && container == .emptiedCollapsibleRow
      // A FitBox shows one alternative: the large one, or else the one kept.
      let kept = container == .fitBox && !hidden ? [] : emptied ? [] : [HiddenLabelTexts.kept]
      let extra = hidden ? [] : [HiddenLabelTexts.extra]
      var labels: [String]
      if placement.buttonIsContainer {
        labels = emptied ? [] : [(kept + extra).joined(separator: ", ")]
      } else if placement.buttonIsAncestor {
        labels = [([HiddenLabelTexts.always] + kept + extra).joined(separator: ", ")]
      } else {
        labels = kept + extra
      }
      // Only what is labelled with the clickable item has something to press.
      let presses = labels.map { label in
        let pressable = label.components(separatedBy: ", ").contains(HiddenLabelTexts.extra)
        return (label, [Press.of(performed: pressable)])
      }
      labels.append(HiddenLabelTexts.nextFrame)
      return (labels.sorted(), Dictionary(presses, uniquingKeysWith: +))
    }
  }

  extension NSAccessibilityProtocol {
    var roleAndSubrole: RoleAndSubrole {
      RoleAndSubrole(
        role: accessibilityRole(), subrole: accessibilitySubrole())
    }
  }
#endif
