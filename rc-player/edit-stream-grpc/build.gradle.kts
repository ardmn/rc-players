plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
}

// `:rc-player-edit-stream-grpc` — the stream session (`:rc-player-edit-stream`) as a gRPC service:
// one bidirectional call per player, each message one protocol frame (`rc_stream.proto`). Any gRPC
// transport carries it: HTTP/2 between machines, in-process, and on Android the binder
// (`grpc-binder`), so a player in one app follows a document another app's service creates. The
// methods are described by hand, with no protoc: their messages are the `.proto`'s, so a client in
// another language generates its stubs from that file. See docs/design/RC_STREAM.md.

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()

  android {
    namespace = "ee.schimke.composeai.rcplayer.editstream.grpc"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    // grpc-binder's own floor, above the player stack's: an app at a lower minSdk cannot use it.
    minSdk = 24
    withHostTest { isIncludeAndroidResources = true }
  }

  sourceSets {
    // What the JVM and Android share: the service, its client and the frame codec.
    val jvmShared by creating {
      dependsOn(commonMain.get())
      dependencies {
        api(project(":rc-player-edit-stream"))
        api(libs.grpc.api)
        api(libs.kotlinx.coroutines.core)
        implementation(libs.grpc.stub)
        implementation(libs.grpc.kotlin.stub)
      }
    }
    jvmMain.get().dependsOn(jvmShared)
    androidMain.get().dependsOn(jvmShared)
    androidMain.dependencies { api(libs.grpc.binder) }

    // The test creator both test targets use.
    jvmTest.get().kotlin.srcDir("src/jvmSharedTest/kotlin")
    getByName("androidHostTest").kotlin.srcDir("src/jvmSharedTest/kotlin")
    jvmTest.dependencies {
      implementation(kotlin("test"))
      implementation(libs.grpc.inprocess)
      implementation(libs.grpc.netty.shaded)
    }
    getByName("androidHostTest").dependencies {
      implementation(kotlin("test"))
      implementation(libs.junit)
      implementation(libs.robolectric)
      implementation(libs.robolectric.junit.platform)
    }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

apply(from = rootProject.file("gradle/robolectric-platforms.gradle.kts"))

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-edit-stream-grpc",
    displayName = "Remote Compose Player — Edit Stream over gRPC",
    description =
      "The Remote Compose stream session as a gRPC service and client: a player follows a live document by changesets over HTTP/2, in-process, or Android's binder between apps.",
  )
}
