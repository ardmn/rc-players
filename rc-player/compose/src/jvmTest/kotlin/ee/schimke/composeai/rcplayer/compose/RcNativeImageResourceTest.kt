package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import kotlin.test.assertEquals
import kotlin.test.assertTrue

val RcNativeImageResourceTest by testSuite {
  test("published image button exports native images") {
    val bytes =
      checkNotNull(
          object {}
            .javaClass
            .getResourceAsStream("/rc-fixtures/ImageBackgroundRemoteButton-454x200.rc"),
        )
        .use { it.readBytes() }
    val snapshot = RcNativeSnapshotBridge.decode(bytes)

    assertEquals(1, snapshot.images.size)
    assertEquals(8, snapshot.images.single().width)
    assertEquals(8, snapshot.images.single().height)
    assertTrue(snapshot.root.children.isNotEmpty())
    assertTrue(
      snapshot.root
        .descendants()
        .flatMap { it.commands }
        .any { it.image != null || it.textureImageId == snapshot.images.single().id },
    )
    assertTrue(
      snapshot.root.descendants().any { node ->
        node.clickable &&
          node.commands.any { command -> command.textureImageId == snapshot.images.single().id }
      },
    )
    assertTrue(RcOpcodes.CANVAS_OPERATIONS !in snapshot.unsupportedOpcodes)
  }
}

private fun RcNativeNodeSnapshot.descendants(): Sequence<RcNativeNodeSnapshot> =
  sequenceOf(this) + children.asSequence().flatMap { it.descendants() }
