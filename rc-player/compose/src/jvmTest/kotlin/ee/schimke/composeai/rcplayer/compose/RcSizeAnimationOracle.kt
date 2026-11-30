package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.abs
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers

/**
 * One AndroidX remote-core run of a size-animation document, read from `androidx-main-core-*.tsv`.
 */
internal class RcSizeAnimationOracle(
  /** The fixture document, `<documentName>.rc`. */
  val documentName: String,
  /** Whether AndroidX ran with animations on (the `-contextAnimOff` oracles run with them off). */
  val animationEnabled: Boolean,
  /** The host's write of the document's named float before each frame that has one, by frame. */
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
      val header = lines[HEADER_LINE]
      val componentIds =
        lines[COLUMN_NAMES_LINE].split(COLUMN_SEPARATOR).drop(FIRST_BOUNDS_COLUMN).map {
          it.substringBefore(HEADER_WORD_SEPARATOR).removePrefix(COMPONENT_COLUMN_PREFIX).toInt()
        }
      val rows = lines.drop(FIRST_FRAME_LINE).map { it.split(COLUMN_SEPARATOR) }
      return RcSizeAnimationOracle(
        documentName = header.split(HEADER_WORD_SEPARATOR)[HEADER_CASE_WORD],
        animationEnabled = header.headerField(ANIMATION_ENABLED_FIELD).toBooleanStrict(),
        hostValueWrites = header.frameMap(WRITES_FIELD),
        densityChanges = header.frameMap(DENSITY_FIELD),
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

    /** `name=value` in the header. */
    private fun String.headerField(name: String): String =
      split(HEADER_WORD_SEPARATOR)
        .single { it.startsWith("$name$FIELD_VALUE_SEPARATOR") }
        .substringAfter(FIELD_VALUE_SEPARATOR)

    /** `name={2=16.0, 8=100.0}` in the header as frame -> value; empty when absent. */
    private fun String.frameMap(name: String): Map<Int, Float> {
      val entries =
        substringAfter("$name$FIELD_VALUE_SEPARATOR$FRAME_MAP_START", missingDelimiterValue = "")
          .substringBefore(FRAME_MAP_END)
      return entries
        .split(FRAME_MAP_ENTRY_SEPARATOR)
        .filter { it.isNotEmpty() }
        .associate { entry ->
          entry.substringBefore(FIELD_VALUE_SEPARATOR).toInt() to
            entry.substringAfter(FIELD_VALUE_SEPARATOR).toFloat()
        }
    }

    private fun String.toRect(): Rect {
      val (x, y, width, height) = split(BOUNDS_SEPARATOR).map { it.toFloat() }
      return Rect(Offset(x, y), Size(width, height))
    }

    private const val FIXTURE_PROPERTY = "rc.sizeAnimation.fixtures"
    private const val ORACLE_PREFIX = "androidx-main-core-"
    private const val COLUMN_SEPARATOR = "\t"

    /**
     * `# androidx-main-core <case> step=… animationEnabled=… writes={…}`; the clock oracles have
     * `clockMs=[…]` for `step=` and a `density={…}`.
     */
    private const val HEADER_LINE = 0
    private const val HEADER_WORD_SEPARATOR = ' '
    private const val FIELD_VALUE_SEPARATOR = '='
    private const val FRAME_MAP_START = '{'
    private const val FRAME_MAP_END = '}'
    private const val FRAME_MAP_ENTRY_SEPARATOR = ", "
    private const val ANIMATION_ENABLED_FIELD = "animationEnabled"
    private const val WRITES_FIELD = "writes"
    private const val DENSITY_FIELD = "density"
    /** `#`, the oracle's source, then the case: the fixture document's name. */
    private const val HEADER_CASE_WORD = 2
    /** `frame`, `clockMs`, `paints`, then `c<component id> x,y,w,h` per component. */
    private const val COLUMN_NAMES_LINE = 1
    private const val FIRST_FRAME_LINE = 2
    private const val COMPONENT_COLUMN_PREFIX = "c"
    private const val CLOCK_COLUMN = 1
    private const val FIRST_BOUNDS_COLUMN = 3
    /** `x,y,w,h` in a component's column. */
    private const val BOUNDS_SEPARATOR = ','
  }

  /** The bounds AndroidX laid out on [frame], counted from 1 as the oracle counts. */
  fun boundsOnFrame(frame: Int): Map<Int, Rect> = expectedBounds[frame - 1]

  /** The fixture document's bytes. */
  val documentBytes: ByteArray
    get() = File(fixtureDirectory, "$documentName.rc").readBytes()

  private val document: RcDocument by lazy { RcDocumentCodec.decode(documentBytes) }

  /** The document's width and height, in px: the oracle documents are square. */
  val documentSizePx: Int
    get() = document.header.width

  /** The named float the host writes, which the document lays its box out from. */
  val hostValueName: String
    get() =
      document.operations
        .filterIsInstance<RcNamedVariable>()
        .single { it.type == RcNamedVariable.FLOAT_TYPE }
        .name

  /** The fixture document with every component's motion on AndroidX easing [easingType]. */
  fun documentBytesWithMotionEasing(easingType: Int): ByteArray {
    // A spec among a component's modifiers, before its content, is that component's.
    val spec = DefaultRcAnimationSpec.copy(motionEasingType = easingType)
    val operations =
      document.operations.flatMap {
        if (it is RcLayoutContent) listOf(spec, it) else listOf(it)
      }
    return RcDocumentCodec.encode(document.copy(operations = operations))
  }
}

/** What the host's [LocalRcAnimationClock] reads on a frame, in ms; null provides no clock. */
internal fun interface RcOracleHostClock {
  fun millisAt(frame: Int, oracleClockMillis: Long): Double?

  companion object {
    /** The oracle's document clock. */
    val Oracle = RcOracleHostClock { _, oracleClockMillis -> oracleClockMillis.toDouble() }

    /** No host clock: the player runs on its frame clock. */
    val None = RcOracleHostClock { _, _ -> null }
  }
}

/**
 * Plays [oracle] and returns each oracle component's bounds per frame, in px. The scene's frame
 * clock steps [frameIntervalMillis] a frame whatever [hostClock] reads, so following the wrong one
 * shows.
 *
 * @param hostValueWrites the host's writes of the document's named float, by frame.
 * @param hostRecompositionFrame the frame before which the host recomposes the player, unchanged.
 * @param coroutineContext added to the scene's, e.g. a [MotionDurationScale].
 */
internal fun playSizeAnimationOracle(
  oracle: RcSizeAnimationOracle,
  documentBytes: ByteArray = oracle.documentBytes,
  hostValueWrites: Map<Int, Float> = oracle.hostValueWrites,
  hostClock: RcOracleHostClock = RcOracleHostClock.Oracle,
  frameIntervalMillis: Long = RC_ORACLE_FRAME_INTERVAL_MILLIS,
  coroutineContext: CoroutineContext = EmptyCoroutineContext,
  hostRecompositionFrame: Int? = null,
): List<Map<Int, Rect>> {
  check(oracle.animationEnabled) { "the player plays with animations on" }

  val documentSizePx = oracle.documentSizePx
  val hostValueName = oracle.hostValueName
  val namedValues = mutableStateMapOf<String, RcNamedValue>()
  var hostDensity by mutableFloatStateOf(DEFAULT_DENSITY)
  // Snapshot state, as a host's clock usually is: a move held on a stopped clock resumes when it
  // moves.
  var hostClockMillis by mutableDoubleStateOf(0.0)
  var hostProvidesClock by mutableStateOf(false)
  var hostTag by mutableStateOf(INITIAL_HOST_TAG)
  val boundsByComponent = HashMap<Int, Rect>()
  val listener = RcComponentCoordinatesListener { componentId, coordinates ->
    val size = coordinates.size
    boundsByComponent[componentId] =
      Rect(coordinates.positionInRoot(), Size(size.width.toFloat(), size.height.toFloat()))
  }
  // Plain division: a Duration can't hold NaN or a huge time, which a test hands the player as is.
  val documentClock = RcAnimationClock { (hostClockMillis / MILLIS_PER_SECOND).toFloat() }
  val scene =
    ImageComposeScene(
      width = documentSizePx,
      height = documentSizePx,
      density = Density(DEFAULT_DENSITY),
      // ImageComposeScene's own default dispatcher, plus what the test adds.
      coroutineContext = Dispatchers.Unconfined + coroutineContext,
    ) {
      val density = hostDensity
      CompositionLocalProvider(
        LocalRcComponentCoordinates provides listener,
        LocalDensity provides Density(density),
        LocalRcAnimationClock provides documentClock.takeIf { hostProvidesClock },
      ) {
        // The player stays the document's size in px whatever the density.
        val sizeDp = (documentSizePx / density).dp
        RcComposePlayer(
          documentBytes,
          Modifier.size(sizeDp).testTag(hostTag),
          namedValues = namedValues,
        )
      }
    }
  try {
    return oracle.documentClockMillis.mapIndexed { index, clockMillis ->
      val frame = index + 1
      oracle.densityChanges[frame]?.let { hostDensity = it }
      hostValueWrites[frame]?.let { namedValues[hostValueName] = RcNamedValue.FloatValue(it) }
      if (frame == hostRecompositionFrame) hostTag = RECOMPOSED_HOST_TAG
      val hostClockMillisNow = hostClock.millisAt(frame, clockMillis)
      // A frame's callbacks run before it composes: a clock removed now is still read once.
      hostClockMillisNow?.let { hostClockMillis = it }
      hostProvidesClock = hostClockMillisNow != null
      // Written outside composition: deliver it now, or the next frame may not see it.
      Snapshot.sendApplyNotifications()
      scene.render((index * frameIntervalMillis).milliseconds.inWholeNanoseconds)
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

/** A [MotionDurationScale] of [scaleFactor], as Android's animator duration setting sets one. */
internal fun motionDurationScale(scaleFactor: Float): MotionDurationScale =
  object : MotionDurationScale {
    override val scaleFactor: Float = scaleFactor
  }

/**
 * Compose places layouts on whole pixels (`Placeable.place` takes `Int`), while AndroidX keeps
 * float bounds: a correct frame can differ from the oracle by up to half a pixel.
 */
internal const val RC_ORACLE_PLACEMENT_TOLERANCE_PX = 0.5f

/** The oracles' 100 ms frame step, which the scene's frame clock takes by default. */
internal const val RC_ORACLE_FRAME_INTERVAL_MILLIS = 100L

private const val DEFAULT_DENSITY = 1f
private const val INITIAL_HOST_TAG = "player"
private const val RECOMPOSED_HOST_TAG = "player-recomposed"

/** Runs [block] in a Compose UI test whose window is [oracle]'s document, at 1 px per dp. */
@OptIn(ExperimentalTestApi::class)
internal fun runOracleComposeUiTest(
  oracle: RcSizeAnimationOracle,
  testTimeout: Duration,
  block: ComposeUiTest.() -> Unit,
) =
  runSkikoComposeUiTest(
    size = Size(oracle.documentSizePx.toFloat(), oracle.documentSizePx.toFloat()),
    density = Density(DEFAULT_DENSITY),
    testTimeout = testTimeout,
  ) {
    block()
  }

/**
 * Shows [oracle]'s document in a player on the host's [clock], and records each component's
 * laid-out width in [widths].
 */
@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.setOracleContent(
  oracle: RcSizeAnimationOracle,
  namedValues: SnapshotStateMap<String, RcNamedValue>,
  clock: RcAnimationClock,
  deferLayoutAnimations: Boolean,
  widths: MutableMap<Int, Int>,
) = setContent {
  CompositionLocalProvider(
    LocalRcAnimationClock provides clock,
    LocalRcDeferLayoutAnimations provides deferLayoutAnimations,
    LocalRcComponentCoordinates provides
      RcComponentCoordinatesListener { componentId, coordinates ->
        widths[componentId] = coordinates.size.width
      },
  ) {
    RcComposePlayer(
      oracle.documentBytes,
      Modifier.size(oracle.documentSizePx.dp),
      namedValues = namedValues,
    )
  }
}

/** The ids AndroidX remote-core `Easing` gives the curves these tests use. */
internal object RcAndroidxEasing {
  const val CUBIC_LINEAR = 4
  /** Dips below its start first. */
  const val CUBIC_ANTICIPATE = 5
  /** Passes its end, then comes back. */
  const val CUBIC_OVERSHOOT = 6
}

/** A host policy that refuses every infinite animation's frame, as a paused preview does. */
internal val RefusedInfiniteAnimations =
  object : InfiniteAnimationPolicy {
    override suspend fun <R> onInfiniteOperation(block: suspend () -> R): R =
      throw CancellationException("infinite animations are paused")
  }
