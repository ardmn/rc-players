package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Ack
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Companion.FEATURE_REMAP
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Display
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Downstream
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.End
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Event
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Hello
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Resync
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Start
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Upstream
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The session protocol (docs/design/RC_STREAM.md): a player follows a creator by changesets, and
 * every way of falling out of step (lost state, a reconnect, a restarted creator, a lost message, a
 * bad replay, a slow player, a one-way channel) ends with the player holding the newest version.
 */
val RcStreamSessionTest by testSuite {
  test("a player follows every version by changesets") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.assertHolds(screen(3))
    val versions = listOf(screen(3, "10:42"), screen(4, "10:42"), screen(4, "10:43"))
    for (version in versions) {
      s.publish(version)
      s.assertHolds(version)
    }
    assertIs<Start>(s.received[0])
    assertIs<Document>(s.received[1])
    assertTrue(s.received.drop(2).all { it is Changeset }, "${s.received}")
    assertTrue(
      s.received.drop(2).all { (it as Changeset).changeset.size < 64 },
      "${s.received}",
    )
    val hello = s.upstream.first()
    assertEquals(
      Hello(s.source.stream, held = 0L, features = FEATURE_REMAP),
      hello,
    )
  }

  /** Every version after the first is a changeset, and says which groups it changed. */
  test("each changeset says what it changed") {
    val versions = listOf(screen(3, "10:42"), screen(4, "10:42"), screen(4, "10:43"), screen(2))
    val s = Session(RcStreamSource(RcStreamOptions(maxInFlight = 100)))
    s.publish(screen(3))
    s.start()
    for (version in versions) {
      s.publish(version)
      s.assertHolds(version)
    }
    val sent = s.received.filterIsInstance<Changeset>()
    assertEquals(versions.size, sent.size)
    assertTrue(s.updates.drop(1).all { it.changes != null })
    // The document has no groups: every change is at the top level.
    assertTrue(s.updates.drop(1).all { it.changes!!.topLevelChanged })
    assertTrue(s.upstream.none { it is Resync }, "${s.upstream}")
  }

  test("each version says how it continues the one before") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    // An inserted row moves the clock's id up by one.
    s.publish(screen(4))
    s.player.forget().let(s::toCreator)
    val (first, inserted, resent) = s.updates
    assertEquals(null, first.remap, "the stream's first version continues nothing")
    assertEquals(42 + 4, inserted.remap!!.map(42 + 3), "the clock's label moved")
    assertEquals(42, inserted.remap!!.map(42))
    assertEquals(null, resent.remap, "a player that lost its version starts afresh")
  }

  test("a player that cannot remap gets changesets that move no ids") {
    val s = Session(player = RcStreamReceiver(features = 0))
    s.publish(screen(3))
    s.start()
    s.publish(screen(4))
    s.assertHolds(screen(4))
    val changeset = s.received.last() as Changeset
    assertTrue(RcChangeset.remapOf(changeset.changeset).isIdentity)
    // The same change for a player that can remap moves the ids instead.
    val remapping = Session()
    remapping.publish(screen(3))
    remapping.start()
    remapping.publish(screen(4))
    assertTrue(
      !RcChangeset.remapOf((remapping.received.last() as Changeset).changeset).isIdentity,
    )
  }

  test("a reconnect continues from the version the player holds") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.publish(screen(3, "10:42"))
    s.reconnect()
    s.publish(screen(3, "10:43"))
    s.assertHolds(screen(3, "10:43"))
    // The reconnect's Hello named what the player had; nothing whole was sent again.
    assertEquals(1, s.received.count { it is Document })
    assertEquals(
      screen(3, "10:42").let { RcWireIndex.of(it).contentHash64 },
      (s.upstream.last { it is Hello } as Hello).held,
    )
  }

  test("a reconnect after the version left the ring gets a whole document") {
    val s = Session(source = RcStreamSource(RcStreamOptions(ringSize = 2, maxInFlight = 100)))
    s.publish(screen(3))
    s.start()
    s.deliver = { false } // The player is gone while the creator moves on.
    for (minute in 42..45) s.publish(screen(3, "10:$minute"))
    s.deliver = { true }
    s.reconnect()
    s.assertHolds(screen(3, "10:45"))
    assertIs<Document>(s.received.last())
  }

  test("a player away while many versions were made gets one changeset to the newest") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.sender.close() // The player leaves; the creator keeps going with nobody connected.
    for (minute in 42..99) s.source.publish(screen(3, "10:$minute"))
    assertEquals(59, s.source.keptVersions)
    // Kept as the changesets between them: far less than 58 whole documents.
    val whole = 58L * screen(3).size
    assertTrue(s.source.keptBytes * 3 < whole, "kept ${s.source.keptBytes} of $whole bytes")
    val before = s.received.size
    s.sender = s.source.connect()
    s.start()
    s.assertHolds(screen(3, "10:99"))
    val sent = s.received.drop(before).filter { it is Document || it is Changeset }
    assertEquals(1, sent.size, "one message covers every version missed: $sent")
    val changeset = assertIs<Changeset>(sent.single())
    assertEquals(RcWireIndex.of(screen(3)).contentHash64, changeset.from)
    assertTrue(changeset.changeset.size < screen(3).size)
  }

  test("a player whose version no longer fits the history gets a whole document") {
    val budget = screen(3).size + 40 // The oldest version whole, and about one changeset.
    val s = Session(source = RcStreamSource(RcStreamOptions(historyBytes = budget)))
    s.publish(screen(3))
    s.start()
    s.sender.close()
    for (minute in 42..60) s.source.publish(screen(3, "10:$minute"))
    assertTrue(s.source.keptBytes <= budget)
    assertTrue(s.source.keptVersions < 19)
    s.reconnect()
    s.assertHolds(screen(3, "10:60"))
    assertIs<Document>(s.received.last())
  }

  test("forgetting the history sends a player that comes back a whole document") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.sender.close()
    s.source.publish(screen(3, "10:42"))
    s.source.forgetHistory()
    assertEquals(1, s.source.keptVersions)
    s.reconnect()
    s.assertHolds(screen(3, "10:42"))
    assertIs<Document>(s.received.last())
  }

  test("an older version still kept is made whole again to start from") {
    val source = RcStreamSource()
    val versions = (40..50).map { screen(3, "10:$it") }
    versions.forEach { source.publish(it) }
    for (version in versions) {
      val hash = RcWireIndex.of(version).contentHash64
      assertContentEquals(version, source.version(hash)?.bytes)
    }
    assertNull(source.version(RcWireIndex.of(screen(4)).contentHash64))
  }

  test("what changed over several versions is what changed in any") {
    val first = RcCapturedChanges(setOf(1, 2, 3), setOf(1))
    val second = RcCapturedChanges(setOf(1, 2), setOf(2), stableIds = false)
    val both = first.then(second)
    assertEquals(setOf(1, 2), both.keyedComponents)
    assertEquals(setOf(1, 2), both.changedComponents)
    assertEquals(false, both.stableIds)
    assertTrue(!both.unchanged(1) && !both.unchanged(2) && !both.unchanged(3))
  }

  test("a player moved to another document of the stream continues with a changeset") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    // The same stream rendered for another display: another source, sharing the stream's id.
    val other = RcStreamSource(RcStreamOptions(maxInFlight = 100), stream = s.source.stream)
    other.publish(screen(4, "10:42"))
    s.sender = other.adopt(s.sender)
    s.toPlayer(s.sender.pending())
    s.assertHolds(screen(4, "10:42"))
    val moved = assertIs<Changeset>(s.received.last())
    assertEquals(RcWireIndex.of(screen(3)).contentHash64, moved.from)
    assertEquals(2L, moved.seq, "the numbering goes on, so the player takes it")
    s.toPlayer(other.publish(screen(4, "10:43"))[s.sender].orEmpty())
    s.assertHolds(screen(4, "10:43"))
    assertFailsWith<IllegalArgumentException> { RcStreamSource().adopt(s.sender) }
  }

  test("a restored creator is the same stream and sends only what changed") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.publish(screen(3, "10:42"))
    for (minute in 43..45) s.source.publish(
      screen(3, "10:$minute"),
    ) // Made while the player is away.
    val saved = s.source.save()

    // The creator restarts from what it saved, and renders on.
    val restored = RcStreamSource.restore(saved, RcStreamOptions(maxInFlight = 100))
    assertEquals(s.source.stream, restored.stream)
    assertEquals(s.source.keptVersions, restored.keptVersions)
    assertContentEquals(screen(3, "10:45"), restored.latest?.bytes)
    restored.publish(screen(3, "10:46"))
    val resumed = Session(source = restored, player = s.player)
    resumed.start()
    resumed.assertHolds(screen(3, "10:46"))
    assertEquals(
      Hello(restored.stream, held = RcWireIndex.of(screen(3, "10:42")).contentHash64),
      resumed.upstream.first(),
    )
    assertEquals(0, resumed.received.count { it is Document }, "${resumed.received}")
  }

  test("a saved stream that is not whole is refused") {
    val source = RcStreamSource()
    source.publish(screen(3))
    source.publish(screen(3, "10:42"))
    val saved = source.save()
    assertFailsWith<IllegalArgumentException> {
      RcStreamSource.restore(saved.copyOf(saved.size - 3))
    }
    assertFailsWith<IllegalArgumentException> { RcStreamSource.restore(byteArrayOf(1, 2, 3)) }
    // A changed byte in a kept changeset no longer makes the version it names.
    val tampered = saved.copyOf().also { it[it.size - 2] = (it[it.size - 2] + 1).toByte() }
    assertFailsWith<IllegalArgumentException> { RcStreamSource.restore(tampered) }
    assertEquals(0, RcStreamSource.restore(RcStreamSource().save()).keptVersions)
  }

  test("closing ends the stream for good for every player") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.toPlayer(s.source.close(RcStreamMessage.END_GONE)[s.sender].orEmpty())
    assertEquals(End(RcStreamMessage.END_GONE), s.received.last())
    assertEquals(RcStreamMessage.END_GONE, s.player.endReason)
    // The version stays to show, but it is no longer one of a live stream: nothing resumes it.
    s.assertHolds(screen(3))
    assertEquals(emptyList(), s.sender.pending())
    assertFailsWith<IllegalStateException> { s.source.publish(screen(3, "10:42")) }
    // A player connecting after the close starts and ends at once.
    val late = s.source.connect()
    assertEquals(
      listOf(Start(s.source.stream), End(RcStreamMessage.END_GONE)),
      late.start(),
    )
    // A Start of the same stream after its end is a new one: the player names nothing it holds.
    val update = s.player.receive(Start(s.source.stream))
    assertEquals(listOf<Upstream>(Hello(s.source.stream, held = 0L)), update.upstream)
  }

  test("a lost last update is recovered before end") {
    for (oneWay in listOf(false, true)) {
      val s = Session(oneWay = oneWay)
      s.publish(screen(3))
      s.start()
      s.deliver = { false }
      val final = screen(3, "10:42")
      s.publish(final)
      s.assertHolds(screen(3))
      s.deliver = { true }
      val close = s.source.close().getValue(s.sender)
      assertIs<Document>(close.first())
      s.toPlayer(close)
      s.assertHolds(final)
      assertEquals(RcStreamMessage.END_DONE, s.player.endReason)
    }
  }

  test("an acknowledged final version needs only end") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    assertEquals(
      listOf<Downstream>(End(RcStreamMessage.END_DONE)),
      s.source.close().getValue(s.sender),
    )
  }

  test("a failed recovery delta escalates to a whole document") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.deliver = { message ->
      when {
        message is Changeset && message.seq == 2L -> false
        message is Changeset && message.seq == 4L -> {
          val broken = Changeset(message.seq, message.from, message.to, byteArrayOf())
          val ask = s.player.receive(broken).upstream
          s.toCreator(ask)
          false
        }
        else -> true
      }
    }
    s.publish(screen(3, "10:42"))
    s.publish(screen(3, "10:43"))
    assertEquals(
      listOf(RcStreamMessage.RESYNC_UNKNOWN_FROM, RcStreamMessage.RESYNC_REPLAY_FAILED),
      s.upstream.filterIsInstance<Resync>().map { it.reason },
    )
    s.assertHolds(screen(3, "10:43"))
  }

  test("finishing delivers the final version before end") {
    // A player that does not ack: two versions in flight, so the third waits.
    val s = Session(RcStreamSource(RcStreamOptions(maxInFlight = 2)), autoAck = false)
    s.publish(screen(3))
    s.start()
    s.publish(screen(3, "10:42"))
    s.publish(screen(3, "10:43"))
    s.publish(screen(3, "10:44"))
    assertContentEquals(screen(3, "10:42"), s.player.current!!.bytes)
    // Done: the final version reaches it whatever is in flight, then End.
    s.toPlayer(s.source.close()[s.sender].orEmpty())
    assertIs<Document>(s.received[s.received.size - 2])
    assertEquals(End(RcStreamMessage.END_DONE), s.received.last())
    s.assertHolds(screen(3, "10:44"))

    // A player connecting afterwards gets the final version and End at once.
    val late = s.source.connect().start()
    assertEquals(Start(s.source.stream), late[0])
    assertContentEquals(screen(3, "10:44"), assertIs<Document>(late[1]).bytes)
    assertEquals(End(RcStreamMessage.END_DONE), late[2])

    // One that says what it holds first (a long-poll) gets a changeset from it, or nothing.
    val held = RcWireIndex.of(screen(3)).contentHash64
    val polled = s.source.connect().start(Hello(s.source.stream, held))
    assertEquals(held, assertIs<Changeset>(polled[1]).from)
    assertEquals(End(RcStreamMessage.END_DONE), polled[2])
    val holdsFinal = RcWireIndex.of(screen(3, "10:44")).contentHash64
    assertEquals(
      listOf(Start(s.source.stream), End(RcStreamMessage.END_DONE)),
      s.source.connect().start(Hello(s.source.stream, holdsFinal)),
    )
  }

  test("a player holding a snapshot from elsewhere continues from it") {
    val source = RcStreamSource()
    source.publish(screen(3))
    source.publish(screen(3, "10:42"))
    // A page of the chat gave the player the version before the newest.
    val player = RcStreamReceiver()
    player.hold(source.stream, screen(3))
    val sender = source.connect()
    val start = sender.start()
    val hello = player.receive(start.single()).upstream.single()
    assertEquals(Hello(source.stream, RcWireIndex.of(screen(3)).contentHash64), hello)
    val sent = sender.onUpstream(hello)
    assertIs<Changeset>(sent.single())
    player.receive(sent.single())
    assertContentEquals(screen(3, "10:42"), player.current!!.bytes)
    assertFailsWith<IllegalArgumentException> { player.hold(source.stream, byteArrayOf(1, 2)) }
  }

  test("frames carry several messages in one body") {
    val messages =
      listOf(Start(7L), Changeset(1, 2, 3, byteArrayOf(4, 5)), End(RcStreamMessage.END_DONE))
    assertEquals(messages, RcStreamMessage.decodeFrames(RcStreamMessage.encodeFrames(messages)))
    assertEquals(emptyList(), RcStreamMessage.decodeFrames(ByteArray(0)))
    val body = RcStreamMessage.encodeFrames(messages)
    assertFailsWith<IllegalArgumentException> {
      RcStreamMessage.decodeFrames(body.copyOf(body.size - 1))
    }
  }

  test("a restarted creator is a new stream and sends a whole document") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    // The same player, now fed by a new creator with the same screen.
    val restarted = Session(player = s.player)
    restarted.publish(screen(3, "10:42"))
    restarted.start()
    restarted.assertHolds(screen(3, "10:42"))
    assertEquals(
      Hello(restarted.source.stream, held = 0L, features = FEATURE_REMAP),
      restarted.upstream.first(),
    )
    assertIs<Document>(restarted.received.last())
  }

  test(
    "a lost message is asked for once and the next changeset comes from what the player holds",
  ) {
    val s = Session()
    s.publish(screen(3))
    s.start()
    var drop = true
    s.deliver = { !(drop && it is Changeset).also { if (it) drop = false } }
    s.publish(screen(3, "10:42")) // lost
    s.publish(screen(3, "10:43")) // from 10:42, which the player does not have
    s.assertHolds(screen(3, "10:43"))
    val resyncs = s.upstream.filterIsInstance<Resync>()
    assertEquals(1, resyncs.size)
    assertEquals(RcStreamMessage.RESYNC_UNKNOWN_FROM, resyncs.single().reason)
    assertEquals(RcWireIndex.of(screen(3)).contentHash64, resyncs.single().held)
    assertIs<Changeset>(
      s.received.last(),
      "the answer is a changeset from what the player holds",
    )
  }

  test("a changeset that fails to apply is answered with a whole document") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.deliver = { message ->
      if (message is Changeset && message.seq == 2L) {
        // Cut short in transit: the right header, half the instructions.
        val bad =
          Changeset(
            message.seq,
            message.from,
            message.to,
            message.changeset.copyOf(message.changeset.size / 2),
          )
        s.toCreator(s.player.receive(bad).upstream)
        false
      } else true
    }
    s.publish(screen(3, "10:42"))
    s.assertHolds(screen(3, "10:42"))
    assertEquals(
      RcStreamMessage.RESYNC_REPLAY_FAILED,
      s.upstream.filterIsInstance<Resync>().single().reason,
    )
    assertIs<Document>(s.received.last())
  }

  for (maxInFlight in listOf(1, 2, 100)) {
    test("a player that cannot read one version takes the next, with $maxInFlight in flight") {
      val unreadable = screen(3, "x".repeat(2_000))
      val s =
        Session(
          RcStreamSource(RcStreamOptions(maxInFlight = maxInFlight)),
          RcStreamReceiver(limits = RcWireLimits(maxDocumentBytes = unreadable.size - 1)),
        )
      s.publish(screen(3))
      s.start()
      s.publish(unreadable)
      s.assertHolds(screen(3))
      val asked = s.upstream.count { it is Resync }
      assertTrue(asked <= 2, "it does not keep asking for what it cannot read: ${s.upstream}")
      s.publish(screen(3, "10:42"))
      s.assertHolds(screen(3, "10:42"))
      s.publish(screen(3, "10:43"))
      s.assertHolds(screen(3, "10:43"))
    }
  }

  test("an ack says what the player holds after a resync that crossed the message") {
    val s = Session(RcStreamSource(RcStreamOptions(maxInFlight = 1)), autoAck = false)
    s.publish(screen(3))
    s.start()
    val first = RcWireIndex.of(screen(3)).contentHash64
    s.toCreator(listOf(Ack(1, first)))
    s.publish(screen(3, "10:42"))
    s.publish(screen(3)) // As it was, and waiting for the player.
    // Sent before the player took the message that is in flight.
    s.toCreator(listOf(Resync(first, RcStreamMessage.RESYNC_UNKNOWN_FROM)))
    s.assertHolds(screen(3, "10:42"))
    s.toCreator(listOf(Ack(2, RcWireIndex.of(screen(3, "10:42")).contentHash64)))
    s.assertHolds(screen(3))
  }

  test("a player that lost its version gets a whole one") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    s.publish(screen(3, "10:42"))
    s.toCreator(s.player.forget())
    s.assertHolds(screen(3, "10:42"))
    assertEquals(
      Resync(0L, RcStreamMessage.RESYNC_LOST_STATE),
      s.upstream.filterIsInstance<Resync>().single(),
    )
    assertIs<Document>(s.received.last())
  }

  test("a slow player gets one edit list from what it acknowledged to the newest") {
    val s = Session(source = RcStreamSource(RcStreamOptions(maxInFlight = 2)), autoAck = false)
    s.publish(screen(3))
    s.start()
    val pending = ArrayList<RcStreamReceiver.Update>()
    s.deliver = { message ->
      pending += s.player.receive(message)
      false
    }
    for (minute in 42..50) s.publish(screen(3, "10:$minute"))
    // The Document (unacknowledged) and one changeset, then nothing until an ack.
    assertEquals(2, s.received.count { it is Document || it is Changeset })
    s.deliver = { true }
    s.toCreator(pending.mapNotNull { s.player.ack(it) })
    s.assertHolds(screen(3, "10:50"))
    val last = s.received.last() as Changeset
    assertEquals(RcWireIndex.of(screen(3, "10:42")).contentHash64, last.from)
  }

  test("a one way stream sends keyframes and needs nothing back") {
    val s =
      Session(
        source = RcStreamSource(RcStreamOptions(keyframeEvery = 3)),
        oneWay = true,
      )
    s.publish(screen(3))
    s.start()
    for (minute in 42..48) s.publish(screen(3, "10:$minute"))
    s.assertHolds(screen(3, "10:48"))
    assertTrue(s.upstream.isEmpty(), "${s.upstream}")
    val kinds = s.received.drop(1).map { if (it is Document) 'D' else 'E' }.joinToString("")
    assertEquals("DEEDEEDE", kinds)
  }

  test("players on the same version share one derivation") {
    val source = RcStreamSource(RcStreamOptions(maxInFlight = 100))
    val a = Session(source = source)
    val b = Session(source = source)
    source.publish(screen(3))
    a.start()
    b.start()
    val sent = source.publish(screen(4))
    val changesets = sent.values.map { (it.single() as Changeset).changeset }
    assertSame(changesets[0], changesets[1])
  }

  test("every message survives its encoding and unknown ones are skipped") {
    val messages =
      listOf(
        RcStreamMessage.Start(-5L, oneWay = true),
        Document(1, 7, byteArrayOf(1, 2, 3)),
        Changeset(300, Long.MIN_VALUE, -1L, byteArrayOf(1)),
        End(RcStreamMessage.END_REPLACED),
        Hello(9, 0, features = 0),
        Display(1080, 2400, 2.625f, 1.3f, dark = true, locale = "en-GB"),
        Ack(1L shl 40, 123),
        Resync(5, RcStreamMessage.RESYNC_GAP),
        Event(RcStreamEvent.HostAction(-1)),
        Event(RcStreamEvent.HostActionMetadata(7, "ok")),
        Event(RcStreamEvent.HostNamedAction("volume", RcStreamValue.FloatValue(0.5f))),
        Event(RcStreamEvent.HostNamedAction("n", RcStreamValue.IntegerValue(-3))),
        Event(RcStreamEvent.HostNamedAction("t", RcStreamValue.TextValue("héllo"))),
        Event(
          RcStreamEvent.HostNamedAction(
            "l",
            RcStreamValue.FloatListValue(floatArrayOf(1f, 2f)),
          ),
        ),
        Event(RcStreamEvent.HostNamedAction("x", RcStreamValue.None)),
        RcStreamMessage.ToExtension("com.example.a", byteArrayOf(1, 2)),
        RcStreamMessage.Extensions(mapOf("com.example.a" to 1, "com.example.b" to 300)),
        RcStreamMessage.Extensions(emptyMap()),
        RcStreamMessage.FromExtension("com.example.a", byteArrayOf()),
      )
    for (message in messages) assertEquals(message, RcStreamMessage.decode(message.encode()))
    assertNull(RcStreamMessage.decode(byteArrayOf(0x7f, 1, 2)))
    assertFailsWith<IllegalArgumentException> { RcStreamMessage.decode(byteArrayOf(0x02, 1)) }
    // A length past the frame fails before allocating it.
    assertFailsWith<IllegalArgumentException> {
      RcStreamMessage.decode(byteArrayOf(0x02, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0xff.toByte(), 0x7f))
    }
  }

  test("a count past the frame is refused before it sizes an allocation") {
    // A named action whose float list claims 2^61 + 2^30 items: times four, the size
    // overflowed.
    val frame = "45030004808080808480808020".chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    assertFailsWith<IllegalArgumentException> { RcStreamMessage.decode(frame) }
  }

  test("a document without a header is refused and the version held kept") {
    val s = Session()
    s.publish(screen(3))
    s.start()
    // Its hash matches, but it is operations without the header a document starts with.
    val whole = screen(4)
    val index = RcWireIndex.of(whole)
    val headless = whole.copyOfRange(index.end(0), whole.size)
    val update =
      s.player.receive(
        Document(seq = 99, to = RcWireIndex.of(headless).contentHash64, bytes = headless),
      )
    assertEquals(null, update.version)
    assertEquals(
      listOf<Upstream>(
        Resync(
          screen(3).let(RcWireIndex::of).contentHash64,
          RcStreamMessage.RESYNC_DOCUMENT_REJECTED,
        ),
      ),
      update.upstream,
    )
    s.assertHolds(screen(3))
  }
}

/** A settings screen: [rows] labelled rows, then a clock. Each row renumbers the ids after it. */
private fun screen(rows: Int, clock: String = "10:41"): ByteArray {
  val operations = ArrayList<RcOperation>()
  var id = 42
  fun label(text: String, y: Float) {
    operations += RcTextData(id, text)
    operations +=
      RcDrawText(id, 0, text.length, 0, text.length, RcFloatWord.literal(0f), word(y), false)
    id++
  }
  for (row in 0 until rows) label("Row $row", 10f * row)
  label(clock, 500f)
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}

private fun word(value: Float) = RcFloatWord.literal(value)

/**
 * A creator and a player joined by a channel that encodes and decodes every frame, as a socket
 * would. [deliver] decides whether a downstream message gets through.
 */
private class Session(
  val source: RcStreamSource = RcStreamSource(RcStreamOptions(maxInFlight = 100)),
  val player: RcStreamReceiver = RcStreamReceiver(),
  oneWay: Boolean = false,
  val autoAck: Boolean = true,
  var deliver: (Downstream) -> Boolean = { true },
) {
  var sender = source.connect(oneWay)
  val received = ArrayList<Downstream>()
  val upstream = ArrayList<Upstream>()
  val updates = ArrayList<RcStreamReceiver.Update>()

  fun start() = toPlayer(sender.start())

  fun publish(document: ByteArray) = toPlayer(source.publish(document)[sender].orEmpty())

  fun reconnect() {
    sender.close()
    sender = source.connect(sender.oneWay)
    start()
  }

  fun toPlayer(messages: List<Downstream>) {
    for (message in messages) {
      val frame = RcStreamMessage.decodeDownstream(message.encode())!!
      assertEquals(message, frame)
      received += frame
      if (!deliver(frame)) continue
      val update = player.receive(frame)
      if (update.version != null) updates += update
      val back = update.upstream + listOfNotNull(if (autoAck) player.ack(update) else null)
      toCreator(back)
    }
  }

  fun toCreator(messages: List<Upstream>) {
    for (message in messages) {
      val frame = RcStreamMessage.decodeUpstream(message.encode())!!
      assertEquals(message, frame)
      upstream += frame
      toPlayer(sender.onUpstream(frame))
    }
  }

  fun assertHolds(document: ByteArray) =
    assertContentEquals(
      document,
      player.current?.bytes,
      "the player holds the newest version",
    )
}
