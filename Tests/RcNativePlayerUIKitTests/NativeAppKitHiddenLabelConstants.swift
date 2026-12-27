#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  enum HiddenLabelSides {
    static let item: Float = 40
    /// FitBox's first alternative: it fits `large` and neither smaller side.
    static let largeAlternative: Float = 80
    /// Room for two items on either axis.
    static let large = 100
    /// Room for one item, not two.
    static let smallForOneItem = 60
    static let tooSmallForAnyItem = 30
    /// The box whose width tells that a frame arrived, before and after.
    static let witness: Float = 10
    static let witnessInNextFrame: Float = 20
    /// Where the click area starts and ends on both axes: inside `large`, clear of one item.
    static let clickAreaStart: Float = 50
    static let clickAreaEnd: Float = 90
    /// The scrolled content's width, and a player wider than it.
    static let scrolledContent = 300
    static let widerThanScrolledContent = 400
  }

  enum HiddenLabelTimes {
    /// In seconds.
    static let longerThanAnyTest: Float = 1_000_000
  }

  enum HiddenLabelIDs {
    static let button = 10
    static let container = 11
    static let wrapper = 12
    static let kept = 13
    static let extra = 14
    static let always = 15
    static let nextFrame = 16
    static let witness = 17
    static let witnessWidth = 500
    static let stateLayout = 18
    static let branchA = 19
    static let branchB = 20
    static let go = 21
    static let branchIndex = 501
    static let back = 22
    static let twins = 23
    static let firstTwinAction = 24
    static let secondTwinAction = 25
    static let group = 26
    static let blankChild = 27
    static let invisibleChild = 28
    static let clearingChild = 29
    static let clearedChild = 30
    static let lastChild = 31
    static let invisibility = 502
    static let childVisibility = 520
    static let drawing = 32
    static let toggle = 33
    static let drawingStart = 503
    static let alpha = 34
    static let scrollRow = 35
    static let scrolledContent = 36
    static let outer = 37
    static let inner = 38
    static let nested = 39
    static let hide = 40
    static let show = 41
    static let rename = 42
    static let changingText = 43
    static let scrollPosition = 504
    static let scrollMaximum = 505
    static let scrollNotchMaximum = 506
    static let outerVisibility = 507
    static let alternativeVisibility = 508
    static let secondAction = 44
    static let clickArea = 45
    static let firstChild = 46
    static let secondChild = 47
    static let thirdChild = 48
    /// A child of one of the three.
    static let innerChild = 49
    static let sharedAction = 50
    static let otherAction = 51
  }

  enum HiddenLabelTexts {
    static let kept = "Kept"
    static let extra = "Extra"
    static let always = "Always"
    static let nextFrame = "Next frame"
    static let state = "On"
    static let branchA = "A"
    static let branchB = "B"
    static let go = "Go"
    static let back = "Back"
    static let first = "One"
    static let second = "Two"
    static let last = "Last"
    static let blank = ""
    static let invisible = "Invisible"
    static let cleared = "Cleared"
    static let drawing = "Drawing"
    static let toggle = "Toggle"
    static let alpha = "Alpha"
    static let nested = "Nested"
    static let hide = "Hide"
    static let show = "Show"
    static let draft = "Draft"
    static let final = "Final"
    static let rename = "Rename"
    static let door = "Door"
    static let porch = "Porch"
    /// The data id of each label's text.
    static let dataIDs = [
      kept: 42, extra: 43, always: 44, nextFrame: 45, state: 46, branchA: 47, branchB: 48, go: 49,
      back: 50, first: 51, second: 52, last: 53, blank: 54, invisible: 55, cleared: 56,
      drawing: 57, toggle: 58, alpha: 59, nested: 60, hide: 61, show: 62, draft: 63, final: 64,
      rename: 65, door: 66, porch: 67,
    ]
  }
#endif
