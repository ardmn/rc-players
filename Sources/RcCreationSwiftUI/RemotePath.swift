import Foundation
import RcCreation

extension RemotePath {
  public init(_ rect: CGRect) {
    self.init()
    guard !rect.isNull else { return }
    move(to: CGPoint(x: rect.minX, y: rect.minY))
    addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    closeSubpath()
  }

  public mutating func move(to point: CGPoint) {
    move(to: Double(point.x), Double(point.y))
  }

  public mutating func addLine(to point: CGPoint) {
    guard hasCurrentSubpath else { return }
    addLine(to: Double(point.x), Double(point.y))
  }

  public mutating func addQuadCurve(to point: CGPoint, control: CGPoint) {
    guard hasCurrentSubpath else { return }
    addQuadCurve(
      to: Double(point.x), Double(point.y), control: Double(control.x), Double(control.y))
  }

  public mutating func addCurve(to point: CGPoint, control1: CGPoint, control2: CGPoint) {
    guard hasCurrentSubpath else { return }
    addCurve(
      to: Double(point.x), Double(point.y), control1: Double(control1.x), Double(control1.y),
      control2: Double(control2.x), Double(control2.y))
  }
}
