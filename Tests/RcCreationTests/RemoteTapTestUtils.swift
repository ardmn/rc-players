import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

extension HostedReaders {
  /// Draws a frame, then taps clickable node `number` at `second`; returns the events.
  @discardableResult
  func tap(
    _ number: Int = 0, at second: Double, wallClock: NativeSwiftWallClock? = nil
  ) throws -> [NativeSwiftEvent] {
    let boxes = flatten(try player.snapshot(wallClock: wallClock).root).filter(\.isClickable)
    try #require(boxes.indices.contains(number), "no box \(number)")
    let componentID = boxes[number].componentID
    return try #require(try player.click(componentID: componentID, timeSeconds: second))
  }

  func texts(atFrame second: Double, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    try player.shownTexts(timeSeconds: second, wallClock: wallClock)
  }
}

func encoded(_ view: some RemoteView) -> Result<[UInt8], RemoteEncodingError> {
  Result { () throws(RemoteEncodingError) in
    try ConditionReaders.document(view).encode()
  }
}

/// The encoder's refusal, when the encode failed.
extension Result where Failure == RemoteEncodingError {
  var refusal: RemoteEncodingError? {
    if case .failure(let error) = self { error } else { nil }
  }
}
