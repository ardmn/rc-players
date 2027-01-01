# iOS tests on Linux

Builds `RcNativePlayerCoreTests`, `RcNativePlayerUIKitTests` and `RcComposePlayerSwiftUITests` for iOS and runs them on arm64 Linux, in
[ios-lab](https://github.com/aglose/apksim-ios-lab) (`experimental/ios-linux-macho`): an open-source loader for iOS apps with its own UIKit,
Core Graphics and SwiftUI. Nothing of Apple's is used, neither to build nor to run. CI does this on every pull request that touches the
Swift package. `scripts/check-native-swift-ios-tests.sh` runs the same suites on Apple's simulator, which CI does on main and nightly.

```sh
scripts/ios-linux/test.sh                            # all three
scripts/ios-linux/test.sh RcNativePlayerUIKitTests   # one of them
```

That needs Docker and an arm64 machine: a Linux one, or a Mac with Docker or OrbStack. Logs are in `build/ios-linux`.

## What a failure means

The drawing is ios-lab's, not Apple's. If a test fails here and passes on Apple's simulator, ios-lab is at fault: fix it there, and add the fix
to `image/patches/ios-lab.patch` until it is merged. A test that fails on both is the player's.

The compiler is the one of ios-lab's libraries, Swift 6.2.4, which is older than the one in `swift-container.sh`. It can give up on a long
expression that the newer one type-checks ("unable to type-check this expression in reasonable time"): split the expression.

## The image

`ghcr.io/yschimke/ios-lab-runner` is our own build of ios-lab, as it publishes none yet, with the compiler and Swift Testing beside it.
`image/` has all that it is made from. To change it:

1. Edit `image/` and push the branch. The "iOS runner image" workflow publishes it in about 20 minutes, and its summary has the new line for
   `image.txt`.
2. Commit that line. `test.sh` refuses an `image.txt` that doesn't match `image/`.

`image/patches/` has:

- `ios-lab.patch`: upstream pull requests [37](https://github.com/aglose/apksim-ios-lab/pull/37),
  [40](https://github.com/aglose/apksim-ios-lab/pull/40), [41](https://github.com/aglose/apksim-ios-lab/pull/41),
  [42](https://github.com/aglose/apksim-ios-lab/pull/42), [43](https://github.com/aglose/apksim-ios-lab/pull/43) and
  [44](https://github.com/aglose/apksim-ios-lab/pull/44), and headers that Swift 6 code needs: `Sendable` on `URLSession` and the locks, and
  constants declared as such. Drop a part when `IOS_LAB_COMMIT` has it.
- `swift-testing.patch`: declarations that ios-lab's SDK lacks, and its exit tests turned off.

The licences of what is in the image are in its `/opt/ios-lab/licenses`, with the patches.
