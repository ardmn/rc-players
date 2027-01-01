package ee.schimke.composeai.rccreation.extensionsample

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * The wire half of an invented vendor's extension, one operation of each kind: a value
 * ([RcInitials]), a drawing ([RcDrawStar]), an action ([RcCycle]) and a container ([RcEachText]).
 * Creation, the edit library, streams and players all read and write the operations by it.
 */
object AcmeExtension : RcWireExtension {
  override val id: String = "com.example.acme"
  override val codecs: List<RcOperationCodec<out AcmeOperation>> =
    listOf(InitialsCodec, DrawStarCodec, CycleCodec, EachTextCodec)
  val wire: RcWireExtensions = RcWireExtensions(this)
}

/** A placeholder: AndroidX assigns a vendor its id. */
private const val VENDOR = 0x5A5A

// Not in AcmeExtension, whose list of the codecs would then need a codec that needs it first.
private fun acmeSpec(local: Int, name: String) =
  RcOperationSpec(RcExtendedOpcode.of(VENDOR, local), name)

sealed interface AcmeOperation : RcExtensionOperation {
  override val extensionId: String
    get() = AcmeExtension.id

  override val codec: RcOperationCodec<out AcmeOperation>

  override val opcode: Int
    get() = codec.spec.opcode
}

/** Declares text [outId]: the first letter of each word of text [textId]. */
data class RcInitials(val outId: Int, val textId: Int) : AcmeOperation {
  override val codec
    get() = InitialsCodec

  override val declaredIds
    get() = setOf(outId)
}

object InitialsCodec : RcOperationCodec<RcInitials> {
  override val spec = acmeSpec(1, "Initials")

  override fun decode(input: RcWireReader) =
    RcInitials(input.readDeclaredId("outId"), input.readId("textId"))

  override fun encode(output: RcWireWriter, value: RcInitials) {
    output.writeInt(value.outId)
    output.writeInt(value.textId)
  }
}

/** Draws a star of [points] points, [filled] (0 to 1) of the way across, over the whole canvas. */
data class RcDrawStar(val points: Int, val filled: RcFloatWord) : AcmeOperation {
  override val codec
    get() = DrawStarCodec
}

object DrawStarCodec : RcOperationCodec<RcDrawStar> {
  override val spec = acmeSpec(2, "DrawStar")

  override fun decode(input: RcWireReader): RcDrawStar {
    val points = input.readInt("points")
    if (points !in 3..100) input.fail("points", "A star has 3 to 100 points, not $points")
    return RcDrawStar(points, input.readFloatWord("filled"))
  }

  override fun encode(output: RcWireWriter, value: RcDrawStar) {
    output.writeInt(value.points)
    output.writeFloatWord(value.filled)
  }
}

/** An action: float [valueId] goes up by [step], and back to 0 once past [last]. */
data class RcCycle(val valueId: Int, val step: Float, val last: Float) : AcmeOperation {
  override val codec
    get() = CycleCodec
}

object CycleCodec : RcOperationCodec<RcCycle> {
  override val spec = acmeSpec(3, "Cycle")

  override fun decode(input: RcWireReader) =
    RcCycle(
      input.readId("valueId"),
      input.readFloatWord("step").value,
      input.readFloatWord("last").value,
    )

  override fun encode(output: RcWireWriter, value: RcCycle) {
    output.writeInt(value.valueId)
    output.writeFloatWord(RcFloatWord.literal(value.step))
    output.writeFloatWord(RcFloatWord.literal(value.last))
  }
}

/** A container, played once for each of [textIds], as text [itemId] in its body. */
data class RcEachText(val itemId: Int, val textIds: List<Int>) : AcmeOperation {
  override val codec
    get() = EachTextCodec

  override val declaredIds
    get() = setOf(itemId)

  override val opensContainer
    get() = true

  override fun expand(body: RcExtensionBody) {
    for (textId in textIds) body.repeat(mapOf(itemId to textId))
  }
}

object EachTextCodec : RcOperationCodec<RcEachText> {
  override val spec = acmeSpec(4, "EachText")

  override fun decode(input: RcWireReader): RcEachText {
    val itemId = input.readDeclaredId("itemId")
    return RcEachText(
      itemId,
      List(input.readCount("textIds", MAX_ITEMS)) { input.readId("textIds[$it]") },
    )
  }

  override fun encode(output: RcWireWriter, value: RcEachText) {
    output.writeInt(value.itemId)
    output.writeInt(value.textIds.size)
    value.textIds.forEach(output::writeInt)
  }

  private const val MAX_ITEMS = 1000
}
