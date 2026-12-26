package ee.schimke.composeai.rcplayer.streamsample

import android.app.Application
import android.content.ComponentName
import android.content.Intent
import android.os.Looper
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.editstream.grpc.followRcStream
import ee.schimke.composeai.rcplayer.editstream.grpc.rcStreamBinderChannel
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import io.grpc.ManagedChannel
import io.grpc.Status
import io.grpc.StatusException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/**
 * The sample's [CreatorService], its `rcDocumentHost` served over the binder: a player subscribes,
 * taps (each tap an action the service's content handles), unsubscribes and subscribes again, and
 * is told the service went away when it is destroyed.
 */
val CreatorServiceTest by testSuite {
  robolectricTestSuite<CreatorServiceTestContent>(
    "API 35",
    testConfig = TestConfig.robolectric { sdk = 35 },
  )
}

internal class CreatorServiceTestContent :
  RobolectricTestSuiteContent({
    test("a player subscribes taps resubscribes and is dropped when the service is destroyed") {
      val app = RuntimeEnvironment.getApplication() as Application
      val controller = Robolectric.buildService(CreatorService::class.java).create()
      val service = controller.get()
      val component = ComponentName(app, CreatorService::class.java)
      shadowOf(app).setComponentNameAndServiceForBindService(component, service.onBind(Intent()))
      val channel = app.rcStreamBinderChannel(component)
      // Service lifecycle calls belong on the main thread: the player's thread asks for them here.
      val destroy = CompletableDeferred<Unit>()

      // The binder delivers its connection on the main looper, which this test thread turns; the
      // player works on another.
      val work =
        Executors.newSingleThreadExecutor().submit {
          runBlocking {
            withTimeout(60_000) {
              val receiver = RcStreamReceiver()

              // Subscribe: the whole document, then a changeset for each tap.
              val first = Subscription(channel, receiver, this)
              first.awaitText("[ ] Write the stream")
              first.tap("add")
              first.awaitText("[ ] Task 2")
              first.awaitText("Taps handled: 1")
              assertEquals("Document", first.kinds[1])
              assertTrue(first.kinds.drop(2).all { it == "Changeset" }, "${first.kinds}")

              // Unsubscribe, then subscribe again holding the newest version: nothing is resent.
              first.cancel()
              val second = Subscription(channel, receiver, this)
              while (second.kinds.isEmpty()) delay(5)
              second.tap("toggle-0")
              second.awaitText("[x] Write the stream")
              assertEquals(listOf("Start", "Changeset"), second.kinds.distinct())

              // The service is destroyed: the call fails UNAVAILABLE, a drop a player reconnects
              // after (`playRcStream` does), not `End`.
              destroy.complete(Unit)
              second.job.join()
              val failure = assertIs<StatusException>(second.failure)
              assertEquals(Status.Code.UNAVAILABLE, failure.status.code)
              assertEquals(null, receiver.endReason)
            }
          }
        }
      var destroyed = false
      while (!work.isDone) {
        if (destroy.isCompleted && !destroyed) {
          controller.destroy()
          destroyed = true
        }
        shadowOf(Looper.getMainLooper()).idleFor(10, TimeUnit.MILLISECONDS)
      }
      work.get()
      channel.shutdownNow()
    }
  })

/** One `Follow` call, said back to as `RcStreamPlayer` does. */
private class Subscription(
  channel: ManagedChannel,
  val receiver: RcStreamReceiver,
  scope: CoroutineScope,
) {
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val kinds = CopyOnWriteArrayList<String>()
  @Volatile var failure: Throwable? = null
  val job: Job = scope.launch {
    try {
      channel.followRcStream("tasks", upstream.receiveAsFlow()).collect { message ->
        kinds += message::class.simpleName!!
        val update = receiver.receive(message)
        update.upstream.forEach { upstream.send(it) }
        receiver.ack(update)?.let { upstream.send(it) }
      }
    } catch (e: StatusException) {
      failure = e
    }
  }

  fun tap(action: String) {
    upstream.trySend(
      RcStreamMessage.Event(RcStreamEvent.HostNamedAction(action, RcStreamValue.None)),
    )
  }

  suspend fun awaitText(text: String) {
    while (
      receiver.current?.document()?.operations?.filterIsInstance<RcTextData>()?.any {
        it.text == text
      } != true
    ) {
      check(job.isActive) { "the call ended ($failure) after $kinds" }
      delay(5)
    }
  }

  suspend fun cancel() {
    job.cancel()
    job.join()
  }
}
