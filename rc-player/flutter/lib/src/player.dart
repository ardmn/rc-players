import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Something a document asks of its host.
sealed class RemoteComposeEvent {
  const RemoteComposeEvent();

  static RemoteComposeEvent? _from(Map<Object?, Object?> event) => switch (event) {
    {'id': final int id} => RemoteComposeAction(id, event['metadata'] as String?),
    {'name': final String name} => RemoteComposeNamedAction(name, event['value']),
    _ => null,
  };
}

/// A host action with the id the document's author chose.
class RemoteComposeAction extends RemoteComposeEvent {
  const RemoteComposeAction(this.id, [this.metadata]);

  final int id;
  final String? metadata;

  @override
  String toString() => 'RemoteComposeAction($id, $metadata)';
}

/// A host action with a name, and a value of the document's: a [String], [int], [double],
/// `List<double>` or null.
class RemoteComposeNamedAction extends RemoteComposeEvent {
  const RemoteComposeNamedAction(this.name, this.value);

  final String name;
  final Object? value;

  @override
  String toString() => 'RemoteComposeNamedAction($name, $value)';
}

/// Plays a Remote Compose document (`.rc`), filling the space this widget is given.
///
/// It is a native view drawn by the Compose player, on Android and iOS, so give it a size, with a
/// [SizedBox] or an [AspectRatio] for instance.
class RemoteComposePlayer extends StatefulWidget {
  const RemoteComposePlayer({
    super.key,
    required this.document,
    this.values = const {},
    this.brightness,
    this.lenient = false,
    this.onEvent,
    this.onLoaded,
    this.onError,
  });

  /// The document's bytes. Another list, with other bytes, plays from the start.
  final Uint8List document;

  /// The document's named values: a [String], [int], [double], [bool], [Color], [DateTime] or
  /// `List<double>` for each name. A change moves the document on screen, and a name left out goes
  /// back to the document's own value.
  final Map<String, Object> values;

  /// Which of the document's themes to draw: the system's unless set.
  final Brightness? brightness;

  /// Play a document with operations the player doesn't draw, without them.
  final bool lenient;

  final ValueChanged<RemoteComposeEvent>? onEvent;

  /// The document plays. The argument is the names it takes [values] for.
  final ValueChanged<List<String>>? onLoaded;

  /// The document can't be played, or a value in [values] is not one it takes.
  final ValueChanged<String>? onError;

  @override
  State<RemoteComposePlayer> createState() => _RemoteComposePlayerState();
}

class _RemoteComposePlayerState extends State<RemoteComposePlayer> {
  static const _viewType = 'ee.schimke.composeai/rcplayer';

  MethodChannel? _channel;
  // What the native view was last told.
  Uint8List? _document;
  bool? _lenient;
  String? _theme;
  Map<String, List<Object>>? _values;

  @override
  void didUpdateWidget(RemoteComposePlayer old) {
    super.didUpdateWidget(old);
    _send();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  void _created(int id) {
    _channel = MethodChannel('$_viewType/$id')..setMethodCallHandler(_onCall);
    _send();
  }

  Future<void> _onCall(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'loaded':
        widget.onLoaded?.call((call.arguments as List).cast());
      case 'error':
        widget.onError?.call(call.arguments as String);
      case 'event':
        if (RemoteComposeEvent._from(call.arguments as Map) case final event?) {
          widget.onEvent?.call(event);
        }
    }
  }

  void _send() {
    final MethodChannel? channel = _channel;
    if (channel == null) return;
    final String theme = widget.brightness?.name ?? 'system';
    final bool again = _lenient != widget.lenient || !listEquals(_document, widget.document);
    if (again || theme != _theme) {
      channel.invokeMethod<void>('play', {
        if (again) 'document': widget.document,
        'theme': theme,
        'lenient': widget.lenient,
      });
    }
    // Encoded, which copies: the app may change its own map or a list in it and build again.
    final Map<String, List<Object>> values = widget.values.map(
      (name, value) => MapEntry(name, _encode(name, value)),
    );
    if (again || !_same(_values, values)) channel.invokeMethod<void>('values', values);
    _document = widget.document;
    _lenient = widget.lenient;
    _theme = theme;
    _values = values;
  }

  static bool _same(Map<String, List<Object>>? a, Map<String, List<Object>> b) =>
      a != null &&
      a.length == b.length &&
      b.entries.every(
        (entry) => switch ((a[entry.key], entry.value)) {
          ([final type, final Float64List was], [final now, final Float64List list]) =>
            type == now && listEquals(was, list),
          (final was, final now) => listEquals(was, now),
        },
      );

  /// A value as `[type, value]`: the channel doesn't keep a colour or a time apart from an int.
  static List<Object> _encode(String name, Object value) => switch (value) {
    final String text => ['text', text],
    final bool on => ['boolean', on],
    final int number => ['integer', number],
    final double number => ['float', number],
    final Color color => ['color', color.toARGB32()],
    final DateTime time => ['time', time.millisecondsSinceEpoch],
    final List<double> list => ['floats', Float64List.fromList(list)],
    _ => throw ArgumentError.value(value, name, 'not a value a document takes'),
  };

  @override
  Widget build(BuildContext context) {
    final TextDirection direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => AndroidView(
        viewType: _viewType,
        layoutDirection: direction,
        onPlatformViewCreated: _created,
      ),
      TargetPlatform.iOS => UiKitView(
        viewType: _viewType,
        layoutDirection: direction,
        onPlatformViewCreated: _created,
      ),
      _ => throw UnsupportedError('rc_player_flutter draws on Android and iOS'),
    };
  }
}
