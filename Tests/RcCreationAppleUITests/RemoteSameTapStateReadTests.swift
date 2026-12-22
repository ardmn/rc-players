#if RemoteState
  import RcCreationAppleUI
  import Testing

  @testable import RcCreation

  private let writtenNote = "edited"
  private let status = RemoteVariable("status", default: "idle")
  /// The side of the box a tap cell clicks.
  private let tapBoxSide: RemoteFloat = 20
  private let thisFileID = #fileID
  /// The line `CountThenCopy` declares its count on, which the error names the state by.
  private let countDeclaredLine = #line + 4

  /// A counter whose text is copied after its increment in the same tap.
  private struct CountThenCopy: RemoteView {
    @RemoteState private var count = 0

    var body: some RemoteView {
      RemoteButton(
        "Add", action: $count.set(to: count + 1), .set(status, toText: "\(count)"))
    }
  }

  /// A text state written, then copied bare.
  private struct NoteThenCopy: RemoteView {
    @RemoteState private var note: RemoteString

    init() { _note = RemoteState(wrappedValue: "saved") }

    var body: some RemoteView {
      RemoteButton("Edit", action: $note.set(to: writtenNote), .set(status, toText: note))
    }
  }

  /// The line `ToggleThenSelect` declares its flag on, which the error names the state by.
  private let flagDeclaredLine = #line + 5

  /// A Bool state toggled, then selected on: the lookup reads the state itself, so AndroidX copies
  /// the text from before the toggle (TextLookup.java:161-169).
  private struct ToggleThenSelect: RemoteView {
    @RemoteState private var isOn = false

    var body: some RemoteView {
      RemoteButton(
        "Flip", action: $isOn.toggle(),
        .set(status, toText: isOn.select(ifTrue: "On", ifFalse: "Off")))
    }
  }

  private func zero() -> RemoteState<RemoteInt> { RemoteState(wrappedValue: 0) }

  /// Two storages declared by one line: one tap modifier writes the first, another reads the second.
  private struct TwoStatesOfOneDeclaration: RemoteView {
    @RemoteState private var first: RemoteInt
    @RemoteState private var second: RemoteInt

    init() {
      _first = zero()
      _second = zero()
    }

    var body: some RemoteView {
      RemoteColor.blue.frame(width: tapBoxSide, height: tapBoxSide)
        .onTapGesture($first.set(to: first + 1))
        .onTapGesture(.set(status, toText: "\(second)"))
    }
  }

  /// A state the view holds outside its body: SwiftUI drops a write to it, so nothing is written.
  private struct LeakedCounter {
    @RemoteState private var count = 0

    var binding: RemoteBinding<RemoteInt> { $count }
  }

  private struct DroppedWriteThenRead: RemoteView {
    let leaked = LeakedCounter()

    var body: some RemoteView {
      RemoteButton(
        "Add", action: leaked.binding.set(to: 5),
        .set(status, toText: "\(leaked.binding.wrappedValue)"))
    }
  }

  @Suite struct RemoteSameTapStateReadTests {
    private func encoded(_ view: some RemoteView) -> Result<[UInt8], RemoteEncodingError> {
      Result { () throws(RemoteEncodingError) in
        try RemoteDocument.stateTestScreen { view }.encode()
      }
    }

    @Test func aStateTextCopyReadingTheStateWrittenBeforeItIsRefused() {
      let result = encoded(CountThenCopy())

      #expect(
        result
          == .failure(
            .tapTouchesAKeyAnotherActionWrites(
              name: "\(thisFileID):\(countDeclaredLine)", action: 1)))
    }

    @Test func aSelectOnAToggledBoolStateIsRefused() {
      let result = encoded(ToggleThenSelect())

      #expect(
        result
          == .failure(
            .tapTouchesAKeyAnotherActionWrites(name: "\(thisFileID):\(flagDeclaredLine)", action: 1)
          ))
    }

    @Test func twoStatesOfOneDeclarationAreTwoKeys() {
      #expect(encoded(TwoStatesOfOneDeclaration()).refusal == nil)
    }

    @Test func aBareStateTextReadAfterItsWriteEncodes() {
      #expect(encoded(NoteThenCopy()).refusal == nil)
    }

    @Test func aDroppedStateWriteDoesNotMakeALaterReadRefused() {
      #expect(encoded(DroppedWriteThenRead()).refusal == nil)
    }
  }

  extension Result where Failure == RemoteEncodingError {
    fileprivate var refusal: RemoteEncodingError? {
      if case .failure(let error) = self { error } else { nil }
    }
  }
#endif
