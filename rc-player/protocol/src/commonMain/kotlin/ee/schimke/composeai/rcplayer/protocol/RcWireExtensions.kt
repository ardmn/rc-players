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
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
public annotation class ExperimentalRcWireExtension

/**
 * An operation decoded by an [RcWireExtension] rather than by [RcDocumentCodec] itself.
 *
 * The player treats it as an opaque leaf: it is kept in document order, and drawing hands it back
 * to the extension that decoded it. [extensionId] names that extension.
 */
public interface RcExtensionOperation : RcOperation {
  public val extensionId: String
}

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
  }
}
