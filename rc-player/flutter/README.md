# Remote Compose for Flutter

`RemoteComposePlayer` plays a Remote Compose document (`.rc`) in a Flutter app. It is a native view
drawn by [`rc-player-compose`](../compose), the same player on Android and iOS, so a document looks and
behaves as it does in a Compose app.

> Prototype: used from a checkout of this repository. It is not on pub.dev yet.

```dart
SizedBox(
  height: 160,
  child: RemoteComposePlayer(
    document: bytes,
    values: {'USER:title': 'Oats', 'USER:count': count},
    onEvent: (event) {
      if (event case RemoteComposeNamedAction(name: 'add')) setState(() => count++);
    },
    onError: (message) {},
  ),
)
```

- Give it a size: the document fills it.
- `values` are the document's named values. A change moves the document on screen; `onLoaded` lists the
  names it takes.
- A document the player can't draw is an `onError`. `lenient: true` plays one with operations it
  doesn't draw, without them.

Each player is a native view with its own composition. For a card whose design comes from a catalog,
[Livery](https://livery.coo.ee/) has a Flutter package of its own.

## Set up

**Android**: Android 7 and `compileSdk` 37.1, which Compose 1.13 asks for. In
`android/app/build.gradle.kts`:

```kotlin
android {
  compileSdk { version = release(37) { minorApiLevel = 1 } }
}
```

The plugin needs `RcComposePlayerView`, from the first rc-players release after 5.0.0. Until then,
publish this checkout to `~/.m2`, add `mavenLocal()` to the app's repositories and set the
`rcPlayersVersion` Gradle property to the version you published.

**iOS**: iOS 15, on a device or an Apple silicon simulator, with CocoaPods. Build the framework on a Mac:

```sh
./gradlew :rc-player-compose:assembleRcComposePlayerReleaseXCFramework
export RC_COMPOSE_PLAYER_XCFRAMEWORK=$PWD/rc-player/compose/build/XCFrameworks/release/RcComposePlayer.xcframework
```

Compose has no x86_64 simulator build. Flutter's own settings replace what the pod excludes, so to run
on a simulator add this at the end of `ios/Flutter/Debug.xcconfig` and `ios/Flutter/Release.xcconfig`,
after `#include "Generated.xcconfig"`:

```
EXCLUDED_ARCHS[sdk=iphonesimulator*]=i386 x86_64
```

## Work on it

```sh
flutter analyze && flutter test
```
