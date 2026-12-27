# A vendor's extension, whole

An invented vendor's operations, from creation content to the player: initials worked out from a
name, a star filled to a rating, a tap that raises it, and a block repeated for each speaker. The
design is [RC_OEM_EXTENSIONS.md](../../docs/design/RC_OEM_EXTENSIONS.md). Never published.

| File | Half |
| --- | --- |
| `AcmeOperations.kt` | The wire: the operations and their codecs |
| `AcmeCreation.kt` | Creation: `rememberInitials`, `drawStar`, `cycle`, `EachText` |
| `RatingCard.kt` | Content that uses them |
| `AcmePlayerExtension.kt` (JVM) | The player: what each operation does |

The document can be made by a native Linux program, and comes out the same as on the JVM:

```sh
./gradlew :rc-creation-extension-sample:linkDebugExecutableLinuxX64
rc-creation/extension-sample/build/bin/linuxX64/debugExecutable/rc-creation-extension-sample.kexe \
  "Ada Lovelace" "Grace Hopper" | base64 -d > card.rc
```

`RC_EXTENSION_EVIDENCE_DIR=<directory>` makes `:rc-creation-extension-sample:jvmTest` write what the
player draws.
