package ee.schimke.composeai.rcplayer.protocol

/**
 * Marks the wire-extension API: a way to decode operations this library does not ship, such as the
 * draft 3D operations still in AndroidX review. Opcodes registered through it are not part of any
 * published AndroidX profile and may be reassigned upstream, so a document that uses them is tied
 * to the extension version that wrote it.
 */
@RequiresOptIn(
  message =
    "Wire extensions decode draft operations whose layout may change before AndroidX ships them.",
  level = RequiresOptIn.Level.WARNING,
)
@Retention(AnnotationRetention.BINARY)
@Target(
  AnnotationTarget.CLASS,
  AnnotationTarget.CONSTRUCTOR,
  AnnotationTarget.FUNCTION,
  AnnotationTarget.PROPERTY,
)
public annotation class ExperimentalRcWireExtension

/**
 * An operation decoded by an [RcWireExtension] rather than by [RcDocumentCodec] itself.
 *
 * It is kept in document order, and the player hands it back to the extension that decoded it, to
 * draw it, to work out the values it declares, or to run it as an action. [extensionId] names that
 * extension.
 */
public interface RcExtensionOperation : RcOperation {
  public val extensionId: String

  /**
   * The codec that writes this operation, and reads it back. With one, everything that encodes an
   * operation it holds (the creation writer, the edit library, the linker) can, without being told
   * which extensions there are. Without one, only what is given its extension's [RcWireExtensions]
   * can.
   */
  @ExperimentalRcWireExtension
  public val codec: RcOperationCodec<out RcExtensionOperation>?
    get() = null

  /**
   * The ids of the values this operation declares, each read in its codec by
   * [RcWireReader.readDeclaredId]. The extension works them out when the player evaluates it.
   */
  public val declaredIds: Set<Int>
    get() = emptySet()

  /**
   * Whether this operation opens a container: what follows it, up to the matching
   * [RcOpcodes.CONTAINER_END], is its body. It has to be the same for every operation of its
   * opcode.
   */
  public val opensContainer: Boolean
    get() = false

  /**
   * Says what a container's [body] becomes when a player links the document, as `MacroForEach`
   * does: nothing, the body once ([RcExtensionBody.play]), or a copy for each of the things it is
   * repeated over ([RcExtensionBody.repeat]). The operation itself stays ahead of the result, as an
   * operation with no body.
   */
  public fun expand(body: RcExtensionBody): Unit = body.play()
}

/** The body of a vendor's container, for [RcExtensionOperation.expand] to place. */
public interface RcExtensionBody {
  /** Places the body as it was written, with its own ids; at most once. */
  public fun play()

  /**
   * Places a copy of the body. Every id the body declares (each operation's own, a component's
   * included) is a new one in the copy, and what the copy reads of them follows; [ids] says what
   * each of the container's own ids stands for in it; and any other id is the one outside, shared
   * by every copy.
   */
  public fun repeat(ids: Map<Int, Int> = emptyMap())
}

/** Whether this operation opens a container: one of the built-in ones, or a vendor's. */
public val RcOperation.startsContainer: Boolean
  get() = if (this is RcExtensionOperation) opensContainer else opcode in RcOpcodes.CONTAINER_STARTS

/**
 * A named set of codecs for operations outside the built-in table.
 *
 * Every codec's opcode must be a vendor's own ([RcExtendedOpcode]) or a one-byte opcode the
 * built-in table leaves free; [RcWireExtensions] refuses one that would shadow a built-in
 * operation, because a document that decodes differently depending on which extensions a host
 * installed is worse than one that fails to decode.
 */
@ExperimentalRcWireExtension
public interface RcWireExtension {
  /** Stable identifier, also carried by every operation this extension decodes. */
  public val id: String

  /**
   * Which version of its operations and of its stream messages this reads and writes, from 1. A
   * version also reads all that an earlier one wrote; a change that breaks that needs another [id].
   * A document carries no version: a stream's player says its own, so the creator can send it
   * something else than an operation it does not know.
   */
  public val version: Int
    get() = 1

  public val codecs: List<RcOperationCodec<out RcExtensionOperation>>
}

/**
 * AndroidX's extended (OEM) opcodes: operations scoped to a vendor, which can never collide with a
 * built-in opcode or with another vendor's.
 *
 * On the wire one is the byte [ESCAPE] and then the whole 32-bit opcode, big-endian: the vendor id
 * in the high half and the operation's own id, from 1, in the low half. The payload follows with no
 * length, so a reader that does not know the vendor cannot skip the operation. The format is the
 * one AndroidX's `remote-generator` writes and reads for an OEM extension schema (androidx-main,
 * December 2026); its document profile bit is `RcProfiles.PROFILE_OEM`.
 */
@ExperimentalRcWireExtension
public object RcExtendedOpcode {
  /** The one-byte opcode that says a 32-bit one follows. */
  public const val ESCAPE: Int = 0xFF

  /** The document profile bit (`RcProfiles.PROFILE_OEM`) of a document that may use these. */
  public const val PROFILE_OEM: Int = 0x4

  public const val MIN_VENDOR_ID: Int = 0x0001
  public const val MAX_VENDOR_ID: Int = 0x7FFE
  public const val MAX_LOCAL_ID: Int = 0xFFFF

  /** The extended opcode of operation [localId] of vendor [vendorId]. */
  public fun of(vendorId: Int, localId: Int): Int {
    require(vendorId in MIN_VENDOR_ID..MAX_VENDOR_ID) { "Vendor id $vendorId is out of range" }
    require(localId in 1..MAX_LOCAL_ID) { "Local id $localId is out of range" }
    return (vendorId shl 16) or localId
  }

  /** Whether [opcode] is one a vendor's extension can own. */
  public fun isExtended(opcode: Int): Boolean =
    vendorId(opcode) in MIN_VENDOR_ID..MAX_VENDOR_ID && localId(opcode) != 0

  public fun vendorId(opcode: Int): Int = opcode ushr 16

  public fun localId(opcode: Int): Int = opcode and MAX_LOCAL_ID
}

/** The wire extensions a decode may consult, in addition to the built-in operations. */
@ExperimentalRcWireExtension
public class RcWireExtensions(extensions: List<RcWireExtension>) {
  public constructor(vararg extensions: RcWireExtension) : this(extensions.toList())

  public val extensions: List<RcWireExtension> = extensions.toList()

  private val codecs: Map<Int, RcOperationCodec<out RcExtensionOperation>> = buildMap {
    for (extension in this@RcWireExtensions.extensions) {
      for (codec in extension.codecs) {
        val opcode = codec.spec.opcode
        require(opcode in 0 until RcExtendedOpcode.ESCAPE || RcExtendedOpcode.isExtended(opcode)) {
          "Extension ${extension.id}: opcode $opcode is neither one byte nor a vendor's"
        }
        require(!RcDocumentCodec.isBuiltIn(opcode)) {
          "Extension ${extension.id}: opcode $opcode (${codec.spec.name}) is a built-in operation"
        }
        val previous = put(opcode, codec)
        require(previous == null) {
          "Extension ${extension.id}: opcode $opcode is already registered as ${previous?.spec?.name}"
        }
      }
    }
  }

  /**
   * The whole opcode that starts with the byte [first] at [input]: [first] itself, or the extended
   * opcode after an [RcExtendedOpcode.ESCAPE]. With no extensions nothing more is read, so a
   * document is refused at the same byte, and for the same reason, as it is without this API.
   */
  internal fun readOpcode(first: Int, input: RcWireReader): Int {
    if (first != RcExtendedOpcode.ESCAPE || codecs.isEmpty()) return first
    val opcode = input.readInt("extendedOpcode")
    if (!RcExtendedOpcode.isExtended(opcode)) {
      input.fail("extendedOpcode", "Invalid extended opcode 0x${opcode.toUInt().toString(16)}")
    }
    return opcode
  }

  /** Opcodes this set decodes. */
  public val opcodes: Set<Int>
    get() = codecs.keys

  /** The document profile bits these extensions add to what a decoder supports. */
  internal val profiles: Int =
    if (codecs.keys.any(RcExtendedOpcode::isExtended)) RcExtendedOpcode.PROFILE_OEM else 0

  public fun codec(opcode: Int): RcOperationCodec<out RcExtensionOperation>? = codecs[opcode]

  /** This set and [other] together; an opcode both register is an error. */
  public operator fun plus(other: RcWireExtensions): RcWireExtensions =
    RcWireExtensions(extensions + other.extensions.filter { it !in extensions })

  public companion object {
    /** No extensions: exactly the built-in decoder. */
    public val None: RcWireExtensions = RcWireExtensions(emptyList())

    /**
     * What reads back the vendors' operations among [operations]: the codec each has
     * ([RcExtensionOperation.codec]), and what each macro's body was decoded with. For code that
     * has a document's operations and not the extensions it was decoded with.
     */
    public fun of(operations: Iterable<RcOperation>): RcWireExtensions {
      var codecs: LinkedHashMap<Int, RcOperationCodec<out RcExtensionOperation>>? = null
      fun add(codec: RcOperationCodec<out RcExtensionOperation>) {
        val held =
          codecs
            ?: LinkedHashMap<Int, RcOperationCodec<out RcExtensionOperation>>().also {
              codecs = it
            }
        if (codec.spec.opcode !in held) held[codec.spec.opcode] = codec
      }
      for (operation in operations) {
        if (operation is RcExtensionOperation) operation.codec?.let(::add)
        if (operation is RcMacroDefine) operation.extensions.codecs.values.forEach(::add)
      }
      val found = codecs?.values?.toList() ?: return None
      return RcWireExtensions(
        object : RcWireExtension {
          override val id: String = "operations"
          override val codecs: List<RcOperationCodec<out RcExtensionOperation>> = found
        },
      )
    }

    /** [known], and what else reads back the vendors' operations among [operations]. */
    public fun of(operations: Iterable<RcOperation>, known: RcWireExtensions): RcWireExtensions {
      val held = of(operations).codecs
      val others = held.filterKeys { it !in known.codecs }.values.toList()
      if (others.isEmpty()) return known
      return known +
        RcWireExtensions(
          object : RcWireExtension {
            override val id: String = "operations"
            override val codecs: List<RcOperationCodec<out RcExtensionOperation>> = others
          },
        )
    }
  }
}
