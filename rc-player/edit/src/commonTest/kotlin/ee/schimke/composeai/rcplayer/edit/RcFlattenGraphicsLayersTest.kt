package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertSame
import kotlin.test.assertTrue

class RcFlattenGraphicsLayersTest {
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

  private fun layer(vararg attrs: Pair<Int, RcFloatWord>): RcGraphicsLayerModifier =
    RcGraphicsLayerModifier(
      attrs.map { (index, word) -> RcGraphicsLayerAttribute.FloatValue(index, word) },
    )

  private fun bgLiteral(alpha: Float = 1f): RcBackgroundModifier =
    RcBackgroundModifier(
      flags = 0,
      colorId = 0,
      reserved1 = 0,
      reserved2 = 0,
      red = RcFloatWord.literal(0.2f),
      green = RcFloatWord.literal(0.4f),
      blue = RcFloatWord.literal(0.6f),
      alpha = RcFloatWord.literal(alpha),
      shapeType = 0,
    )

  private fun bgColorRef(colorId: Int): RcBackgroundModifier =
    RcBackgroundModifier(
      flags = RcBackgroundModifier.COLOR_REFERENCE_FLAG,
      colorId = colorId,
      reserved1 = 0,
      reserved2 = 0,
      red = RcFloatWord.literal(0f),
      green = RcFloatWord.literal(0f),
      blue = RcFloatWord.literal(0f),
      alpha = RcFloatWord.literal(0f),
      shapeType = 0,
    )

  private fun parentWithChildLayer(
    childLayer: RcGraphicsLayerModifier,
    childHeight: RcHeightModifier = RcHeightModifier(1, RcFloatWord.literal(0f)), // FILL
    childBg: RcBackgroundModifier = bgLiteral(1f),
    extraPrefix: List<RcOperation> = emptyList(),
    extraChildOps: List<RcOperation> = emptyList(),
  ): RcDocument =
    document(
      *extraPrefix.toTypedArray(),
      RcBoxLayout(1, 0, 0, 0),
      RcHeightModifier(0, RcFloatWord.literal(200f)), // EXACT 200px
      RcLayoutContent(-1),
      RcBoxLayout(2, 0, 0, 0),
      childHeight,
      childLayer,
      childBg,
      RcLayoutContent(-1),
      *extraChildOps.toTypedArray(),
      end,
      end,
      end,
      end,
    )

  @Test
  fun stripsIdentityLayerAndKeepsComponent() {
    val doc =
      parentWithChildLayer(
        layer(
          RcGraphicsLayerModifier.ROTATION_X to RcFloatWord.literal(0f),
          RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(1f),
          RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y to RcFloatWord.literal(0f),
        ),
      )
    val flattened = assertRoundTrips(doc.flattenGraphicsLayers())
    assertTrue(flattened.operations.none { it is RcGraphicsLayerModifier })
    assertEquals(2, flattened.operations.count { it is RcBoxLayout })
  }

  @Test
  fun dropsInvisibleLayerSubtree() {
    for (invisibleLayer in
      listOf(
        layer(RcGraphicsLayerModifier.ROTATION_X to RcFloatWord.literal(86f)),
        layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(0f)),
        layer(RcGraphicsLayerModifier.SCALE_X to RcFloatWord.literal(0f)),
      )) {
      val flattened = assertRoundTrips(parentWithChildLayer(invisibleLayer).flattenGraphicsLayers())
      assertTrue(flattened.operations.none { it is RcGraphicsLayerModifier })
      assertEquals(1, flattened.operations.count { it is RcBoxLayout })
      assertTrue(flattened.operations.none { it is RcBackgroundModifier })
    }
  }

  @Test
  fun scalesFillHeightByCosineOfRotationX() {
    val doc =
      parentWithChildLayer(
        layer(RcGraphicsLayerModifier.ROTATION_X to RcFloatWord.literal(60f)),
        childHeight = RcHeightModifier(1, RcFloatWord.literal(0f)), // FILL -> 200 * cos(60°) = 100
      )
    val flattened = assertRoundTrips(doc.flattenGraphicsLayers())
    assertTrue(flattened.operations.none { it is RcGraphicsLayerModifier })
    val heights = flattened.operations.filterIsInstance<RcHeightModifier>()
    assertEquals(2, heights.size)
    assertEquals(0, heights[1].type)
    assertEquals(100f, heights[1].value.value, 0.5f)
  }

  @Test
  fun foldsTranslucentAlphaIntoSingleColorIdBackgroundOrSingleImage() {
    val bgDoc =
      parentWithChildLayer(
        layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(0.5f)),
        childBg = bgColorRef(colorId = 50),
        extraPrefix = listOf(RcColorConstant(50, 0xFF336699.toInt())),
      )
    val flattenedBg = assertRoundTrips(bgDoc.flattenGraphicsLayers())
    assertTrue(flattenedBg.operations.none { it is RcGraphicsLayerModifier })
    val bg = flattenedBg.operations.filterIsInstance<RcBackgroundModifier>().single()
    assertFalse(bg.usesColorId)
    assertEquals(0.5f, bg.alpha.value, 0.01f)

    val imageDoc =
      document(
        RcBoxLayout(1, 0, 0, 0),
        RcHeightModifier(0, RcFloatWord.literal(200f)),
        RcLayoutContent(-1),
        RcImageLayout(3, 0, 10, 0, RcFloatWord.literal(0.8f)),
        layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(0.5f)),
        end,
        end,
        end,
      )
    val flattenedImg = assertRoundTrips(imageDoc.flattenGraphicsLayers())
    assertTrue(flattenedImg.operations.none { it is RcGraphicsLayerModifier })
    val img = flattenedImg.operations.filterIsInstance<RcImageLayout>().single()
    assertEquals(0.4f, img.alpha.value, 0.01f)
  }

  @Test
  fun retainsTranslucentLayerWithOverlappingDrawsOrUnsupportedContent() {
    val overlapping =
      parentWithChildLayer(
        layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(0.5f)),
        childBg = bgLiteral(1f),
        extraChildOps = listOf(RcImageLayout(3, 0, 10, 0, RcFloatWord.literal(1f)), end),
      )
    assertSame(overlapping, overlapping.flattenGraphicsLayers())

    val withText =
      parentWithChildLayer(
        layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord.literal(0.5f)),
        childBg = bgLiteral(1f),
        extraChildOps =
          listOf(
            ee.schimke.composeai.rcplayer.protocol.RcTextLayout(
              componentId = 4,
              animationId = 0,
              textId = 1,
              color = 0xFFFFFFFF.toInt(),
              fontSize = RcFloatWord.literal(14f),
              fontStyle = 0,
              fontWeight = RcFloatWord.literal(400f),
              fontFamilyId = -1,
              textAlignAndFlags = 0,
              overflow = 0,
              maxLines = 1,
            ),
            end,
          ),
      )
    assertSame(withText, withText.flattenGraphicsLayers())
  }

  @Test
  fun leavesDynamicAndNonUnitScaleLayersUntouched() {
    val dynamic =
      parentWithChildLayer(layer(RcGraphicsLayerModifier.ALPHA to RcFloatWord(0x7fc00000 or 42)))
    assertSame(dynamic, dynamic.flattenGraphicsLayers())

    val scaled =
      parentWithChildLayer(layer(RcGraphicsLayerModifier.SCALE_X to RcFloatWord.literal(0.5f)))
    assertSame(scaled, scaled.flattenGraphicsLayers())
  }

  @Test
  fun returnsSameDocumentWhenNoGraphicsLayersExist() {
    val doc = document(*rootLayout(*box(10).toTypedArray()).toTypedArray())
    assertSame(doc, doc.flattenGraphicsLayers())
  }
}
