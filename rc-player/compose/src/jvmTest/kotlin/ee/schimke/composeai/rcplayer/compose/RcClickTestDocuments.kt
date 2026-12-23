package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier

/** Documents and the ids they use for the click re-entrancy tests. */
internal object RcClickTestDocuments {
  val END = RcNoArg(RcOpcodes.CONTAINER_END)
  const val WIDTH = 200
  const val HEIGHT = 120
  const val BOX_SIDE = 50f
  const val TEXT_SIZE = 14f
  const val BLACK = 0xff000000.toInt()
  const val ROOT = 1
  const val ROOT_CONTENT = 2
  const val COLUMN = 3
  const val BOX = 40
  const val BOX_ID_STEP = 10
  const val LABEL = 100
  const val NO_ANIMATION = -1
  const val FIRST_ACTION = 77
  const val SECOND_ACTION = 78
  const val AREA = 55
  const val AREA_DESCRIPTION = "Area"
  const val AREA_DESCRIPTION_ID = 10
  const val AREA_METADATA_ID = 11
  const val EMBEDDED_DATA = 50
  const val EMBEDDED_BOX = 10

  /** AndroidX `ColumnLayout.START` and `ColumnLayout.TOP` (ColumnLayout.java:53-60). */
  const val COLUMN_START = 1
  const val COLUMN_TOP = 4

  /** AndroidX `TextStyle` `P_ID`, `P_ANIMATION_ID`, `P_COLOR` and `P_FONT_SIZE`. */
  const val TEXT_STYLE_ID = 1
  const val TEXT_STYLE_ANIMATION_ID = 2
  const val TEXT_STYLE_COLOR = 3
  const val TEXT_STYLE_FONT_SIZE = 5

  /** AndroidX `BoxLayout.START` and `BoxLayout.TOP` (BoxLayout.java:43-47). */
  const val BOX_START = 1
  const val BOX_TOP = 4

  const val NATIVE_COMPONENT = 7

  /** A document with one click modifier on the root and its host action, for a native session. */
  fun nativeClickDocument(): RcDocument =
    RcDocument(
      RcHeader(RcVersion(0, 1, 0)),
      listOf(
        RcRootLayout(NATIVE_COMPONENT),
        RcClickModifier,
        RcHostAction(FIRST_ACTION),
        END,
        END,
      ),
    )

  /** One 50-pixel clickable box with a text, for each of [actions], in a column. */
  fun clickableColumn(clickModifier: RcOperation, vararg actions: Int): RcDocument =
    clickableColumnOf(*actions.map { clickBlock(clickModifier, it) }.toTypedArray())

  /** A click modifier with its host action, closed. */
  fun clickBlock(clickModifier: RcOperation, action: Int): List<RcOperation> =
    listOf(clickModifier, RcHostAction(action), END)

  /** One 50-pixel box with a text, for each of [boxClicks] (its click modifiers), in a column. */
  fun clickableColumnOf(
    vararg boxClicks: List<RcOperation>,
    leading: List<RcOperation> = emptyList(),
    trailing: List<RcOperation> = emptyList(),
  ): RcDocument {
    val boxes = boxClicks.flatMapIndexed { index, clicks ->
      val boxId = BOX + index * BOX_ID_STEP
      listOf(
        RcBoxLayout(
          boxId,
          animationId = NO_ANIMATION,
          horizontalPositioning = BOX_START,
          verticalPositioning = BOX_TOP,
        ),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)),
      ) +
        clicks +
        listOf(
          RcLayoutContent(boxId + 1),
          RcCoreText(
            textId = LABEL,
            properties =
              listOf(
                RcTextStyleProperty.IntValue(TEXT_STYLE_ID, boxId + 2),
                RcTextStyleProperty.IntValue(TEXT_STYLE_ANIMATION_ID, boxId + 3),
                RcTextStyleProperty.IntValue(TEXT_STYLE_COLOR, BLACK),
                RcTextStyleProperty.FloatValue(
                  TEXT_STYLE_FONT_SIZE,
                  RcFloatWord.literal(TEXT_SIZE),
                ),
              ),
          ),
          END,
          END,
          END,
        )
    }
    return RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      leading +
        listOf<RcOperation>(
          RcTextData(LABEL, "Live"),
          RcRootLayout(ROOT),
          RcLayoutContent(ROOT_CONTENT),
          RcColumnLayout(
            COLUMN,
            NO_ANIMATION,
            horizontalPositioning = COLUMN_START,
            verticalPositioning = COLUMN_TOP,
            spacedBy = RcFloatWord.literal(0f),
          ),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcLayoutContent(COLUMN + 1),
        ) +
        boxes +
        trailing +
        listOf(END, END, END, END),
    )
  }

  fun clickAreaDocument(): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      listOf(
        RcTextData(AREA_DESCRIPTION_ID, AREA_DESCRIPTION),
        RcTextData(AREA_METADATA_ID, "area-metadata"),
        RcRootContentBehavior(
          scroll = 0,
          alignment = RcRootContentBehavior.ALIGNMENT_TOP or RcRootContentBehavior.ALIGNMENT_START,
          sizing = RcRootContentBehavior.SIZING_SCALE,
          mode = RcRootContentBehavior.SCALE_FIT,
        ),
        RcClickArea(
          id = AREA,
          contentDescriptionId = AREA_DESCRIPTION_ID,
          left = RcFloatWord.literal(0f),
          top = RcFloatWord.literal(0f),
          right = RcFloatWord.literal(BOX_SIDE),
          bottom = RcFloatWord.literal(BOX_SIDE),
          metadataId = AREA_METADATA_ID,
        ),
      ),
    )

  fun hostOfEmbedded(child: RcDocument): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      listOf(embeddedData(child), RcRootLayout(ROOT), RcLayoutContent(ROOT_CONTENT)) +
        embeddedLayout() +
        listOf(END, END),
    )

  /** A column of a clickable box with a host action, then the embedded [child]. */
  fun hostWithEmbedded(child: RcDocument): RcDocument =
    clickableColumnOf(
      clickBlock(RcClickModifier, SECOND_ACTION),
      leading = listOf(embeddedData(child)),
      trailing = embeddedLayout(),
    )

  fun embeddedData(child: RcDocument) =
    RcBinaryData(
      EMBEDDED_DATA,
      RcBinaryData.TYPE_RC_DOC,
      flags = 0,
      data = RcDocumentCodec.encode(child),
    )

  fun embeddedLayout(): List<RcOperation> =
    listOf(
      RcDocLayout(EMBEDDED_BOX, NO_ANIMATION, urlId = EMBEDDED_DATA),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(WIDTH.toFloat())),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(HEIGHT.toFloat())),
      END,
    )
}
