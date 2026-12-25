// Test stubs that drop `alignment`; the implementation replaces this file.
extension RemoteView {
  public func frame(
    width: RemoteFloat? = nil, height: RemoteFloat? = nil, alignment: RemoteAlignment
  ) -> RemoteModifiedContent<Self> {
    frame(width: width, height: height)
  }

  @_disfavoredOverload
  public func frame(
    maxWidth: RemoteMaxLength? = nil, maxHeight: RemoteMaxLength? = nil,
    alignment: RemoteAlignment
  ) -> RemoteModifiedContent<Self> {
    frame(maxWidth: maxWidth, maxHeight: maxHeight)
  }
}
