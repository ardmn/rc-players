package ee.schimke.composeai.rcreactive

import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataRevision
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.asText
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * What a player of a live database's data and its creator say to each other beside the data itself
 * (`RcStructuredData`), and the one operation of a document's that needs them,
 * [RcOptimisticUpdate].
 */
@ExperimentalRcReactiveData
public object RcReactiveData : RcWireExtension {
  override val id: String = "ee.schimke.composeai.rcreactive"

  /** The vendor of `RcStructuredData`, whose own operations are numbered below 16. */
  internal const val VENDOR_ID: Int = 0x5953

  override val codecs: List<RcOperationCodec<out RcExtensionOperation>> =
    listOf(OptimisticUpdateCodec)

  /** How many mutations one player may have waiting for their answers. */
  public const val MAX_PENDING: Int = 256
}

/** What the player says. */
@ExperimentalRcReactiveData
public sealed interface RcReactiveRequest {
  /**
   * Said first on each connection. [client] is a random number that stays the same as the player
   * connects again, by which a mutation it has to send twice is made once.
   */
  public data class Hello(val client: Long) : RcReactiveRequest

  /**
   * Asks for what the document did. [number] counts the client's mutations from 1; everything
   * before [waiting] has been answered.
   */
  public data class Mutate(val number: Long, val waiting: Long, val message: RcDataMessage) :
    RcReactiveRequest

  public fun encode(): ByteArray {
    val out = RcWireWriter()
    when (this) {
      is Hello -> {
        out.writeU8(HELLO)
        out.writeLong(client)
      }
      is Mutate -> {
        out.writeU8(MUTATE)
        out.writeLong(number)
        out.writeLong(waiting)
        out.writeByteArray(message.encode())
      }
    }
    return out.toByteArray()
  }

  public companion object {
    /** Reads what [encode] wrote; throws [IllegalArgumentException] for anything else. */
    public fun decode(bytes: ByteArray): RcReactiveRequest {
      val input = RcWireReader(bytes, RcWireLimits())
      val request =
        when (val kind = input.readU8("request")) {
          HELLO -> Hello(input.readLong("client"))
          MUTATE ->
            Mutate(
              input.readLong("number"),
              input.readLong("waiting"),
              RcDataMessage.decode(input.readByteArray("message", bytes.size)),
            )
          else -> input.fail("request", "Unknown request $kind")
        }
      input.ensureExhausted()
      return request
    }
  }
}

/** The list at [list] of [source], whose elements have their keys at [by]. */
@ExperimentalRcReactiveData
public data class RcReactiveList(
  val source: String,
  val list: List<RcDataStep>,
  val by: RcDataStep,
)

/** What the creator says. */
@ExperimentalRcReactiveData
public sealed interface RcReactiveReply {
  /**
   * Whether what the creator shows is live: false while it has lost its database. [lists] are those
   * whose rows may move, so that the player asks for a row by its key, and never by its place.
   */
  public data class Status(val live: Boolean, val lists: List<RcReactiveList> = emptyList()) :
    RcReactiveReply

  /**
   * The mutation [number] is about to be made. It is not in what was sent before this, nor in its
   * source at [revision] or before, so what the player shows for it can be made over those. After
   * that it may be, until the [Answer] says.
   */
  public data class Taken(val number: Long, val revision: RcDataRevision?) : RcReactiveReply

  /**
   * The mutation [number] is over: refused for the reason [refused], or made. [revision] is one of
   * its source that has its outcome in it, and may be on its way still.
   */
  public data class Answer(
    val number: Long,
    val refused: String?,
    val revision: RcDataRevision?,
  ) : RcReactiveReply

  public fun encode(): ByteArray {
    val out = RcWireWriter()
    when (this) {
      is Status -> {
        out.writeU8(STATUS)
        out.writeBoolean(live)
        out.writeInt(lists.size)
        for (keyed in lists) {
          out.writeUtf8(keyed.source)
          out.writeUtf8(keyed.list.asText())
          out.writeUtf8(listOf(keyed.by).asText())
        }
      }
      is Answer -> {
        out.writeU8(ANSWER)
        out.writeLong(number)
        out.writeBoolean(refused != null)
        if (refused != null) out.writeUtf8(refused)
        out.writeRevision(revision)
      }
      is Taken -> {
        out.writeU8(TAKEN)
        out.writeLong(number)
        out.writeRevision(revision)
      }
    }
    return out.toByteArray()
  }

  public companion object {
    /** Reads what [encode] wrote; throws [IllegalArgumentException] for anything else. */
    public fun decode(bytes: ByteArray): RcReactiveReply {
      val input = RcWireReader(bytes, RcWireLimits())
      val reply =
        when (val kind = input.readU8("reply")) {
          STATUS ->
            Status(
              input.readBoolean("live"),
              List(input.readCount("lists", bytes.size)) {
                RcReactiveList(
                  input.readUtf8("source"),
                  rcDataPath(input.readUtf8("list")),
                  rcDataPath(input.readUtf8("by")).singleOrNull()
                    ?: input.fail("by", "Not one step"),
                )
              },
            )
          ANSWER ->
            Answer(
              input.readLong("number"),
              if (input.readBoolean("hasRefused")) input.readUtf8("refused") else null,
              input.readRevision(),
            )
          TAKEN -> Taken(input.readLong("number"), input.readRevision())
          else -> input.fail("reply", "Unknown reply $kind")
        }
      input.ensureExhausted()
      return reply
    }
  }
}

private fun RcWireWriter.writeRevision(revision: RcDataRevision?) {
  writeBoolean(revision != null)
  if (revision == null) return
  writeLong(revision.feed)
  writeLong(revision.revision)
}

private fun RcWireReader.readRevision(): RcDataRevision? =
  if (readBoolean("hasRevision")) RcDataRevision(readLong("feed"), readLong("revision")) else null

private const val HELLO = 1
private const val MUTATE = 2

private const val STATUS = 1
private const val ANSWER = 2
private const val TAKEN = 3
