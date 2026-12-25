package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcWithoutDefaultAnimationsTest by testSuite {
  test("wear omits only the disabled root spec") {
    val chosenBox = listOf(box(10)[0], chosen) + box(10).drop(1)
    val published =
      document(*rootLayout(*chosenBox.toTypedArray(), *box(20).toTypedArray()).toTypedArray())
        .withoutDefaultAnimations()
    val wear = published.adaptTo(RcTargetProfiles.WEAR_WIDGETS)
    assertTrue(wear.isPlayable, wear.violations.toString())
    val specs = specsByComponent(assertRoundTrips(wear.document))
    assertNull(specs[-1])
    assertEquals(chosen, specs[10])
    assertEquals(false, specs[20]?.isEnabled)
    assertEquals(
      false,
      specsByComponent(published.adaptTo(RcTargetProfiles.ANDROIDX).document)[-1]?.isEnabled,
    )
  }

  test("every component without a spec gets a disabled one") {
    val rewritten =
      assertRoundTrips(
        document(*rootLayout(*box(10).toTypedArray(), *box(20).toTypedArray()).toTypedArray())
          .withoutDefaultAnimations(),
      )
    val specs = specsByComponent(rewritten)
    assertEquals(setOf(-1, 10, 20), specs.keys, "the root and both boxes, never a content wrapper")
    specs.values.forEach { assertEquals(false, it?.isEnabled) }
  }

  test("a spec the document chose is kept") {
    val chosenBox = listOf(box(10)[0], chosen) + box(10).drop(1)
    val rewritten =
      assertRoundTrips(
        document(*rootLayout(*chosenBox.toTypedArray(), *box(20).toTypedArray()).toTypedArray())
          .withoutDefaultAnimations(),
      )
    val specs = specsByComponent(rewritten)
    assertEquals(chosen, specs[10])
    assertEquals(false, specs[20]?.isEnabled)
  }

  test("a document with nothing to add is returned as it is") {
    val once =
      document(*rootLayout(*box(10).toTypedArray()).toTypedArray()).withoutDefaultAnimations()
    assertSame(once, once.withoutDefaultAnimations())
  }
}

private val chosen =
  RcAnimationSpec(
    animationId = 7,
    motionDurationMillis = RcFloatWord.literal(500f),
    motionEasingType = 2,
    visibilityDurationMillis = RcFloatWord.literal(200f),
    visibilityEasingType = 1,
    enterAnimation = RcLayoutAnimation.FadeIn,
    exitAnimation = RcLayoutAnimation.FadeOut,
  )

private fun specsByComponent(
  document: ee.schimke.composeai.rcplayer.protocol.RcDocument,
): Map<Int, RcAnimationSpec?> {
  val root = assertNotNull(RcLayoutTree.build(RcDocumentLinker.link(document)))
  val specs = mutableMapOf<Int, RcAnimationSpec?>()
  fun visit(node: RcLayoutNode) {
    if (node !is RcLayoutNode.Content) specs[node.componentId] = node.modifiers.animationSpec
    when (node) {
      is RcLayoutNode.Root -> node.children.forEach(::visit)
      is RcLayoutNode.Content -> node.children.forEach(::visit)
      is RcLayoutNode.Box -> node.content?.let(::visit)
      else -> Unit
    }
  }
  visit(root)
  assertTrue(specs.isNotEmpty())
  return specs
}
