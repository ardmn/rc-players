package ee.schimke.composeai.rcplayer.editstream.grpc

import android.app.Application
import android.app.Service
import android.content.ComponentName
import android.content.Intent
import android.os.IBinder
import android.os.Looper
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** The creator's side: a `Service` serving one document over the binder. */
class CreatorService : Service() {
  lateinit var binderServer: RcStreamBinderServer

  override fun onCreate() {
    super.onCreate()
    binderServer =
      RcStreamBinderServer(
        this,
        RcStreamGrpcService { document, upstream ->
          if (document == "settings") creator.connect(upstream) else null
        },
      )
  }

  override fun onBind(intent: Intent): IBinder? = binderServer.onBind()

  override fun onDestroy() {
    binderServer.shutdown()
    super.onDestroy()
  }

  companion object {
    val creator = TestCreator()
  }
}

/**
 * The stream session over Android's binder (`grpc-binder`): a player binds to a creator's
 * `Service`, follows its document by changesets, and is told when it ends, exactly as over HTTP/2.
 */
val RcStreamBinderTest by testSuite {
  robolectricTestSuite<RcStreamBinderTestContent>(
    "API 35",
    testConfig = TestConfig.robolectric { sdk = 35 },
  )
}

internal class RcStreamBinderTestContent :
  RobolectricTestSuiteContent({
    test("a player follows a creator service over the binder") {
      val app = RuntimeEnvironment.getApplication() as Application
      val service = Robolectric.buildService(CreatorService::class.java).create().get()
      val component = ComponentName(app, CreatorService::class.java)
      shadowOf(app).setComponentNameAndServiceForBindService(component, service.onBind(Intent()))
      val creator = CreatorService.creator
      val channel = app.rcStreamBinderChannel(component)
      val player = RcStreamReceiver()
      val shown = CopyOnWriteArrayList<RcStreamReceiver.Update>()

      // The binder delivers its connection on the main looper, which this test thread runs: the
      // player and creator work elsewhere while it turns.
      val work: Future<*> =
        Executors.newSingleThreadExecutor().submit {
          runBlocking {
            withTimeout(30_000) {
              creator.publish(screen(3))
              val playing = launch {
                channel.playRcStream("settings", player).collect { shown += it }
              }
              for (minute in 42..44) {
                while (shown.size < minute - 41) delay(5)
                creator.publish(screen(3, "10:$minute"))
              }
              while (player.current?.bytes?.contentEquals(screen(3, "10:44")) != true) delay(5)
              creator.awaitAcknowledged(screen(3, "10:44"))
              creator.close()
              playing.join()
            }
          }
        }
      while (!work.isDone) shadowOf(Looper.getMainLooper()).idleFor(10, TimeUnit.MILLISECONDS)
      work.get()
      channel.shutdownNow()
      service.onDestroy()

      assertEquals(RcStreamMessage.END_DONE, player.endReason)
      assertContentEquals(screen(3, "10:44"), player.current!!.bytes)
      assertEquals(1 to 3, creator.documents to creator.changesets)
    }
  })
