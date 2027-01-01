import Flutter
import RcComposePlayer
import UIKit

private let viewType = "ee.schimke.composeai/rcplayer"

public final class RcPlayerFlutterPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(PlayerFactory(messenger: registrar.messenger()), withId: viewType)
  }
}

private final class PlayerFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?)
    -> FlutterPlatformView
  {
    Player(
      frame: frame, channel: FlutterMethodChannel(name: "\(viewType)/\(id)", binaryMessenger: messenger))
  }
}

private final class Player: NSObject, FlutterPlatformView {
  private let host: HostView
  private let channel: FlutterMethodChannel
  private var controller = RcComposePlayerController()
  private var document: Data?
  private var playing = false
  private var shown: Set<String> = []

  init(frame: CGRect, channel: FlutterMethodChannel) {
    host = HostView(frame: frame)
    self.channel = channel
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let arguments = call.arguments as? [String: Any] else { return result(nil) }
      switch call.method {
      case "play": self.play(arguments)
      case "values": self.setValues(arguments)
      default: return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
  }

  deinit { channel.setMethodCallHandler(nil) }

  func view() -> UIView { host }

  private func play(_ arguments: [String: Any]) {
    if let sent = arguments["document"] as? FlutterStandardTypedData {
      document = sent.data
      controller = RcComposePlayerController()
      shown = []
    }
    guard let document else { return }
    let theme: RcPlayerTheme =
      switch arguments["theme"] as? String {
      case "light": .light
      case "dark": .dark
      default: .system
      }
    var failure: String?
    var building = true
    let content = RcComposeViewControllerKt.RcComposeViewController(
      bytes: RcDataBridgeKt.rcByteArray(data: document),
      theme: theme,
      onEvent: { [weak self] event in self?.onEvent(event) },
      typefaces: RcAppleTypefaceLoaderKt.rcAppleTypefaceLoader(
        additional: RcTypefaceLoaderCompanion.shared.Empty),
      onError: { [weak self] message in
        if building { failure = message } else { self?.channel.invokeMethod("error", arguments: message) }
      },
      lenient: arguments["lenient"] as? Bool ?? false,
      opaque: false,
      soundHost: RcSoundHostCompanion.shared.None,
      controller: controller)
    building = false
    playing = failure == nil
    host.content = playing ? content : nil
    if let failure {
      channel.invokeMethod("error", arguments: failure)
    } else if arguments["document"] != nil {
      channel.invokeMethod("loaded", arguments: controller.names)
    }
  }

  private func setValues(_ values: [String: Any]) {
    // One that isn't a document has said so already, and takes no values.
    guard playing else { return }
    for name in shown.subtracting(values.keys) { _ = controller.clear(name: name) }
    for (name, value) in values {
      guard let value = value as? [Any], value.count == 2, !set(name, value) else { continue }
      channel.invokeMethod(
        "error", arguments: "the document takes no such value for \(name): \(value[1])")
    }
    shown = Set(values.keys)
  }

  /// What a Dart value can be in a document: an int is also a float, or a long where it is one.
  private func set(_ name: String, _ value: [Any]) -> Bool {
    switch (value[0] as? String, value[1]) {
    case ("text", let text as String): return controller.setString(name: name, value: text)
    case ("boolean", let on as Bool): return controller.setBoolean(name: name, value: on)
    case ("float", let number as NSNumber):
      return controller.setFloat(name: name, value: number.floatValue)
    case ("color", let number as NSNumber):
      return controller.setColor(name: name, argb: Int32(truncatingIfNeeded: number.int64Value))
    case ("time", let number as NSNumber):
      return controller.setLong(name: name, value: number.int64Value)
    case ("integer", let number as NSNumber):
      if let integer = Int32(exactly: number.int64Value),
        controller.setInteger(name: name, value: integer)
      {
        return true
      }
      return controller.setLong(name: name, value: number.int64Value)
        || controller.setFloat(name: name, value: number.floatValue)
    case ("floats", let list as FlutterStandardTypedData):
      let doubles = list.data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
      guard doubles.count <= Int(controller.maxFloatArrayValues) else { return false }
      let floats = KotlinFloatArray(size: Int32(doubles.count)) { index in
        KotlinFloat(float: Float(doubles[index.intValue]))
      }
      return controller.setFloatArray(name: name, values: floats)
    default: return false
    }
  }

  private func onEvent(_ event: RcPlayerEvent) {
    switch event {
    case let action as RcPlayerEventHostAction:
      channel.invokeMethod("event", arguments: ["id": Int(action.actionId)])
    case let action as RcPlayerEventHostActionMetadata:
      channel.invokeMethod(
        "event", arguments: ["id": Int(action.actionId), "metadata": action.metadata])
    case let action as RcPlayerEventHostNamedAction:
      channel.invokeMethod("event", arguments: ["name": action.name, "value": plain(action.value)])
    case let failure as RcPlayerEventPlaybackFailure:
      channel.invokeMethod("error", arguments: failure.reason)
    default: break
    }
  }

  private func plain(_ value: RcHostActionValue) -> Any {
    switch value {
    case let value as RcHostActionValueFloatValue: Double(value.value)
    case let value as RcHostActionValueIntegerValue: Int(value.value)
    case let value as RcHostActionValueTextValue: value.value
    case let value as RcHostActionValueFloatListValue: value.value.map { $0.doubleValue }
    default: NSNull()
    }
  }
}

/// Keeps a Compose view controller inside whichever controller shows this view.
private final class HostView: UIView {
  var content: UIViewController? {
    didSet {
      if let oldValue { remove(oldValue) }
      add()
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil, let content { remove(content) } else { add() }
  }

  private func add() {
    guard window != nil, let content, content.parent == nil, let parent = owner else { return }
    parent.addChild(content)
    content.view.frame = bounds
    content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    content.view.backgroundColor = .clear
    addSubview(content.view)
    content.didMove(toParent: parent)
  }

  private func remove(_ controller: UIViewController) {
    controller.willMove(toParent: nil)
    controller.view.removeFromSuperview()
    controller.removeFromParent()
  }

  private var owner: UIViewController? {
    sequence(first: next, next: { $0?.next }).lazy.compactMap { $0 as? UIViewController }.first
  }
}
