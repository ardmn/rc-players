package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The root's size: AndroidX's `RootLayoutComponent` is the size of its view whatever its content
 * measures, so a root under a host that pins the player fills it, and one under a host that leaves
 * it free still wraps (see [RcHostMinimum]).
 *
 * The conformance golds this guards are the `state_layout_*` family, whose pass-through
 * `StateLayout` sized the root to its active state (120x80 in a 300x200 player), and the
 * `collapsible_*_container_gone` / `_space_resize` golds, whose collapsible layout keeps none of
 * its children, goes GONE, and left the root at 0x0.
 */
class RcRootHostTest {
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

  /** A root whose only content is a 40x40 box: smaller than any host here. */
  private val document =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(
          componentId = 3,
          animationId = -1,
          horizontalPositioning = 1,
          verticalPositioning = 4,
        ),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)),
        end,
        end,
        end,
      ),
    )

  @OptIn(ExperimentalComposeUiApi::class, InternalComposeUiApi::class)
  private fun rootSize(content: @Composable () -> Unit): IntSize {
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        CompositionLocalProvider(LocalRcInspection provides true) { content() }
      }
    return try {
      scene.render(0L)
      fun find(node: SemanticsNode): SemanticsNode? =
        node.takeIf {
          it.config.getOrElseNullable(RcComponentKindKey) { null } == "RootLayoutComponent"
        } ?: node.children.firstNotNullOfOrNull(::find)
      val root = scene.semanticsOwners.firstNotNullOfOrNull { find(it.unmergedRootSemanticsNode) }
      checkNotNull(root) { "the player published no root" }.size
    } finally {
      scene.close()
    }
  }

  @Test
  fun aRootUnderAPinningHostFillsIt() {
    assertEquals(
      IntSize(100, 100),
      rootSize { RcComposePlayer(document, Modifier.fillMaxSize()) },
      "the root took its content's size, not the viewport the host pinned it to",
    )
  }

  @Test
  fun aRootUnderAFreeHostStillWrapsItsContent() {
    // `Box` relaxes the scene's minimum, so the player is offered 0..100 on each axis.
    assertEquals(
      IntSize(40, 40),
      rootSize { Box { RcComposePlayer(document, Modifier) } },
      "a host that leaves the player free should get the content's size, not every pixel offered",
    )
  }

  @Test
  fun theHostMinimumIsRaisedOnlyOnTheAxesTheRootDoesNotSize() {
    val incoming = Constraints(minWidth = 0, maxWidth = 300, minHeight = 0, maxHeight = 200)
    assertEquals(
      Constraints(minWidth = 300, maxWidth = 300, minHeight = 0, maxHeight = 200),
      incoming.withHostMinimum(300, 200, fillWidth = true, fillHeight = false),
    )
    // A minimum beyond the incoming maximum (the root's own animation narrowing it) is capped.
    assertEquals(
      Constraints(minWidth = 300, maxWidth = 300, minHeight = 150, maxHeight = 150),
      Constraints(maxWidth = 300, maxHeight = 150)
        .withHostMinimum(300, 200, fillWidth = true, fillHeight = true),
    )
  }
}
