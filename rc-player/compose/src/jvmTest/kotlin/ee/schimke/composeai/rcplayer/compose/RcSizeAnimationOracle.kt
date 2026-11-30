package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import kotlin.math.abs

/**
 * One AndroidX remote-core run of a size-animation document: the host's inputs before each frame
 * and the component bounds AndroidX laid out on it, read from `androidx-main-core-*.tsv` in the
 * fixture directory shared with the Swift tests.
 */
internal class RcSizeAnimationOracle(
  /** The fixture document, `<documentName>.rc`. */
  val documentName: String,
  /** The host's `USER:v` write before each frame that has one, by 1-based frame number. */
  val hostValueWrites: Map<Int, Float>,
  /** The host density set before each frame that changes it; 1 until the first. */
  val densityChanges: Map<Int, Float>,
  /** The document clock on each frame, in ms. */
  val documentClockMillis: List<Long>,
  /** The bounds AndroidX laid out on each frame, by component id. */
  val expectedBounds: List<Map<Int, Rect>>,
) {
  companion object {
    /** Reads `androidx-main-core-[oracleName].tsv`, e.g. `width-step100`. */
    fun load(oracleName: String): RcSizeAnimationOracle {
      val lines = File(fixtureDirectory, "$ORACLE_PREFIX$oracleName.tsv").readLines()
      val header = lines[0]
      val columns = lines[1].split(COLUMN_SEPARATOR)
      val componentIds =
        columns.drop(FIRST_BOUNDS_COLUMN).map { it.substringBefore(' ').removePrefix("c").toInt() }
      val rows = lines.drop(2).map { it.split(COLUMN_SEPARATOR) }
      return RcSizeAnimationOracle(
        documentName = header.split(' ')[2],
        hostValueWrites = header.frameMap("writes"),
        densityChanges = header.frameMap("density"),
        documentClockMillis = rows.map { it[CLOCK_COLUMN].toLong() },
        expectedBounds =
          rows.map { row ->
            componentIds
              .zip(row.drop(FIRST_BOUNDS_COLUMN)) { id, bounds -> id to bounds.toRect() }
              .toMap()
          },
      )
    }

    private val fixtureDirectory: File
      get() =
        File(
          requireNotNull(System.getProperty(FIXTURE_PROPERTY)) {
            "$FIXTURE_PROPERTY is set by the jvmTest task"
          },
        )

    /** `name={2=16.0, 8=100.0}` in the header as frame -> value; empty when absent. */
    private fun String.frameMap(name: String): Map<Int, Float> {
      val entries = substringAfter("$name={", missingDelimiterValue = "").substringBefore('}')
      return entries
        .split(", ")
        .filter { it.isNotEmpty() }
        .associate { entry ->
          entry.substringBefore('=').toInt() to entry.substringAfter('=').toFloat()
        }
    }

    private fun String.toRect(): Rect {
      val (x, y, width, height) = split(',').map { it.toFloat() }
      return Rect(Offset(x, y), Size(width, height))
    }

    private const val FIXTURE_PROPERTY = "rc.sizeAnimation.fixtures"
    private const val ORACLE_PREFIX = "androidx-main-core-"
    private const val COLUMN_SEPARATOR = "\t"
    private const val CLOCK_COLUMN = 1
    /** `frame`, `clockMs`, `paints`, then one `x,y,w,h` column per component. */
    private const val FIRST_BOUNDS_COLUMN = 3
  }

  /** The fixture document's bytes. */
  val documentBytes: ByteArray
    get() = File(fixtureDirectory, "$documentName.rc").readBytes()
}

/**
 * Plays [oracle] on [RcComposePlayer] and returns the bounds of each oracle component on each
 * frame, in px from the player's origin.
 *
 * The document clock ([LocalRcAnimationClock]) follows the oracle; the scene's frame clock always
 * steps [RC_ORACLE_FRAME_INTERVAL_MILLIS], so a bounds animation that follows the frame clock
 * instead of the document clock shows wherever the two differ. Before [hostRecompositionFrame], if
 * set, the host recomposes the player with a modifier that changes nothing it lays out.
 */
internal fun playSizeAnimationOracle(
  oracle: RcSizeAnimationOracle,
  hostRecompositionFrame: Int? = null,
): List<Map<Int, Rect>> {
  val namedValues = mutableStateMapOf<String, RcNamedValue>()
  var hostDensity by mutableFloatStateOf(DEFAULT_DENSITY)
  var documentClockMillis = oracle.documentClockMillis.first()
  var hostTag by mutableStateOf(INITIAL_HOST_TAG)
  val boundsByComponent = HashMap<Int, Rect>()
  val listener = RcComponentCoordinatesListener { componentId, coordinates ->
    val size = coordinates.size
    boundsByComponent[componentId] =
      Rect(coordinates.positionInRoot(), Size(size.width.toFloat(), size.height.toFloat()))
  }
  val documentClock = RcAnimationClock { documentClockMillis / MILLIS_PER_SECOND }
  val bytes = oracle.documentBytes
  val scene =
    ImageComposeScene(
      width = ORACLE_DOCUMENT_SIZE_PX,
      height = ORACLE_DOCUMENT_SIZE_PX,
      density = Density(DEFAULT_DENSITY),
    ) {
      val density = hostDensity
      CompositionLocalProvider(
        LocalRcComponentCoordinates provides listener,
        LocalDensity provides Density(density),
        LocalRcAnimationClock provides documentClock,
      ) {
        // The player stays the document's size in px whatever the density.
        val sizeDp = (ORACLE_DOCUMENT_SIZE_PX / density).dp
        RcComposePlayer(bytes, Modifier.size(sizeDp).testTag(hostTag), namedValues = namedValues)
      }
    }
  try {
    return oracle.documentClockMillis.mapIndexed { index, clockMillis ->
      val frame = index + 1
      oracle.densityChanges[frame]?.let { hostDensity = it }
      oracle.hostValueWrites[frame]?.let {
        namedValues[HOST_VALUE_NAME] = RcNamedValue.FloatValue(it)
      }
      if (frame == hostRecompositionFrame) hostTag = RECOMPOSED_HOST_TAG
      // Written outside composition: deliver it now, or the next frame may not see it.
      Snapshot.sendApplyNotifications()
      documentClockMillis = clockMillis
      scene.render(index * RC_ORACLE_FRAME_INTERVAL_MILLIS * NANOS_PER_MILLI)
      oracle.expectedBounds[index].keys.associateWith { requireNotNull(boundsByComponent[it]) }
    }
  } finally {
    scene.close()
  }
}

/**
 * The frames on which [actual] differs from [expected] by more than [tolerancePx] on any edge, one
 * line each with both tables' values; empty when they match.
 */
internal fun sizeAnimationMismatches(
  expected: List<Map<Int, Rect>>,
  actual: List<Map<Int, Rect>>,
  tolerancePx: Float = RC_ORACLE_PLACEMENT_TOLERANCE_PX,
): List<String> =
  expected.zip(actual).mapIndexedNotNull { index, (expectedFrame, actualFrame) ->
    val differs = expectedFrame.any { (componentId, bounds) ->
      val laidOut = actualFrame.getValue(componentId)
      listOf(
          bounds.left - laidOut.left,
          bounds.top - laidOut.top,
          bounds.width - laidOut.width,
          bounds.height - laidOut.height,
        )
        .any { abs(it) > tolerancePx }
    }
    if (differs) "frame ${index + 1}: expected $expectedFrame, laid out $actualFrame" else null
  }

/**
 * Compose places layouts on whole pixels (`Placeable.place` takes `Int`), while AndroidX keeps
 * float bounds: a correct frame can differ from the oracle by up to half a pixel.
 */
internal const val RC_ORACLE_PLACEMENT_TOLERANCE_PX = 0.5f

/** The oracles' 100 ms frame step, which the scene's frame clock always takes. */
internal const val RC_ORACLE_FRAME_INTERVAL_MILLIS = 100L

/** The oracle documents are 100 x 100. */
private const val ORACLE_DOCUMENT_SIZE_PX = 100

/** The named float every oracle document lays its box out from. */
private const val HOST_VALUE_NAME = "USER:v"

private const val DEFAULT_DENSITY = 1f
private const val MILLIS_PER_SECOND = 1_000f
private const val NANOS_PER_MILLI = 1_000_000L
private const val INITIAL_HOST_TAG = "player"
private const val RECOMPOSED_HOST_TAG = "player-recomposed"
