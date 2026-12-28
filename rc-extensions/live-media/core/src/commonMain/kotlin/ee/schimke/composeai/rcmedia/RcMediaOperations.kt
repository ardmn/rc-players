package ee.schimke.composeai.rcmedia

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** The wire half of the live media extension: three operations, numbered from 0x50. */
@ExperimentalRcLiveMedia
public object RcLiveMedia : RcWireExtension {
  /** The vendor of the other experiments here, whose operations have other numbers. */
  internal const val VENDOR_ID: Int = 0x5953

  override val id: String = "ee.schimke.composeai.livemedia"
  override val codecs: List<RcOperationCodec<out RcMediaOperation>> =
    listOf(MediaSourceCodec, MediaAgeCodec, DrawMediaCodec)
}

/** How a source is doing, as the integer an [RcMediaSource] declares. */
@ExperimentalRcLiveMedia
public enum class RcMediaStatus(public val wireValue: Int) {
  /** Nothing plays media here: also what a player without the extension reads. */
  None(0),
  /** Asked for, with no picture yet. */
  Connecting(1),
  Playing(2),
  /** The document asked it to stop. */
  Paused(3),
  /** It couldn't be reached or was lost. It is tried again. */
  Failed(4),
  /** It played to its end. */
  Ended(5),
  /** The host has nothing to play by that name, so trying again won't help. */
  Unavailable(6),
}

/** How a picture fits the space it is drawn in: AndroidX's `ImageScaling`, value for value. */
@ExperimentalRcLiveMedia
public enum class RcMediaScale(public val wireValue: Int) {
  None(0),
  Inside(1),
  FillWidth(2),
  FillHeight(3),
  Fit(4),
  Crop(5),
  FillBounds(6),
}

@ExperimentalRcLiveMedia
public sealed interface RcMediaOperation : RcExtensionOperation {
  override val extensionId: String
    get() = RcLiveMedia.id

  override val codec: RcOperationCodec<out RcMediaOperation>

  override val opcode: Int
    get() = codec.spec.opcode
}

/**
 * Names a camera or a video: the text [sourceId], which means what the host says it does. It plays
 * while the integer [playId] isn't 0 and an [RcDrawMedia] shows it.
 *
 * It declares the integer [mediaId], an [RcMediaStatus], which is also what the other operations
 * know it by.
 */
@ExperimentalRcLiveMedia
public data class RcMediaSource(val mediaId: Int, val sourceId: Int, val playId: Int) :
  RcMediaOperation {
  override val codec: RcOperationCodec<RcMediaSource>
    get() = MediaSourceCodec

  override val declaredIds: Set<Int>
    get() = setOf(mediaId)
}

/**
 * Declares the integer [ageId]: the whole seconds since [mediaId]'s last picture came, and -1
 * before the first and while it is paused. It counts on after the source is lost, to say when it
 * was last seen.
 */
@ExperimentalRcLiveMedia
public data class RcMediaAge(val ageId: Int, val mediaId: Int) : RcMediaOperation {
  override val codec: RcOperationCodec<RcMediaAge>
    get() = MediaAgeCodec

  override val declaredIds: Set<Int>
    get() = setOf(ageId)
}

/**
 * Draws [mediaId]'s latest picture over the whole canvas, at the paint's opacity, and nothing when
 * there is none: what is drawn under it shows instead.
 */
@ExperimentalRcLiveMedia
public data class RcDrawMedia(val mediaId: Int, val scale: RcMediaScale) : RcMediaOperation {
  override val codec: RcOperationCodec<RcDrawMedia>
    get() = DrawMediaCodec
}

private fun mediaSpec(localId: Int, name: String) =
  RcOperationSpec(RcExtendedOpcode.of(RcLiveMedia.VENDOR_ID, localId), name)

private object MediaSourceCodec : RcOperationCodec<RcMediaSource> {
  override val spec = mediaSpec(0x50, "MediaSource")

  override fun decode(input: RcWireReader) =
    RcMediaSource(
      input.readDeclaredId("mediaId"),
      input.readId("sourceId"),
      input.readId("playId"),
    )

  override fun encode(output: RcWireWriter, value: RcMediaSource) {
    output.writeInt(value.mediaId)
    output.writeInt(value.sourceId)
    output.writeInt(value.playId)
  }
}

private object MediaAgeCodec : RcOperationCodec<RcMediaAge> {
  override val spec = mediaSpec(0x51, "MediaAge")

  override fun decode(input: RcWireReader) =
    RcMediaAge(input.readDeclaredId("ageId"), input.readId("mediaId"))

  override fun encode(output: RcWireWriter, value: RcMediaAge) {
    output.writeInt(value.ageId)
    output.writeInt(value.mediaId)
  }
}

private object DrawMediaCodec : RcOperationCodec<RcDrawMedia> {
  override val spec = mediaSpec(0x52, "DrawMedia")

  override fun decode(input: RcWireReader): RcDrawMedia {
    val mediaId = input.readId("mediaId")
    val scale = input.readInt("scale")
    return RcDrawMedia(
      mediaId,
      RcMediaScale.entries.find { it.wireValue == scale }
        ?: input.fail("scale", "$scale is no way to scale a picture"),
    )
  }

  override fun encode(output: RcWireWriter, value: RcDrawMedia) {
    output.writeInt(value.mediaId)
    output.writeInt(value.scale.wireValue)
  }
}
