import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// A wall-clock field is a frame input wherever the document reads it: AndroidX loads the clock at
/// the top of every paint (CoreDocument.java:2400 at eea249910d72), so every reader sees a new one.
@Suite struct NativeSwiftWallClockReaderTests {
  private typealias System = NativeSwiftSystemVariables

  /// The second of the minute a reader reads; two clocks that differ only there.
  private static let readSecond = System.timeInSeconds
  private static let secondsApart: Int64 = 30
  private static let firstClock = NativeSwiftWallClock(epochMillis: 0)
  private static let laterClock = NativeSwiftWallClock(
    epochMillis: secondsApart * NativeSwiftDocumentSession.millisecondsPerSecond)
  private static let animationSeconds = 0.5

  /// Every kind of reader a frame runs, each the only place its document reads the clock.
  enum Reader: String, CaseIterable, CustomTestStringConvertible {
    case impulseDuration, impulseStart, particleInitialisation, particleLoop, paintData
    case standaloneTone, runActionTone

    var testDescription: String { rawValue }

    var document: Data { document(readingClock: NativeSwiftSystemVariables.timeInSeconds) }

    /// The reader's document, its one clock read being `clockID`.
    func document(readingClock clockID: Int) -> Data {
      let clock = FloatWord.variable(clockID)
      // Any free ids.
      let systemID = 9
      let particleValueID = 70
      let toneID = 6
      let canvasID = 16
      let toneSeconds: Float = 1
      return ResolutionTestDocument.data { document in
        switch self {
        case .impulseDuration, .impulseStart:
          let (duration, start) =
            self == .impulseDuration ? (clock, FloatWord.literal(0)) : (.literal(1), clock)
          document.root { root in
            root.container(
              { $0.container({ _ in }, opening: { $0.u8(NativeSwiftWireOpcode.impulseProcess) }) },
              opening: {
                $0.u8(NativeSwiftWireOpcode.impulseStart).int(duration.wireWord)
                  .int(start.wireWord)
              })
          }
        case .particleInitialisation, .particleLoop:
          let initially = self == .particleInitialisation ? clock : .literal(0)
          let update = self == .particleLoop ? clock : .variable(particleValueID)
          document.particles(systemID, variableID: particleValueID, initially: [initially])
          document.particleLoop(systemID, restart: [.literal(0)], update: [update])
          document.root {
            $0.canvas(componentID: canvasID) { $0.drawRect(widthFrom: particleValueID) }
          }
        case .paintData:
          document.root { root in
            root.canvas(componentID: canvasID) { canvas in
              canvas.paintValues([NativeSwiftPaintCommand.strokeWidth, clock.wireWord])
              canvas.drawRect(left: .literal(0), top: .literal(0), right: .literal(1))
            }
          }
        case .standaloneTone, .runActionTone:
          document.tone(toneID, frequency: clock, seconds: toneSeconds)
          document.root { root in
            if self == .standaloneTone {
              root.playSound(toneID)
            } else {
              root.canvas(componentID: canvasID) { canvas in
                canvas.runAction { $0.playSound(toneID) }
              }
            }
          }
        }
      }
    }
  }

  /// Review finding F2: an impulse whose duration is the clock's second, asked twice at one
  /// animation time with clocks 30 s apart, lasts 30 s the second time.
  @Test func aNewWallClockAtTheSameInstantReachesAnImpulse() throws {
    let session = try NativeSwiftDocumentSession.open(data: Reader.impulseDuration.document)

    _ = try session.snapshot(timeSeconds: Self.animationSeconds, wallClock: Self.firstClock)
    let later = try session.snapshot(timeSeconds: Self.animationSeconds, wallClock: Self.laterClock)

    #expect(later.impulses.map(\.duration) == [Float(Self.secondsApart)])
  }

  /// Each reader makes the clock's second a frame input.
  @Test(arguments: Reader.allCases)
  func everyReaderMakesTheClockAFrameInput(_ reader: Reader) throws {
    let session = try NativeSwiftDocumentSession.open(data: reader.document)

    #expect(session.document.wallClockIDsRead.contains(Self.readSecond))
  }

  /// Impulses, particles and tones are not in the Kotlin player's clock scan
  /// (`referencesSystemVariable`, RcSystemVariables.kt:195), so a clock read there asks for no
  /// frames by itself.
  @Test(arguments: Reader.allCases.filter { $0 != .paintData })
  func aClockReadOnlyByAFrameReaderSchedulesNoFrames(_ reader: Reader) throws {
    let readsTheAnimationClock = try NativeSwiftDocumentSession.open(
      data: reader.document(readingClock: System.animationTime))
    let readsTheSecond = try NativeSwiftDocumentSession.open(data: reader.document)

    #expect(!readsTheAnimationClock.document.needsContinuousFrames)
    #expect(!readsTheSecond.document.needsWallClockRefresh)
  }

  /// A paint reads the clock where the tree draws, so its document asks for clock frames.
  @Test func aClockReadByAPaintSchedulesFrames() throws {
    let readsTheAnimationClock = try NativeSwiftDocumentSession.open(
      data: Reader.paintData.document(readingClock: System.animationTime))
    let readsTheSecond = try NativeSwiftDocumentSession.open(data: Reader.paintData.document)

    #expect(readsTheAnimationClock.document.needsContinuousFrames)
    #expect(readsTheSecond.document.needsWallClockRefresh)
  }
}
