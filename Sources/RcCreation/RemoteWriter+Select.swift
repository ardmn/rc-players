import RcWireOperations

extension RemoteWriter {
  /// Declares the text that is `ifFalse` or `ifTrue` by `condition`, and returns its id.
  ///
  /// - Parameters:
  ///   - condition: The integer node whose `zeroOrOneIndex` is the index: 0 for `ifFalse`.
  ///   - ifTrue: The text for index 1.
  ///   - ifFalse: The text for index 0.
  func selectTextID(
    condition: RemoteInt.Node, ifTrue: RemoteString.Node, ifFalse: RemoteString.Node
  ) throws(RemoteEncodingError) -> Int32 {
    let falseID = try stringID(RemoteString(node: ifFalse))
    let trueID = try stringID(RemoteString(node: ifTrue))
    let listID = newDataID()
    declare(.idListData(IdListData(id: listID, ids: [falseID, trueID])))
    // TextLookup truncates its float index as the integer view does (TextLookup.java:166), so a
    // float comparison is read directly.
    let index: RemoteFloat
    let zeroOrOne = condition.zeroOrOneIndex
    if case .floatView(let float) = zeroOrOne {
      index = RemoteFloat(node: float)
    } else {
      index = RemoteFloat(RemoteInt(node: zeroOrOne))
    }
    let indexWord = try floatWord(index)
    let textID = newDataID()
    // Not TextLookupInt: stale on a branch change (TextLookupInt.java:84-88 at be1fd5a015b8). This
    // needs FEATURE_ARRAY_LISTENERS, on by default (CoreDocument.java:126); a header can turn it off.
    declare(.textLookup(TextLookup(textId: textID, dataSetId: listID, index: indexWord)))
    return textID
  }
}
