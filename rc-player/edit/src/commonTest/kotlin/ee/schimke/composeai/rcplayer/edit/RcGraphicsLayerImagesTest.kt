package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.math.abs
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcGraphicsLayerImagesTest by testSuite {
  testFixture {
    object {
      val pictures = mutableListOf<RcLayerPicture>()

      val rasterizer = RcLayerRasterizer {
        pictures += it
        RcLayerImage(byteArrayOf(it.componentId.toByte()), it.imageWidth, it.imageHeight)
      }

      fun RcDocument.captured() = graphicsLayersAsImages(rasterizer) { sizes[it] }
    }
  } asContextForEach
    {
      test("a tilt becomes an image where it is drawn") {
        val source =
          nested(
            layer(
              RcGraphicsLayerModifier.ROTATION_X to word(60f),
              RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X to word(0.5f),
            ),
            background,
          )
        val result = source.captured()
        assertEquals(listOf(2), result.images)
        assertEquals(emptyList(), result.skipped)

        val picture = pictures.single()
        assertEquals(200 to 100, picture.width to picture.height)
        assertTrue(picture.document.operations.none { it is RcGraphicsLayerModifier })
        assertTrue(background in picture.document.operations)
        assertEquals(200 to 100, picture.document.header.width to picture.document.header.height)
        // Hinged at its top, which stays; its foot is nearer: 576 / (576 - 100 sin 60) as wide.
        val near = 576f / (576f - 86.6025f)
        val draw = result.document.operations.filterIsInstance<RcDrawBitmap>().single()
        assertAt(
          0f to 0f,
          draw.left.value + picture.maps(0f, 0f).first to picture.maps(0f, 0f).second,
        )
        assertAt(
          100f + 100f * near to 50f * near,
          draw.left.value + picture.maps(200f, 100f).first to picture.maps(200f, 100f).second,
        )
        assertEquals(-18f, draw.left.value)
        assertEquals(236, picture.imageWidth)
        assertEquals(59, picture.imageHeight)

        // The component keeps its id and size, and draws the image alone.
        val operations = assertRoundTrips(result.document).operations
        assertTrue(operations.none { it is RcGraphicsLayerModifier || it == background })
        assertEquals(1, operations.count { it is RcBoxLayout && it.componentId == 2 })
        assertTrue(RcWidthModifier(0, word(200f)) in operations)
        assertContentEquals(
          byteArrayOf(2),
          operations.filterIsInstance<RcBitmapData>().single().data,
        )
      }

      test("turns about each axis go the way android turns them") {
        fun corner(vararg attributes: Pair<Int, RcFloatWord>): Pair<Float, Float> {
          pictures.clear()
          val result = nested(layer(*middle, *attributes), background).captured()
          val draw = result.document.operations.filterIsInstance<RcDrawBitmap>().single()
          val (x, y) = pictures.single().maps(200f, 100f)
          return x + draw.left.value to y + draw.top.value
        }
        // Clockwise about the middle: the bottom right corner goes to the bottom left.
        assertAt(50f to 150f, corner(RcGraphicsLayerModifier.ROTATION_Z to word(90f)))
        // The right edge goes away from the viewer: 100 cos 60 across, seen from 576 + 100 sin 60.
        val far = 576f / (576f + 86.6025f)
        assertAt(
          100f + 50f * far to 50f + 50f * far,
          corner(RcGraphicsLayerModifier.ROTATION_Y to word(60f)),
        )
        assertAt(
          210f to 120f,
          corner(
            RcGraphicsLayerModifier.TRANSLATION_X to word(10f),
            RcGraphicsLayerModifier.SCALE_Y to word(1.4f),
          ),
        )
      }

      test("an attribute worked out from a size is read") {
        val source =
          nested(
            layer(RcGraphicsLayerModifier.TRANSLATION_X to reference(50)),
            background,
            before = listOf(RcComponentValue(RcComponentValue.WIDTH, 1, 50)),
          )
        val result = source.captured()
        assertEquals(listOf(2), result.images)
        assertEquals(
          400f,
          result.document.operations.filterIsInstance<RcDrawBitmap>().single().left.value,
        )
      }

      test("a hosts value is captured as it stands") {
        val result =
          nested(
              layer(RcGraphicsLayerModifier.TRANSLATION_X to reference(50)),
              background,
              before = listOf(RcNamedVariable(50, 1, "USER:open"), RcFloatConstant(50, word(30f))),
            )
            .captured()
        assertEquals(listOf(2), result.images)
        assertEquals(
          30f,
          result.document.operations.filterIsInstance<RcDrawBitmap>().single().left.value,
        )
        assertTrue(RcNamedVariable(50, 1, "USER:open") in result.document.operations)
      }

      test("a layer inside another is part of its image") {
        val source =
          document(
            *rootLayout(
                RcBoxLayout(1, -1, 0, 0),
                layer(RcGraphicsLayerModifier.ROTATION_Z to word(5f)),
                RcLayoutContent(-10),
                RcBoxLayout(2, -1, 0, 0),
                layer(RcGraphicsLayerModifier.ROTATION_X to word(20f)),
                background,
                RcLayoutContent(-20),
                END,
                END,
                END,
                END,
              )
              .toTypedArray(),
          )
        val result = source.captured()
        assertEquals(listOf(2, 1), result.images)
        assertTrue(
          pictures.all { p -> p.document.operations.none { it is RcGraphicsLayerModifier } },
        )
        assertEquals(1, pictures.last().document.operations.count { it is RcBitmapData })
        assertEquals(
          1,
          result.document.optimize().operations.count { it is RcBitmapData },
          "only the outer image is drawn",
        )
      }

      test("layers that need no image get none") {
        val identity =
          nested(layer(RcGraphicsLayerModifier.ALPHA to word(1f)), background).captured()
        assertTrue(identity.document.operations.none { it is RcGraphicsLayerModifier })
        val faded =
          nested(layer(RcGraphicsLayerModifier.ALPHA to word(0.5f)), background).captured()
        assertTrue(faded.document.operations.none { it is RcGraphicsLayerModifier })
        assertEquals(
          0.5f,
          faded.document.operations.filterIsInstance<RcBackgroundModifier>().single().alpha.value,
        )
        // Unseen, it still takes its space.
        val gone = nested(layer(RcGraphicsLayerModifier.ALPHA to word(0f)), background).captured()
        assertTrue(background !in gone.document.operations)
        assertTrue(RcWidthModifier(0, word(200f)) in gone.document.operations)
        listOf(identity, faded, gone).forEach {
          assertEquals(emptyList(), it.images)
          assertEquals(emptyList(), it.skipped)
        }
        assertTrue(pictures.isEmpty())
      }

      /** Clearing in it must reveal what is behind it, not erase that too. */
      test("a layer drawn off screen as a group becomes an image") {
        val offscreen =
          RcGraphicsLayerAttribute.IntValue(
            RcGraphicsLayerModifier.COMPOSITING_STRATEGY,
            RcGraphicsLayerModifier.COMPOSITING_STRATEGY_OFFSCREEN,
          )
        val alpha = RcGraphicsLayerAttribute.FloatValue(RcGraphicsLayerModifier.ALPHA, word(0.5f))
        for (attributes in listOf(listOf(offscreen), listOf(offscreen, alpha))) {
          val result = nested(RcGraphicsLayerModifier(attributes), background).captured()
          assertEquals(listOf(2), result.images)
          assertTrue(result.document.operations.none { it is RcGraphicsLayerModifier })
        }
      }

      test("what an image cannot stand in for is left") {
        val tilt = RcGraphicsLayerModifier.ROTATION_X to word(30f)
        val bitmap = RcBitmapData(90, 4, 4, 0, 0, byteArrayOf(1))
        val drawnTo = listOf(RcDrawToBitmap(90, 0, 0), square(word(2f)), RcDrawToBitmap(0, 0, 0))
        val shown = RcDrawBitmap(90, word(0f), word(0f), word(4f), word(4f), 0)
        val clear = listOf(18)
        // Two colours, the second written as a blend mode is, no stops, and a line.
        val gradient = listOf(11, 2, -1, 18, 0, 0, 0, 0, 0, 0)
        val left =
          mapOf(
            "a value the host never gave" to
              nested(
                layer(RcGraphicsLayerModifier.ROTATION_X to reference(50)),
                before = listOf(RcNamedVariable(50, 1, "USER:tilt")),
              ),
            "turning with the clock" to
              nested(layer(RcGraphicsLayerModifier.ROTATION_Z to reference(SECONDS))),
            "a shadow" to nested(layer(tilt, RcGraphicsLayerModifier.SHADOW_ELEVATION to word(4f))),
            "raised on its own" to nested(layer(RcGraphicsLayerModifier.TRANSLATION_Z to word(4f))),
            "padding outside its size" to
              nested(
                RcPaddingModifier(word(1f), word(1f), word(1f), word(1f)),
                RcWidthModifier(0, word(200f)),
                layer(tilt),
              ),
            "padding outside its layer" to
              nested(
                RcPaddingModifier(word(1f), word(1f), word(1f), word(1f)),
                layer(tilt),
                background,
              ),
            "drawing by the window's width" to
              nested(
                layer(tilt),
                content = listOf(square(reference(RcSystemVariables.WINDOW_WIDTH))),
              ),
            "drawing by an unknown size outside it" to
              nested(
                layer(tilt),
                content = listOf(square(reference(62))),
                before = listOf(RcComponentValue(RcComponentValue.HEIGHT, 9, 62)),
              ),
            "a ripple its layer moves" to nested(RcRippleModifier, layer(tilt), background),
            "padding between its layer and what it draws" to
              nested(
                layer(tilt),
                RcPaddingModifier(word(1f), word(1f), word(1f), word(1f)),
                background,
              ),
            "padding outside its taps" to
              nested(
                RcPaddingModifier(word(1f), word(1f), word(1f), word(1f)),
                RcClickModifier,
                END,
                layer(RcGraphicsLayerModifier.ALPHA to word(0.5f)),
                background,
                content =
                  listOf(RcBoxLayout(3, -1, 0, 0), background, RcLayoutContent(-30), END, END),
              ),
            "drawing by where on the page it is" to
              nested(
                layer(tilt),
                content =
                  listOf(
                    RcComponentValue(RcComponentValue.ROOT_X, 2, 62),
                    square(reference(62)),
                  ),
              ),
            "drawing straight into its component" to nested(layer(tilt), square(word(10f))),
            "a baseline its row aligns it by" to
              nested(
                layer(tilt),
                RcAlignByModifier(reference(RcAlignByModifier.FIRST_BASELINE_ID), 0),
              ),
            "an offset inside its layer" to
              nested(layer(tilt), background, RcOffsetModifier(word(4f), word(4f))),
            "an offset between what it draws and its layer" to
              nested(background, RcOffsetModifier(word(4f), word(4f)), layer(tilt)),
            "a size inside it read from outside" to
              nested(
                layer(tilt),
                content = listOf(RcBoxLayout(3, -1, 0, 0), RcLayoutContent(-30), END, END),
                before = listOf(RcComponentValue(RcComponentValue.WIDTH, 3, 61)),
              ),
            "a value a loop inside it works out, read from outside" to
              nested(
                  layer(tilt),
                  content =
                    listOf(
                      RcCanvasLayout(3, -1),
                      RcLayoutContent(-30),
                      RcLoopOperation(80, word(0f), word(1f), word(4f)),
                      RcFloatExpression(81, listOf(reference(80), word(2f)), null),
                      END,
                      END,
                      END,
                    ),
                )
                .let { it.copy(operations = it.operations + square(reference(81))) },
            "a function defined outside it" to
              nested(
                layer(tilt),
                content = listOf(RcFloatFunctionCall(70, listOf(word(1f)))),
                before = listOf(RcFloatFunctionDefine(70, listOf(71)), square(reference(71)), END),
              ),
            "a value a condition outside it sets" to
              nested(
                layer(tilt),
                content = listOf(square(reference(72))),
                before =
                  listOf(
                    RcConditionalOperations(0, word(1f), word(2f)),
                    RcFloatConstant(72, word(5f)),
                    END,
                  ),
              ),
            "a value worked out from one a condition outside it sets" to
              nested(
                layer(tilt),
                content = listOf(square(reference(73))),
                before =
                  listOf(
                    RcConditionalOperations(0, word(1f), word(2f)),
                    RcFloatExpression(
                      72,
                      listOf(reference(RcSystemVariables.CONTINUOUS_SEC)),
                      null,
                    ),
                    END,
                    RcFloatExpression(73, listOf(reference(72), word(2f)), null),
                  ),
              ),
            "drawing operations defined outside it" to
              nested(
                layer(tilt),
                content = listOf(RcIncludeReferencedOperations(70)),
                before = listOf(RcReferencedOperations(70), square(word(10f)), END),
              ),
            "clearing what is behind it" to
              nested(layer(tilt), content = listOf(RcPaintData(clear))),
            "clearing after a gradient" to
              nested(layer(tilt), content = listOf(RcPaintData(gradient + clear))),
            "a bitmap it draws into, drawn outside it" to
              nested(layer(tilt), before = listOf(bitmap), content = drawnTo).let {
                it.copy(operations = it.operations + shown)
              },
            "a bitmap drawn into outside it" to
              nested(layer(tilt), before = listOf(bitmap) + drawnTo, content = listOf(shown)),
            "a component inside it drawn into a bitmap outside it" to
              nested(
                layer(tilt),
                before = listOf(bitmap, RcDrawToBitmap(90, RcDrawToBitmap.MODE_COMPONENT_ID, 3)),
                content = listOf(RcBoxLayout(3, -1, 0, 0), RcLayoutContent(-30), END, END),
              ),
            "taps inside it" to
              nested(
                layer(tilt),
                content =
                  listOf(
                    RcBoxLayout(3, -1, 0, 0),
                    RcClickModifier,
                    END,
                    RcLayoutContent(-30),
                    END,
                    END,
                  ),
              ),
          )
        // Drawn as a group, it clears only itself; a gradient's own words are no blend mode.
        val offscreen =
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.IntValue(
                RcGraphicsLayerModifier.COMPOSITING_STRATEGY,
                RcGraphicsLayerModifier.COMPOSITING_STRATEGY_OFFSCREEN,
              ),
            ),
          )
        val faded = layer(tilt, RcGraphicsLayerModifier.ALPHA to word(0.5f))
        for (grouped in listOf(offscreen, faded)) {
          val source = nested(grouped, content = listOf(RcPaintData(clear)))
          assertEquals(listOf(2), source.captured().images)
        }
        val shaded =
          nested(layer(tilt), content = listOf(RcPaintData(gradient + (18 or (3 shl 16)))))
        assertEquals(listOf(2), shaded.captured().images)
        // One it both draws into and shows goes into its image.
        val buffered = nested(layer(tilt), before = listOf(bitmap), content = drawnTo + shown)
        assertEquals(listOf(2), buffered.captured().images)
        for ((why, source) in left) {
          val result = source.captured()
          assertEquals(source, result.document, why)
          assertEquals(listOf(2), result.skipped, why)
        }
        val whole =
          nested(layer(tilt)).let { source ->
            source.copy(
              operations =
                source.operations.flatMap {
                  if (it is RcRootLayout) listOf(it, layer(tilt)) else listOf(it)
                },
            )
          }
        val root = whole.operations.filterIsInstance<RcRootLayout>().single()
        val rootLeft = whole.graphicsLayersAsImages(rasterizer) { RcComponentSize(200f, 100f) }
        assertEquals(listOf(root.componentId), rootLeft.skipped)
        assertTrue(root in rootLeft.document.operations)
        val source = nested(layer(tilt))
        assertEquals(listOf(2), source.graphicsLayersAsImages(rasterizer) { null }.skipped)
        assertEquals(listOf(2), source.graphicsLayersAsImages({ null }) { sizes[it] }.skipped)
      }

      test("a tap on the component is kept unless the layer moves it") {
        fun tapped(attribute: Pair<Int, RcFloatWord>) =
          nested(
            RcClickModifier,
            END,
            layer(attribute),
            background,
            content = listOf(RcBoxLayout(3, -1, 0, 0), background, RcLayoutContent(-30), END, END),
          )
        val faded = tapped(RcGraphicsLayerModifier.ALPHA to word(0.5f)).captured()
        assertEquals(listOf(2), faded.images)
        assertEquals(1, faded.document.operations.count { it === RcClickModifier })
        assertFalse(pictures.single().document.operations.any { it === RcClickModifier })

        // A clip ahead of the tap cuts where it lands; one after it only what is drawn.
        val clip = RcRoundedClipRectModifier(word(8f), word(8f), word(8f), word(8f))
        val fade = layer(RcGraphicsLayerModifier.ALPHA to word(0.5f))
        val content = listOf(RcBoxLayout(3, -1, 0, 0), background, RcLayoutContent(-30), END, END)
        val clipped =
          nested(clip, RcClickModifier, END, fade, background, content = content).captured()
        assertEquals(listOf(2), clipped.images)
        val kept = clipped.document.operations
        assertTrue(kept.indexOf(clip) in 0 until kept.indexOf(RcClickModifier))
        val after =
          nested(RcClickModifier, END, clip, fade, background, content = content).captured()
        assertEquals(listOf(2), after.images)
        assertFalse(clip in after.document.operations)

        val tilted = tapped(RcGraphicsLayerModifier.ROTATION_X to word(30f))
        assertEquals(listOf(2), tilted.captured().skipped)
        assertEquals(tilted, tilted.captured().document)
      }

      test("a font defined in the drawing stays for the rest") {
        val font = RcFontData(60, 0, byteArrayOf(1, 2, 3))
        val result =
          nested(layer(RcGraphicsLayerModifier.ROTATION_X to word(30f)), content = listOf(font))
            .captured()
        assertEquals(listOf(2), result.images)
        assertTrue(font in result.document.operations)

        // One beside the component's modifiers is drawn with, too.
        pictures.clear()
        val text =
          RcTextLayout(3, -1, 61, -1, word(20f), 0, word(400f), font.fontId, 1, 1, Int.MAX_VALUE)
        nested(
            font,
            layer(RcGraphicsLayerModifier.ROTATION_X to word(30f)),
            before = listOf(RcTextData(61, "Door")),
            content = listOf(text, RcLayoutContent(-30), END, END),
          )
          .captured()
        assertTrue(font in pictures.single().document.operations)
      }

      test("what a screen reader reads inside stays") {
        fun label(id: Int, mode: Int = RcAccessibilitySemantics.MODE_SET) =
          RcAccessibilitySemantics(id, RcAccessibilitySemantics.ROLE_IMAGE, 0, 0, mode, true, false)
        fun text(id: Int) =
          RcTextLayout(id, -1, 61, -1, word(20f), 0, word(400f), -1, 1, 1, Int.MAX_VALUE)
        val tilt = layer(RcGraphicsLayerModifier.ROTATION_X to word(30f))
        val texts = listOf(RcTextData(60, "Garage"), RcTextData(61, "Open"))
        fun RcDocument.labels() =
          captured().let { result ->
            assertEquals(listOf(2), result.images)
            result.document.operations.filterIsInstance<RcAccessibilitySemantics>()
          }
        fun labelled(
          vararg modifiers: RcOperation,
          container: RcOperation = RcBoxLayout(3, -1, 0, 0),
        ) =
          nested(
            tilt,
            before = texts,
            content =
              listOf(container, *modifiers, RcLayoutContent(-30)) +
                listOf(text(4), RcLayoutContent(-40), END, END, END, END),
          )

        val hidden = RcVisibilityModifier(50)
        val both = labelled(label(60), hidden)
        val (outer, inner) = both.labels()
        assertEquals(label(60), outer)
        assertEquals(61, inner.textId)
        // One that comes and goes still does, and the text inside it with it.
        val kept = both.captured().document.operations
        assertTrue(kept.indexOf(hidden) in 0 until kept.indexOf(outer))
        val tree = assertNotNull(operationTree(kept))
        fun RcOperationNode.holds(op: RcOperation): Boolean =
          operation == op || children.any { it.holds(op) }
        fun RcOperationNode.innermost(test: (RcOperationNode) -> Boolean): RcOperationNode? =
          children.firstNotNullOfOrNull { it.innermost(test) } ?: takeIf(test)
        val box = tree.firstNotNullOf { root ->
          root.innermost { it.holds(outer) && it.holds(inner) }
        }
        assertTrue(box.children.any { it.operation == hidden })

        // A label that replaces what is inside it still does.
        val clear = label(60, RcAccessibilitySemantics.MODE_CLEAR_AND_SET)
        assertEquals(listOf(clear), labelled(clear).labels())
        // Which of these shows is the player's to say.
        val fitted = labelled(container = RcFitBoxLayout(3, -1, 0, 0))
        assertEquals(listOf(2), fitted.captured().skipped)
      }

      test("a layer left inside a faint fade keeps its shadow") {
        val shadow = layer(RcGraphicsLayerModifier.SHADOW_ELEVATION to word(4f))
        val source =
          nested(
            layer(RcGraphicsLayerModifier.ALPHA to word(0.999f)),
            content =
              listOf(RcBoxLayout(3, -1, 0, 0), shadow, background, RcLayoutContent(-30), END, END),
          )
        assertTrue(shadow in source.captured().document.operations)
      }

      test("a size is written in the documents own unit") {
        fun widths(behavior: Int): List<Float> {
          pictures.clear()
          val source = nested(layer(RcGraphicsLayerModifier.ROTATION_X to word(30f)), background)
          val property =
            RcHeaderProperty(RcHeader.DOC_DENSITY_BEHAVIOR, RcHeaderValue.IntValue(behavior))
          val header = source.header.copy(modern = true, properties = listOf(property))
          val result =
            source.copy(header = header).graphicsLayersAsImages(
              rasterizer,
              RcDisplay(density = 2f),
            ) {
              sizes[it]
            }
          assertEquals(listOf(2), result.images)
          assertEquals(200, pictures.single().width)
          return listOf(result.document, pictures.single().document).map { document ->
            document.operations
              .filterIsInstance<RcWidthModifier>()
              .first { it.type == RcDimensionType.EXACT }
              .value
              .value
          }
        }
        assertEquals(listOf(100f, 100f), widths(RcHeader.DENSITY_BEHAVIOR_DP))
        assertEquals(listOf(200f, 200f), widths(RcHeader.DENSITY_BEHAVIOR_PIXELS))
        assertEquals(listOf(200f, 200f), widths(RcHeader.DENSITY_BEHAVIOR_LEGACY))
      }

      test("a document without layers is itself") {
        val source = nested(background)
        assertSame(source, source.captured().document)
      }
    }
}

private val sizes = mapOf(1 to RcComponentSize(400f, 300f), 2 to RcComponentSize(200f, 100f))

private fun word(value: Float) = RcFloatWord.literal(value)

private fun reference(id: Int) = RcFloatWord(0xff800000.toInt() or id)

private fun layer(vararg attributes: Pair<Int, RcFloatWord>): RcOperation =
  RcGraphicsLayerModifier(
    attributes.map { (index, value) -> RcGraphicsLayerAttribute.FloatValue(index, value) },
  )

private val SECONDS = RcSystemVariables.CONTINUOUS_SEC

private val background =
  RcBackgroundModifier(0, 0, 0, 0, word(0.2f), word(0.4f), word(0.6f), word(1f), 0)

/** Box 1 holding box 2, which has [modifiers] and [content]. */
private fun nested(
  vararg modifiers: RcOperation,
  before: List<RcOperation> = emptyList(),
  content: List<RcOperation> = emptyList(),
): RcDocument =
  document(
    *before.toTypedArray(),
    *rootLayout(
        *box(
            1,
            RcBoxLayout(2, -1, 0, 0),
            *modifiers,
            RcLayoutContent(-20),
            *content.toTypedArray(),
            END,
            END,
          )
          .toTypedArray(),
      )
      .toTypedArray(),
  )

private fun square(side: RcFloatWord) = RcDraw4(RcOpcodes.DRAW_RECT, word(0f), word(0f), side, side)

private fun RcLayerPicture.maps(x: Float, y: Float): Pair<Float, Float> {
  val w = matrix[6] * x + matrix[7] * y + matrix[8]
  return (matrix[0] * x + matrix[1] * y + matrix[2]) / w to
    (matrix[3] * x + matrix[4] * y + matrix[5]) / w
}

private fun assertAt(expected: Pair<Float, Float>, actual: Pair<Float, Float>) {
  assertTrue(
    abs(expected.first - actual.first) < 0.05f && abs(expected.second - actual.second) < 0.05f,
    "$actual, not $expected",
  )
}

private val middle =
  arrayOf(
    RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X to word(0.5f),
    RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y to word(0.5f),
  )
