package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.disable
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import java.io.ByteArrayOutputStream
import java.io.File
import java.lang.management.ManagementFactory
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.zip.Deflater
import kotlin.random.Random
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

private fun say(text: String) =
  File(System.getProperty("java.io.tmpdir"), "measure.txt").appendText(text.trim() + "\n")

/** Prints what the reactive data design note quotes, with `-Prc.reactive.measure=1`. */
private val MEASURE by lazy { System.getProperty("rc.reactive.measure") != null }

/** One connection's compression, whose window is kept from message to message. */
private class Wire {
  private val deflater = Deflater(6, true)

  fun size(bytes: ByteArray): Int {
    deflater.setInput(bytes)
    val buffer = ByteArray(bytes.size * 2 + 100)
    return deflater.deflate(buffer, 0, buffer.size, Deflater.SYNC_FLUSH) - 4
  }
}

private val WORDS =
  "building shipping testing widgets remote documents reactive data native tiles layouts state streams"
    .split(" ")

private fun rows(count: Int): List<Session> {
  val random = Random(7)
  return List(count) { at ->
    Session(1000 + at, List(4) { WORDS.random(random) }.joinToString(" "), 10 * (count - at))
  }
}

/** The least that says it: which row, as its place, and its new number, in as few bytes as fit. */
private fun least(place: Int, votes: Int): ByteArray {
  val out = ByteArrayOutputStream()
  for (number in listOf(place, votes)) {
    var left = number
    while (left >= 128) {
      out.write(left and 127 or 128)
      left = left shr 7
    }
    out.write(left)
  }
  return out.toByteArray()
}

private class Raw(scope: CoroutineScope, server: Server, reads: Boolean) {
  val down = Channel<RcStreamMessage.Downstream>(Channel.UNLIMITED)
  val up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  var got: (RcStreamMessage.Downstream) -> Unit = { down.trySend(it) }
  private val receiver =
    RcStreamReceiver(if (reads) RcWireExtensions(RcStructuredData) else RcWireExtensions.None)

  init {
    if (reads) {
      up.trySend(
        RcStreamMessage.Extensions(mapOf(RcStructuredData.id to 1, RcReactiveData.id to 1)),
      )
    }
    up.trySend(RcStreamMessage.Hello(0, 0, RcStreamMessage.FEATURE_REMAP))
    if (reads) {
      up.trySend(
        RcStreamMessage.FromExtension(
          RcStructuredData.id,
          RcDataMessage.Held(emptyMap()).encode(),
        ),
      )
      up.trySend(
        RcStreamMessage.FromExtension(RcReactiveData.id, RcReactiveRequest.Hello(1).encode()),
      )
    }
    scope.launch {
      server.host.connect(up.receiveAsFlow()).collect { message ->
        val update = receiver.receive(message)
        if (message !is RcStreamMessage.Start) update.upstream.forEach { up.trySend(it) }
        receiver.ack(update)?.let { up.trySend(it) }
        got(message)
      }
    }
  }
}

private class Server(val scope: CoroutineScope, var rows: List<Session>) {
  val feeds = RcReactiveFeeds(listOf(sessionFeed()), scope) {}
  private val list = feeds.list(SESSIONS, ROWS, ID)
  private var shown = rows.map { it.row() }
  val host by lazy { scope.sessionHost(feeds) }

  init {
    list.show(shown)
  }

  fun show(next: List<Session>) {
    val known = rows.zip(shown).associate { (session, row) -> session to row }
    rows = next
    shown = next.map { known[it] ?: it.row() }
    list.show(shown)
  }

  fun vote(at: Int) =
    show(rows.mapIndexed { i, s -> if (i == at) s.copy(votes = s.votes + 1) else s })
}

private fun median(times: Int = 30, warm: Int = 40, block: () -> Unit): Double {
  repeat(warm) { block() }
  return List(times) {
      val start = System.nanoTime()
      block()
      (System.nanoTime() - start) / 1e6
    }
    .sorted()[times / 2]
}

/** What a player is sent, by whether it reads the extensions. */
private val FORMS = listOf("extension" to true, "flattened" to false)

/** Says how many bytes come until rows have changed, plain and compressed. */
private fun Raw.next(wire: Wire, what: String, reads: Boolean) = runBlocking {
  withTimeout(20_000) {
    var plain = 0
    var packed = 0
    while (true) {
      val message = down.receive()
      val bytes = message.encode()
      plain += bytes.size
      packed += wire.size(bytes)
      if (message.changesRows(reads)) break
    }
    say(" bytes $what: $plain / $packed")
  }
}

private fun RcStreamMessage.changesRows(reads: Boolean): Boolean =
  if (reads) this is RcStreamMessage.ToExtension && id == RcStructuredData.id
  else this is RcStreamMessage.Changeset || this is RcStreamMessage.Document

/** Makes a vote, and returns once each of [everybody] has it. */
private fun Server.voteSeenBy(everybody: List<Raw>) {
  val latch = CountDownLatch(everybody.size)
  everybody.forEach { raw ->
    raw.got = { if (it.changesRows(reads = true)) latch.countDown() }
  }
  vote(50)
  check(latch.await(20, TimeUnit.SECONDS))
}

/** The time until a vote's news is here and nothing is left to compose, lay out or draw. */
@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.frame(server: Server, player: Player): Double {
  val before = player.down.size
  val start = System.nanoTime()
  server.vote(0)
  while (player.down.size == before) {
    Snapshot.sendApplyNotifications()
    waitForIdle()
    check(System.nanoTime() - start < 5_000_000_000) { "Nothing came" }
  }
  waitForIdle()
  return (System.nanoTime() - start) / 1e6
}

/** When the data and the answer came, by extension: either may be here first. */
private fun Channel<Pair<String, Long>>.both(): Map<String, Long> = runBlocking {
  withTimeout(5_000) {
    val got = HashMap<String, Long>()
    while (got.size < 2) receive().let { got[it.first] = it.second }
    got
  }
}

@OptIn(ExperimentalTestApi::class)
val MeasureTest by
  testSuite(
    testConfig = if (MEASURE) TestConfig.testScope(isEnabled = false) else TestConfig.disable(),
  ) {
    for (count in listOf(20, 100, 1000)) {
      for ((form, reads) in FORMS) {
        test("bytes $count $form") {
          val scope = CoroutineScope(Dispatchers.Default)
          val server = Server(scope, rows(count))
          val raw = Raw(scope, server, reads)
          val wire = Wire()
          val name = "$count $form"
          raw.next(wire, "$name first", reads)
          Thread.sleep(300)
          while (raw.down.tryReceive().isSuccess) Unit
          repeat(3) {
            server.vote(count / 2)
            raw.next(wire, "$name vote $it", reads)
          }
          repeat(3) {
            server.vote(it + 2)
            raw.next(wire, "$name vote another $it", reads)
          }
          server.show(server.rows.toMutableList().also { it.add(0, it.removeAt(count / 2)) })
          raw.next(wire, "$name move", reads)
          server.show(
            listOf(Session(5001, "a brand new talk", 0)) + server.rows,
          )
          raw.next(wire, "$name insert", reads)
          server.show(server.rows.drop(1))
          raw.next(wire, "$name remove", reads)
          scope.cancel()
        }
      }

      test("bytes $count at least") {
        val wire = Wire()
        say(" bytes $count least vote: " + List(4) { wire.size(least(count / 2 + it, 500 + it)) })
      }
    }

    test("bytes of a tap and its answer") {
      val path = ROWS + RcDataStep.Key(ID, "1050")
      val up = Wire()
      val down = Wire()
      val revision = sessionFeed().revision
      val sizes =
        List(4) {
          val action = RcDataMessage.Action(VOTE, SESSIONS, path)
          val mutate = RcReactiveRequest.Mutate(it + 1L, it + 1L, action).encode()
          val answer =
            RcReactiveReply.Answer(it + 1L, null, revision.copy(revision = 7L + it)).encode()
          val asked = RcStreamMessage.FromExtension(RcReactiveData.id, mutate).encode()
          val answered = RcStreamMessage.ToExtension(RcReactiveData.id, answer).encode()
          "${asked.size} / ${up.size(asked)} and ${answered.size} / ${down.size(answered)}"
        }
      say("bytes tap and answer: $sizes")
    }

    for (players in listOf(1, 200, 1000)) {
      test("fan-out $players") {
        val scope = CoroutineScope(Dispatchers.Default)
        val server = Server(scope, rows(100))
        val everybody = List(players) { Raw(scope, server, reads = true) }
        Thread.sleep(1500)
        val threads =
          ManagementFactory.getOperatingSystemMXBean() as com.sun.management.OperatingSystemMXBean
        repeat(60) { server.voteSeenBy(everybody) }
        val cpu = threads.processCpuTime
        val times =
          List(40) {
            val t = System.nanoTime()
            server.voteSeenBy(everybody)
            (System.nanoTime() - t) / 1e6
          }
        say(
          "fanout $players: reached all %.2f ms, cpu %.2f ms"
            .format(times.sorted()[20], (threads.processCpuTime - cpu) / 1e6 / 40),
        )
        scope.cancel()
      }
    }

    for (count in listOf(20, 100, 1000)) {
      test("player $count") {
        val scope = CoroutineScope(Dispatchers.Default)
        val server = Server(scope, rows(count))
        val show = median { server.vote(count / 2) }
        val feed = checkNotNull(server.feeds.data[SESSIONS])
        val update =
          checkNotNull(feed.since(feed.revision.copy(revision = feed.revision.revision - 1)))
        val encode = median { update.encode() }
        say(" server $count: change %.3f ms, encode %.4f ms".format(show, encode))
        val bytes = update.encode()
        val decode = median { RcDataUpdate.decode(bytes) }
        val apply = median {
          val sources = RcDataSources()
          sources.apply(feed.snapshot())
        }
        val apart = RcDataSources().also { it.apply(server.feeds.data[SESSIONS]!!.snapshot()) }
        val step = median {
          server.vote(count / 2)
          val held = apart.revisions.getValue(SESSIONS)
          apart.apply(checkNotNull(server.feeds.data[SESSIONS]!!.since(held)))
        }
        say(
          " player $count: decode %.4f, first apply %.3f, server change and one apply %.3f"
            .format(decode, apply, step),
        )
        scope.cancel()
      }

      for ((form, reads) in FORMS) {
        test("player $count frames $form") {
          val scope = CoroutineScope(Dispatchers.Default)
          val server = Server(scope, rows(count))
          val player = Player(server.host, reads)
          play(player, height = 520f) {
            waitUntil(timeoutMillis = 20_000) { texts().isNotEmpty() }
            Thread.sleep(500)
            waitForIdle()
            val times = List(60) { frame(server, player) }
            // The last news may be here and not yet applied.
            Thread.sleep(300)
            Snapshot.sendApplyNotifications()
            waitForIdle()
            val idle = median { waitForIdle() }
            val found = texts()[1].replace(",", "")
            say(
              "frame $count $form: %.2f ms; idle %.2f; shows $found of ${server.rows[0].votes}"
                .format(times.drop(30).sorted()[15], idle),
            )
          }
          scope.cancel()
        }
      }
    }

    test("real database") {
      room(rows = 100) { db ->
        val scope = CoroutineScope(Dispatchers.Default)
        waitFor { db.shown > 0 }
        val up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        up.trySend(
          RcStreamMessage.Extensions(mapOf(RcStructuredData.id to 1, RcReactiveData.id to 1)),
        )
        up.trySend(RcStreamMessage.Hello(0, 0))
        up.trySend(
          RcStreamMessage.FromExtension(
            RcStructuredData.id,
            RcDataMessage.Held(emptyMap()).encode(),
          ),
        )
        up.trySend(
          RcStreamMessage.FromExtension(RcReactiveData.id, RcReactiveRequest.Hello(1).encode()),
        )
        val here = Channel<Pair<String, Long>>(Channel.UNLIMITED)
        scope.launch {
          db.host.connect(up.receiveAsFlow()).collect {
            if (it is RcStreamMessage.ToExtension) here.trySend(it.id to System.nanoTime())
          }
        }
        Thread.sleep(500)
        while (here.tryReceive().isSuccess) Unit
        val path = ROWS + RcDataStep.Key(ID, "5")
        val asked =
          List(140) {
              val start = System.nanoTime()
              val vote =
                RcReactiveRequest.Mutate(
                  it + 1L,
                  it + 1L,
                  RcDataMessage.Action(VOTE, SESSIONS, path),
                )
              up.trySend(RcStreamMessage.FromExtension(RcReactiveData.id, vote.encode()))
              val got = here.both()
              val data = got.getValue(RcStructuredData.id)
              val answer = got.getValue(RcReactiveData.id)
              Triple((db.showing - start) / 1e6, (data - start) / 1e6, (answer - start) / 1e6)
            }
            .drop(40)
        say(
          "real: ms from asking to the server reading the database %.2f, to the player's data %.2f, answer %.2f"
            .format(
              asked.map { it.first }.sorted()[50],
              asked.map { it.second }.sorted()[50],
              asked.map { it.third }.sorted()[50],
            ),
        )
        scope.cancel()
      }
    }
  }

private fun waitFor(done: () -> Boolean) {
  val until = System.nanoTime() + 10_000_000_000
  while (!done() && System.nanoTime() < until) Thread.sleep(5)
}
