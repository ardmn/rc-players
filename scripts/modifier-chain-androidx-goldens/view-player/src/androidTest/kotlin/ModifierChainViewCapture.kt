// Paints every modifier-chain document with the AndroidX View player into a PNG; run by
// ../../../../generate_goldens.py, which pins the AndroidX revision and copies the PNGs.
package rcplayers.chaingoldens

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.DisplayMetrics
import android.view.ContextThemeWrapper
import android.view.ViewGroup.LayoutParams
import android.widget.FrameLayout
import androidx.compose.remote.player.view.RemoteComposePlayer
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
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
  /** Each `<name><rowsSuffix>` asset ("first count") names the rows its golden keeps. */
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
    val names =
      requireNotNull(assets.list("")).filter { it.endsWith(documentSuffix) }.map {
        it.removeSuffix(documentSuffix)
      }
    ActivityScenario.launch(Activity::class.java).use { scenario ->
      val outcomes =
        names.sorted().joinToString(separator = "") { name ->
          val outcome = runCatching { paint(scenario = scenario, name = name) }
          val text =
            outcome.exceptionOrNull()?.let {
              "error ${it.toString().replace(oldChar = '\n', newChar = ' ')}"
            }
          "$name ${text ?: playedOutcome}\n"
        }
      File(output, outcomesFile).writeText(outcomes)
    }
  }

  private fun paint(scenario: ActivityScenario<Activity>, name: String) {
    val bytes = assets.open(name + documentSuffix).use { it.readBytes() }
    val (firstRow, rowCount) = rows(name)
    lateinit var player: RemoteComposePlayer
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
      player = RemoteComposePlayer(context)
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
    scenario.onActivity {
      val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
      player.draw(Canvas(bitmap))
      val kept = Bitmap.createBitmap(bitmap, 0, firstRow, width, rowCount)
      File(output, name + pngSuffix).outputStream().use {
        kept.compress(Bitmap.CompressFormat.PNG, losslessQuality, it)
      }
    }
  }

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

  private fun chainName(key: String): String =
    requireNotNull(chainNames.getString(key)) { "the Gradle build passed no $key" }

  private fun rows(name: String): Pair<Int, Int> {
    val rowsRecord = assets.open(name + rowsSuffix).use { it.readBytes().decodeToString() }.trim()
    val (first, count) = rowsRecord.split(" ").map { it.toInt() }
    return first to count
  }
}
