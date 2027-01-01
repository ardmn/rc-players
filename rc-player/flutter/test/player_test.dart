import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rc_player_flutter/rc_player_flutter.dart';

const platforms = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

/// The native side: what each view was told, and a way to answer.
class FakePlayer {
  FakePlayer() {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method != 'create') return call.method == 'resize' ? call.arguments : null;
      id = (call.arguments as Map)['id'] as int;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      return id;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));
  }

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final List<MethodCall> calls = [];
  late int id;

  MethodChannel get channel => MethodChannel('ee.schimke.composeai/rcplayer/$id');

  Future<void> say(String method, Object arguments) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );
}

Widget sized(Widget child) => Center(child: SizedBox(width: 100, height: 50, child: child));

void main() {
  testWidgets('plays a document once, and sends only what changes', (tester) async {
    final fake = FakePlayer();
    final document = Uint8List.fromList([1, 2, 3]);
    Widget player({
      Map<String, Object> values = const {},
      Brightness? brightness,
      Uint8List? other,
    }) => sized(
      RemoteComposePlayer(document: other ?? document, values: values, brightness: brightness),
    );
    await tester.pumpWidget(player(values: {'title': 'Oats'}));
    await tester.pump();
    expect(fake.calls.map((c) => c.method), ['play', 'values']);
    expect(fake.calls[0].arguments, {'document': document, 'theme': 'system', 'lenient': false});
    expect(fake.calls[1].arguments, {
      'title': ['text', 'Oats'],
    });

    fake.calls.clear();
    await tester.pumpWidget(player(values: {'title': 'Oats'}));
    await tester.pumpWidget(player(values: {'title': 'Oats'}, other: Uint8List.fromList(document)));
    expect(fake.calls, isEmpty, reason: 'nothing changed');

    await tester.pumpWidget(player(values: {'title': 'Rice'}));
    await tester.pumpWidget(player(values: {'title': 'Rice'}, brightness: Brightness.dark));
    expect(fake.calls.map((c) => c.method), ['values', 'play']);
    expect(fake.calls.last.arguments, {'theme': 'dark', 'lenient': false});

    fake.calls.clear();
    await tester.pumpWidget(player(values: {'title': 'Rice'}, other: Uint8List(1)));
    expect(fake.calls.map((c) => c.method), [
      'play',
      'values',
    ], reason: 'a new one needs its values');
  }, variant: platforms);

  testWidgets('sends a value the app changed in place', (tester) async {
    final fake = FakePlayer();
    final points = [1.0, 2.0];
    final values = <String, Object>{'points': points, 'count': 3};
    Widget build() => sized(RemoteComposePlayer(document: Uint8List(1), values: values));
    await tester.pumpWidget(build());
    await tester.pump();
    fake.calls.clear();
    await tester.pumpWidget(build());
    expect(fake.calls, isEmpty);
    points[1] = 5;
    await tester.pumpWidget(build());
    expect((fake.calls.single.arguments as Map)['points'], [
      'floats',
      [1.0, 5.0],
    ]);
    values['count'] = 3.0;
    await tester.pumpWidget(build());
    expect((fake.calls.last.arguments as Map)['count'], ['float', 3.0]);
  }, variant: platforms);

  testWidgets('keeps the types apart that the channel would not', (tester) async {
    final fake = FakePlayer();
    await tester.pumpWidget(
      sized(
        RemoteComposePlayer(
          document: Uint8List(1),
          values: {
            'int': 3,
            'double': 3.0,
            'bool': true,
            'color': const Color(0xff112233),
            'time': DateTime.fromMillisecondsSinceEpoch(1000),
            'list': const [1.0, 2.0],
          },
        ),
      ),
    );
    await tester.pump();
    expect(fake.calls.last.arguments, {
      'int': ['integer', 3],
      'double': ['float', 3.0],
      'bool': ['boolean', true],
      'color': ['color', 0xff112233],
      'time': ['time', 1000],
      'list': [
        'floats',
        [1.0, 2.0],
      ],
    });
  }, variant: platforms);

  testWidgets('tells the app what the document asks', (tester) async {
    final fake = FakePlayer();
    final heard = <Object>[];
    await tester.pumpWidget(
      sized(
        RemoteComposePlayer(
          document: Uint8List(1),
          onEvent: heard.add,
          onLoaded: heard.add,
          onError: heard.add,
        ),
      ),
    );
    await tester.pump();
    await fake.say('loaded', ['title']);
    await fake.say('event', {'id': 7, 'metadata': 'm'});
    await fake.say('event', {'name': 'add', 'value': 1.5});
    await fake.say('event', {'name': 'open', 'value': null});
    await fake.say('error', 'no');
    expect(heard.map((e) => '$e'), [
      '[title]',
      'RemoteComposeAction(7, m)',
      'RemoteComposeNamedAction(add, 1.5)',
      'RemoteComposeNamedAction(open, null)',
      'no',
    ]);
  }, variant: platforms);
}
