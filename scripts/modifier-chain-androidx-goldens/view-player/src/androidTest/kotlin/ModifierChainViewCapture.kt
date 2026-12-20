// Paints every modifier-chain document with the AndroidX View player into a PNG; run by
// ../../../../generate_goldens.py, which pins the AndroidX revision and copies the PNGs.
package rcplayers.chaingoldens

import android.app.Activity
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.DisplayMetrics
import android.view.ContextThemeWrapper
import android.view.ViewGroup.LayoutParams
import android.widget.FrameLayout
import androidx.compose.remote.core.Limits
import androidx.compose.remote.player.view.RemoteComposePlayer
import androidx.compose.remote.player.view.platform.RemoteComposeView
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertThrows
import org.junit.Test
import org.junit.runner.RunWith

/** Writes a PNG for each document asset and one "name <playedOutcome>|error ..." line each. */
@RunWith(AndroidJUnit4::class)
class ModifierChainViewCapture {
  /** How long the player may take to lay out one document before it is reported as an error. */
  private val layoutTimeoutMillis = 10_000L
  /** PNG ignores the quality argument; 100 states that the capture is lossless. */
  private val losslessQuality = 100
  private val instrumentation = InstrumentationRegistry.getInstrumentation()
  private val assets = instrumentation.context.assets
  /** The names shared with generate_goldens.py and the Swift tests, passed by the Gradle build. */
  private val chainNames = InstrumentationRegistry.getArguments()
  private val documentSuffix = chainName(key = "documentSuffix")
  /** Each `<name><rowsSuffix>` asset ("first count width") names the rows its golden keeps; the
   * capture reads the first two, the generator checks the width. */
  private val rowsSuffix = chainName(key = "rowsSuffix")
  private val pngSuffix = chainName(key = "pngSuffix")
  private val outcomesFile = chainName(key = "outcomes")
  private val playedOutcome = chainName(key = "playedOutcome")
  private val output: File =
    File(
        InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
          ?: instrumentation.targetContext.filesDir.path
      )
      .apply { mkdirs() }

  @Test
  fun paintEveryDocument() {
    ActivityScenario.launch(Activity::class.java).use { scenario ->
      val outcomes =
        documentNames().joinToString(separator = "") { name ->
          val outcome = runCatching {
            val kept = paint(scenario = scenario, name = name)
            val written =
              File(output, name + pngSuffix).outputStream().use {
                kept.compress(Bitmap.CompressFormat.PNG, losslessQuality, it)
              }
            check(written) { "Bitmap.compress wrote no PNG" }
          }
          val text =
            outcome.exceptionOrNull()?.let {
              "error ${it.toString().replace(oldChar = '\n', newChar = ' ')}"
            }
          "$name ${text ?: playedOutcome}\n"
        }
      File(output, outcomesFile).writeText(outcomes)
    }
  }

  /**
   * A document the player cannot hold (here: any bitmap memory over a limit below every
   * document's) disables the player, which then paints its error frame; that frame is refused.
   */
  @Test
  fun aPlayerThatDisabledItselfIsRefused() {
    // A document with a bitmap would fail in BitmapData's own limit check first, not as refused.
    val name = documentNames().first()
    val documentLimit = Limits.MAX_BITMAP_MEMORY
    ActivityScenario.launch(Activity::class.java).use { scenario ->
      try {
        Limits.MAX_BITMAP_MEMORY = belowEveryDocumentsBitmapMemory
        assertThrows(PlayerDisabled::class.java) { paint(scenario = scenario, name = name) }
      } finally {
        Limits.MAX_BITMAP_MEMORY = documentLimit
      }
    }
  }

  /** The player disabled itself, so its frame is AndroidX's error frame, not the document. */
  private class PlayerDisabled(name: String, reason: String?) :
    IllegalStateException("$name disabled the View player: $reason")

  /** RemoteComposePlayer whose inner view's private failure flag and message can be read. */
  private class InspectablePlayer(context: Context) : RemoteComposePlayer(context) {
    val isDisabled: Boolean
      get() = disabledField.getBoolean(mInner)

    val errorMessage: String?
      get() = errorMessageField.get(mInner) as String?
  }

  /** The bitmap with the rows of `name`'s frame its golden keeps; throws if the player failed. */
  private fun paint(scenario: ActivityScenario<Activity>, name: String): Bitmap {
    val bytes = assets.open(name + documentSuffix).use { it.readBytes() }
    val (firstRow, rowCount) = rows(name)
    lateinit var player: InspectablePlayer
    var width = 0
    var height = 0
    scenario.onActivity { activity ->
      // The View player reads its density from its context's display metrics; 1 px per unit.
      val configuration =
        Configuration(activity.resources.configuration).apply {
          densityDpi = DisplayMetrics.DENSITY_DEFAULT
        }
      val context =
        ContextThemeWrapper(activity, activity.theme).apply {
          applyOverrideConfiguration(configuration)
        }
      val frame = FrameLayout(activity)
      player = InspectablePlayer(context)
      player.setDocument(bytes)
      // The header's size is known once the player has initialised the document.
      width = player.document.document.width
      height = player.document.document.height
      player.layoutParams = LayoutParams(width, height)
      frame.addView(player)
      activity.setContentView(frame)
    }
    awaitLayout(scenario = scenario, name = name) {
      player.width == width && player.height == height
    }
    lateinit var kept: Bitmap
    var disabledReason: String? = null
    var disabled = false
    scenario.onActivity {
      val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
      player.draw(Canvas(bitmap))
      // Read after the draw: a failure inside it leaves a partial frame and only sets the flag.
      disabled = player.isDisabled
      disabledReason = player.errorMessage
      kept = Bitmap.createBitmap(bitmap, 0, firstRow, width, rowCount)
    }
    if (disabled) throw PlayerDisabled(name = name, reason = disabledReason)
    return kept
  }

  /** The documents' names, sorted. */
  private fun documentNames(): List<String> =
    requireNotNull(assets.list("")).filter { it.endsWith(documentSuffix) }.map {
      it.removeSuffix(documentSuffix)
    }.sorted()

  private fun awaitLayout(
    scenario: ActivityScenario<Activity>,
    name: String,
    laidOut: () -> Boolean,
  ) {
    val deadline = System.currentTimeMillis() + layoutTimeoutMillis
    var done = false
    while (!done && System.currentTimeMillis() < deadline) {
      instrumentation.waitForIdleSync()
      scenario.onActivity { done = laidOut() }
    }
    check(done) { "$name was not laid out in $layoutTimeoutMillis ms" }
  }

  private companion object {
    /** setDocument disables the player when the document's bitmap memory exceeds the limit. */
    const val belowEveryDocumentsBitmapMemory = -1
    // RemoteComposeView sets these when setDocument, measure, draw, an update or a touch fails
    // (RemoteComposeView.java:308-334, 794, 1102-1165, 1281, 1444-1449 at the pinned revision)
    // and has no getter for them.
    val disabledField = privateField(name = "mDisable")
    val errorMessageField = privateField(name = "mErrorMessage")

    fun privateField(name: String) =
      RemoteComposeView::class.java.getDeclaredField(name).apply { isAccessible = true }
  }

  private fun chainName(key: String): String =
    requireNotNull(chainNames.getString(key)) { "the Gradle build passed no $key" }

  private fun rows(name: String): Pair<Int, Int> {
    val rowsRecord = assets.open(name + rowsSuffix).use { it.readBytes().decodeToString() }.trim()
    val (first, count) = rowsRecord.split(" ").map { it.toInt() }
    return first to count
  }
}
