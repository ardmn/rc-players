package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleLookup
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleModifier
import ee.schimke.composeai.rcplayer.protocol.RcPropertyKeys
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcPropertyBundleRuntimeTest by testSuite {
  test("lookup resolves explicit self and content enclosing bundles") {
    val document =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
        operations =
          listOf(
            RcBoxLayout(10, -1, 0, 0),
            RcPropertyBundleModifier(
              bundleId = 1,
              parentBundleId = -1,
              properties =
                linkedMapOf(RcPropertyKeys.FOCUSED to 1, RcPropertyKeys.PROPERTY_PRESSED to 0),
            ),
            RcPropertyBundleLookup(
              valueId = 50,
              componentId = RcPropertyBundleLookup.SELF_COMPONENT_ID,
              propertyId = RcPropertyKeys.FOCUSED,
              defaultValue = -1,
            ),
            RcLayoutContent(11),
            RcPropertyBundleLookup(
              valueId = 51,
              componentId = RcPropertyBundleLookup.SELF_COMPONENT_ID,
              propertyId = RcPropertyKeys.PROPERTY_PRESSED,
              defaultValue = 99,
            ),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcPropertyBundleLookup(
              valueId = 52,
              componentId = 10,
              propertyId = RcPropertyKeys.FOCUSED,
              defaultValue = -1,
            ),
            RcPropertyBundleLookup(
              valueId = 53,
              componentId = 10,
              propertyId = RcPropertyKeys.CAN_FOCUS,
              defaultValue = 77,
            ),
            RcPropertyBundleLookup(
              valueId = 54,
              componentId = 999,
              propertyId = RcPropertyKeys.FOCUSED,
              defaultValue = 88,
            ),
            RcIntegerExpression(
              outId = 60,
              mask = 0x5,
              values = listOf(51, 10, RcIntegerExpression.ADD),
            ),
          ),
      )

    val linked = RcDocumentLinker.link(document).operations
    val state = RcPlayerState(document)
    state.applyLayoutContentStateOperations(linked)
    assertEquals(1, state.integer(50))
    assertEquals(0, state.integer(51))
    assertEquals(1, state.integer(52))
    assertEquals(77, state.integer(53))
    assertEquals(88, state.integer(54))
    assertEquals(10, state.integer(60))

    assertTrue(state.setComponentProperty(10, RcPropertyKeys.PROPERTY_PRESSED, 1))
    state.applyLayoutContentStateOperations(linked)
    assertEquals(1, state.componentProperty(10, RcPropertyKeys.PROPERTY_PRESSED))
    assertEquals(1, state.integer(51))
    assertEquals(11, state.integer(60))
  }

  test("set component property enforces max entries cap") {
    val document =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
        operations = listOf(RcBoxLayout(10, -1, 0, 0), RcNoArg(RcOpcodes.CONTAINER_END)),
      )

    val state = RcPlayerState(document)
    for (key in 0 until RcPropertyBundleModifier.MAX_ENTRIES) {
      assertTrue(state.setComponentProperty(10, key, key * 2))
    }
    // New key beyond cap is rejected without throwing.
    assertFalse(state.setComponentProperty(10, 9999, 1))
    assertEquals(-1, state.componentProperty(10, 9999, defaultValue = -1))
    // Updating an existing key still succeeds.
    assertTrue(state.setComponentProperty(10, 0, 123))
    assertEquals(123, state.componentProperty(10, 0))
  }

  test("float animation falls back to standard on malformed or unknown easing") {
    val standard = RcFloatAnimation(listOf(RcFloatWord.literal(1f), RcFloatWord(1)))
    standard.setInitial(0f)
    standard.setTarget(100f)
    val expected = standard.value(0.5f)

    val shortCustom =
      RcFloatAnimation(
        listOf(RcFloatWord.literal(1f), RcFloatWord(11), RcFloatWord.literal(0.1f)),
      )
    shortCustom.setInitial(0f)
    shortCustom.setTarget(100f)
    assertEquals(expected, shortCustom.value(0.5f), 0.001f)

    val emptySpline = RcFloatAnimation(listOf(RcFloatWord.literal(1f), RcFloatWord(12)))
    emptySpline.setInitial(0f)
    emptySpline.setTarget(100f)
    assertEquals(expected, emptySpline.value(0.5f), 0.001f)

    val unknownType = RcFloatAnimation(listOf(RcFloatWord.literal(1f), RcFloatWord(99)))
    unknownType.setInitial(0f)
    unknownType.setTarget(100f)
    assertEquals(expected, unknownType.value(0.5f), 0.001f)
  }

  test("themed property bundle lookup respects requested theme") {
    val document =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
        operations =
          listOf(
            RcBoxLayout(10, -1, 0, 0),
            RcPropertyBundleModifier(
              bundleId = 1,
              parentBundleId = -1,
              properties = linkedMapOf(RcPropertyKeys.FOCUSED to 1, RcPropertyKeys.CAN_FOCUS to 2),
            ),
            ee.schimke.composeai.rcplayer.protocol.RcTheme(
              ee.schimke.composeai.rcplayer.protocol.RcTheme.LIGHT,
            ),
            RcPropertyBundleLookup(
              valueId = 50,
              componentId = RcPropertyBundleLookup.SELF_COMPONENT_ID,
              propertyId = RcPropertyKeys.FOCUSED,
              defaultValue = -1,
            ),
            ee.schimke.composeai.rcplayer.protocol.RcTheme(
              ee.schimke.composeai.rcplayer.protocol.RcTheme.DARK,
            ),
            RcPropertyBundleLookup(
              valueId = 50,
              componentId = RcPropertyBundleLookup.SELF_COMPONENT_ID,
              propertyId = RcPropertyKeys.CAN_FOCUS,
              defaultValue = -1,
            ),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val linked = RcDocumentLinker.link(document).operations
    val lightState = RcPlayerState(document)
    lightState.applyLayoutContentStateOperations(
      linked,
      ee.schimke.composeai.rcplayer.protocol.RcTheme.LIGHT,
    )
    assertEquals(1, lightState.integer(50))

    val darkState = RcPlayerState(document)
    darkState.applyLayoutContentStateOperations(
      linked,
      ee.schimke.composeai.rcplayer.protocol.RcTheme.DARK,
    )
    assertEquals(2, darkState.integer(50))
  }

  test("set component property preserves frame clock") {
    val document =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
        operations = listOf(RcBoxLayout(10, -1, 0, 0), RcNoArg(RcOpcodes.CONTAINER_END)),
      )
    val state = RcPlayerState(document)
    state.beginFrame(timeSeconds = 3.5f)
    assertEquals(
      3.5f,
      state.float(ee.schimke.composeai.rcplayer.protocol.RcSystemVariables.ANIMATION_TIME),
    )

    assertTrue(state.setComponentProperty(10, RcPropertyKeys.PROPERTY_PRESSED, 1))
    assertEquals(
      3.5f,
      state.float(ee.schimke.composeai.rcplayer.protocol.RcSystemVariables.ANIMATION_TIME),
    )
  }
}
