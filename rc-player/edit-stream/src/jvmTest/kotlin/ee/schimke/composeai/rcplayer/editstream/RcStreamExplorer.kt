package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Downstream
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Upstream
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import java.util.concurrent.ConcurrentHashMap

/** One thing that can happen to a stream next. */
internal enum class StreamStep(val says: String, val fault: Boolean = false) {
  Publish("the creator makes a version"),
  ToPlayer("the player takes a message"),
  ToCreator("the creator takes a message"),
  Close("the creator finishes"),
  Unreadable("the creator makes a version the player cannot read", fault = true),
  Lose("a message to the player is lost", fault = true),
  Damage("a message to the player arrives damaged", fault = true),
  Repeat("a message reaches the player twice", fault = true),
  Forget("the player loses what it holds", fault = true),
  Reconnect("the connection drops and comes back", fault = true),
  Restore("the creator restarts from what it saved", fault = true),
  Replace("the creator restarts as a new stream", fault = true),
}

/** A rule that did not hold: how often, and the shortest way there. */
internal data class BrokenStreamRule(
  val rule: String,
  val times: Long,
  val shortest: List<String>,
) {
  override fun toString(): String =
    "$rule ($times times), for example:\n" +
      shortest.withIndex().joinToString("\n") { (i, s) -> "  ${i + 1}. $s" }
}

/**
 * Tries every order of up to [depth] steps, [faults] of them faults, on a real [RcStreamSource],
 * [RcStreamSender] and [RcStreamReceiver] joined by two queues, and checks after each that the
 * player has only shown versions the creator made, never an older one after a newer, and that once
 * nothing more goes wrong it ends on the newest.
 *
 * What holds here is checked only within those bounds; it is not a proof.
 */
internal class RcStreamExplorer(
  private val depth: Int,
  private val faults: Int,
  private val steps: List<StreamStep>,
  private val options: RcStreamOptions = RcStreamOptions(),
  private val features: Int = RcStreamMessage.FEATURE_REMAP,
  private val oneWay: Boolean = false,
) {
  private val broken = ConcurrentHashMap<String, BrokenStreamRule>()

  fun explore(): List<BrokenStreamRule> {
    val starts = extensions(emptyList()).flatMap { first -> extensions(first) + listOf(first) }
    starts.parallelStream().forEach { order ->
      check(order)
      if (order.size == 2) walk(order)
    }
    return broken.values.sortedBy { it.rule }
  }

  private fun walk(order: List<StreamStep>) {
    for (next in extensions(order)) {
      check(next)
      walk(next)
    }
  }

  private fun extensions(order: List<StreamStep>): List<List<StreamStep>> {
    if (order.size == depth) return emptyList()
    val world = World()
    order.forEach(world::take)
    val spent = order.count { it.fault }
    return steps.filter { world.can(it) && (!it.fault || spent < faults) }.map { order + it }
  }

  /** Runs [order] and then lets every message through. */
  private fun check(order: List<StreamStep>) {
    val world = World()
    try {
      order.forEach(world::take)
      world.settle()
      // The player hears that a message was lost, or that there is something it can read after what
      // it refused, only from the next version.
      val waits =
        StreamStep.Lose in order ||
          StreamStep.Unreadable in order ||
          (StreamStep.Damage in order && order.count { it in WHOLE_AGAIN } > 1)
      if (!world.isCurrent() && waits && !world.closed) {
        world.take(StreamStep.Publish)
        world.settle()
      }
      // Once the stream has ended the player can only connect again.
      if (!world.isCurrent() && StreamStep.Forget in order && world.closed) {
        world.take(StreamStep.Reconnect)
        world.settle()
      }
      if (oneWay && !world.closed) {
        // Nothing comes back, so a broken player waits for the next keyframe.
        repeat(options.keyframeEvery) {
          if (!world.isCurrent()) world.take(StreamStep.Publish)
          world.settle()
        }
      }
      if (!world.isCurrent()) {
        if (!world.closed)
          repeat(20) {
            world.take(StreamStep.Publish)
            world.settle()
          }
        throw Broken(
          "the player ends on the newest version" +
            if (world.isCurrent()) " (late)" else " (never does)",
        )
      }
    } catch (failure: Broken) {
      fail(failure.message!!, order)
    } catch (failure: RuntimeException) {
      fail("nothing is thrown (${failure::class.simpleName}: ${failure.message})", order)
    }
  }

  private fun fail(rule: String, order: List<StreamStep>) {
    val found = BrokenStreamRule(rule, 1, order.map { it.says })
    broken.merge(rule, found) { a, b ->
      val shortest =
        minOf(a.shortest, b.shortest, compareBy<List<String>>({ it.size }, { it.joinToString() }))
      BrokenStreamRule(rule, a.times + 1, shortest)
    }
  }

  private companion object {
    /**
     * After one of these the player asks; if what it then gets is damaged, it does not ask again.
     */
    val WHOLE_AGAIN = setOf(StreamStep.Damage, StreamStep.Forget)
  }

  private class Broken(message: String) : RuntimeException(message)

  private inner class World {
    private var source = RcStreamSource(options, stream = 1)
    private var sender = source.connect(oneWay, features)
    private val player =
      RcStreamReceiver(features, RcWireLimits(maxDocumentBytes = UNREADABLE.bytes.size - 1))
    private val down = ArrayDeque<Downstream>()
    private val up = ArrayDeque<Upstream>()
    private val made = ArrayList<RcWireIndex>()
    /** Where in [made] the version on screen is: the earliest place it can be. */
    private var shown = -1

    val closed: Boolean
      get() = source.closed != null

    init {
      publish()
      down += sender.start()
    }

    fun can(step: StreamStep): Boolean =
      when (step) {
        StreamStep.Publish,
        StreamStep.Unreadable -> !closed
        StreamStep.Close -> !closed && made.last() !== UNREADABLE
        StreamStep.ToPlayer,
        StreamStep.Repeat -> down.isNotEmpty()
        // Once the stream has ended there is no way back to ask for it again.
        StreamStep.Lose,
        StreamStep.Damage ->
          !closed && (down.firstOrNull() is Document || down.firstOrNull() is Changeset)
        StreamStep.ToCreator -> up.isNotEmpty()
        StreamStep.Reconnect -> true
        StreamStep.Forget,
        StreamStep.Restore,
        StreamStep.Replace -> !closed
      }

    fun take(step: StreamStep) {
      when (step) {
        StreamStep.Publish -> publish()
        StreamStep.Unreadable -> publish(UNREADABLE)
        StreamStep.ToPlayer -> deliver(down.removeFirst())
        StreamStep.ToCreator -> down += sender.onUpstream(up.removeFirst())
        StreamStep.Close -> down += source.close()[sender].orEmpty()
        StreamStep.Lose -> down.removeFirst()
        StreamStep.Damage -> deliver(damaged(down.removeFirst()))
        StreamStep.Repeat -> deliver(down.first())
        StreamStep.Forget -> up += player.forget()
        StreamStep.Reconnect -> reconnect()
        StreamStep.Restore -> {
          source = RcStreamSource.restore(source.save(), options)
          reconnect()
        }
        StreamStep.Replace -> {
          source = RcStreamSource(options, stream = source.stream + 1)
          source.publish(made.last())
          reconnect()
        }
      }
    }

    private fun publish(next: RcWireIndex = VERSIONS[made.size % VERSIONS.size]) {
      made += next
      down += source.publish(next)[sender].orEmpty()
    }

    private fun reconnect() {
      sender.close()
      down.clear()
      up.clear()
      sender = source.connect(oneWay, features)
      down += sender.start()
    }

    private fun damaged(message: Downstream): Downstream =
      when (message) {
        is Document ->
          Document(message.seq, message.to, message.bytes.copyOf(message.bytes.size - 1))
        is Changeset ->
          Changeset(
            message.seq,
            message.from,
            message.to,
            message.changeset.copyOf(message.changeset.size - 1),
          )
        else -> message
      }

    private fun deliver(message: Downstream) {
      val held = player.current
      val update = player.receive(message)
      up += update.upstream
      player.ack(update)?.let(up::add)
      val version = update.version
      if (version == null) {
        if (player.current !== held) throw Broken("the version held changes only with an update")
        return
      }
      val at =
        (maxOf(shown, 0) until made.size).firstOrNull {
          made[it].bytes.contentEquals(version.bytes)
        }
      if (at == null) {
        val known = made.any { it.bytes.contentEquals(version.bytes) }
        throw Broken(
          if (known) "a version is never followed by an older one"
          else "only versions the creator made are shown",
        )
      }
      shown = at
    }

    /** Lets every message through, until neither end has more to say. */
    fun settle() {
      var taken = 0
      while (down.isNotEmpty() || up.isNotEmpty()) {
        if (taken++ > 100) throw Broken("the two ends stop talking")
        take(if (down.isNotEmpty()) StreamStep.ToPlayer else StreamStep.ToCreator)
      }
    }

    fun isCurrent(): Boolean =
      player.current?.bytes?.contentEquals(made.last().bytes) == true &&
        (!closed || player.endReason == RcStreamMessage.END_DONE)
  }
}
