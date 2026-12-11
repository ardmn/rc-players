import Foundation

/// A tone sound expression's parameters, resolved: what a synthesis needs, kept until it runs.
struct NativeSwiftTone: Equatable {
  let frequency: Float
  let duration: Float
  let waveform: Float
}

/// What turns a tone a frame plays into its sound payload; a session takes one when it opens.
protocol NativeSwiftToneSynthesizing {
  /// `tone`'s sound payload; nil for a tone the payload cannot hold, which the frame drops.
  func synthesize(_ tone: NativeSwiftTone) -> Data?
}

/// Bounded PCM synthesis for the wire's tone sound expression; every session's synthesizer
/// unless a test gives another.
struct NativeSwiftToneSynthesizer: NativeSwiftToneSynthesizing {
  /// The tone `parameters` describe as `values` resolve them; nil for a malformed tag or a
  /// non-finite parameter.
  static func tone(parameters: [UInt32], values: [Int: Float]) -> NativeSwiftTone? {
    // The first word is a synthesis tag, not a variable reference.
    guard parameters.count >= 4, parameters[0] == 0xff80_000a else { return nil }
    let tone = NativeSwiftTone(
      frequency: NativeSwiftFloatExpression.resolve(parameters[1], values: values),
      duration: NativeSwiftFloatExpression.resolve(parameters[2], values: values),
      waveform: NativeSwiftFloatExpression.resolve(parameters[3], values: values))
    return tone.frequency.isFinite && tone.duration.isFinite && tone.waveform.isFinite ? tone : nil
  }

  /// `tone`'s WAV payload; nil past the longest tone a payload holds.
  func synthesize(_ tone: NativeSwiftTone) -> Data? {
    let (frequency, duration, waveform) = (tone.frequency, tone.duration, tone.waveform)
    let kind = waveform >= 0 && waveform <= 3 ? Int(waveform) : 0
    let sampleRate = 22_050
    let maximumSamples = (256 * 1024 - 44) / 2
    let requested = Double(duration) * Double(sampleRate)
    guard requested <= Double(maximumSamples) else { return nil }
    let count = requested <= 0 ? 1 : max(1, Int(requested))
    let pcmBytes = count * 2
    var bytes = [UInt8](repeating: 0, count: 44 + pcmBytes)
    func ascii(_ offset: Int, _ value: String) {
      for (index, byte) in value.utf8.enumerated() { bytes[offset + index] = byte }
    }
    func littleEndian(_ offset: Int, _ value: Int, count: Int) {
      for index in 0..<count {
        bytes[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8))
      }
    }
    ascii(0, "RIFF")
    littleEndian(4, 36 + pcmBytes, count: 4)
    ascii(8, "WAVE")
    ascii(12, "fmt ")
    littleEndian(16, 16, count: 4)
    littleEndian(20, 1, count: 2)
    littleEndian(22, 1, count: 2)
    littleEndian(24, sampleRate, count: 4)
    littleEndian(28, sampleRate * 2, count: 4)
    littleEndian(32, 2, count: 2)
    littleEndian(34, 16, count: 2)
    ascii(36, "data")
    littleEndian(40, pcmBytes, count: 4)
    for index in 0..<count {
      let cycles = Double(frequency) * Double(index) / Double(sampleRate)
      let phase = 2 * Double.pi * cycles
      let signal: Double
      switch kind {
      case 1: signal = sin(phase) >= 0 ? 1 : -1
      case 2: signal = 2 * (cycles - floor(cycles + 0.5))
      case 3: signal = 2 * abs(2 * (cycles - floor(cycles + 0.5))) - 1
      default: signal = sin(phase)
      }
      let envelope = min(1, Double(index) / 100, Double(count - index) / 100)
      let sample = Int16(clamping: Int(signal * envelope * Double(Int16.max)))
      littleEndian(44 + index * 2, Int(sample), count: 2)
    }
    return Data(bytes)
  }
}
