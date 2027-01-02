package ee.schimke.composeai.rcplayer.protocol

/** A structured failure while reading an AndroidX Remote Compose byte stream. */
public class RcWireException(
  public val byteOffset: Int,
  public val operationOpcode: Int? = null,
  public val operationName: String? = null,
  public val fieldName: String? = null,
  message: String,
) :
  IllegalArgumentException(
    buildString {
      append(message)
      append(" at byte ")
      append(byteOffset)
      operationOpcode?.let { append(", opcode=$it") }
      operationName?.let { append(" ($it)") }
      fieldName?.let { append(", field=$it") }
    },
  )

/** Bounds-checked, big-endian reader matching AndroidX `WireBuffer`. */
public class RcWireReader
internal constructor(
  private val bytes: ByteArray,
  public val limits: RcWireLimits,
  private val idRemapper: RcIdRemapper?,
  internal val libraryApiLevel: Int,
  internal val profile: Int,
  internal val extensions: RcWireExtensions = RcWireExtensions.None,
  /** Where this reader starts in [bytes]; a scan of part of a document starts past its start. */
  startOffset: Int = 0,
  /** Where this reader stops in [bytes]: [remaining] counts to here, not to the array's end. */
  private val endOffset: Int = bytes.size,
) {
  /** Retains the original public constructor and its baseline AndroidX reader semantics. */
  public constructor(
    bytes: ByteArray,
    limits: RcWireLimits = RcWireLimits(),
  ) : this(
    bytes,
    limits,
    idRemapper = null,
    libraryApiLevel = 8,
    profile = RcWireProfiles.ANDROIDX_BASELINE,
  )

  public var offset: Int = startOffset
    private set

  public val remaining: Int
    get() = endOffset - offset

  /**
   * Told where each id field the codecs read sits (see [RcWireIdField]): what
   * [RcDocumentCodec.scan] reports, so an id can be found and moved in the bytes without decoding
   * them again. Null, the default, costs one null check per id.
   */
  internal var idObserver: RcWireScanSink? = null

  private fun noteId(wordOffset: Int, kind: Int) {
    idObserver?.idField(wordOffset, kind)
  }

  private var opcode: Int? = null
  private var operationName: String? = null

  public inline fun <T> inOperation(opcode: Int, name: String, block: RcWireReader.() -> T): T {
    val oldOpcode = currentOpcode()
    val oldName = currentOperationName()
    setOperation(opcode, name)
    return try {
      block()
    } finally {
      setOperation(oldOpcode, oldName)
    }
  }

  public fun readU8(field: String): Int {
    requireAvailable(1, field)
    return bytes[offset++].toInt() and 0xff
  }

  public fun readBoolean(field: String): Boolean =
    when (val value = readU8(field)) {
      0 -> false
      1 -> true
      else -> fail(field, "Invalid boolean byte $value")
    }

  public fun readU16(field: String): Int {
    requireAvailable(2, field)
    return (readU8Unchecked() shl 8) or readU8Unchecked()
  }

  public fun readInt(field: String): Int {
    requireAvailable(4, field)
    return (readU8Unchecked() shl 24) or
      (readU8Unchecked() shl 16) or
      (readU8Unchecked() shl 8) or
      readU8Unchecked()
  }

  /** Reads an integer resource id and applies the active macro-expansion mapping. */
  public fun readId(field: String): Int =
    readInt(field).let {
      noteId(offset - 4, RcWireIdField.FULL)
      idRemapper?.resolve(it) ?: it
    }

  /**
   * Applies the active mapping to an id already unpacked from an operation-specific flag word, the
   * word at [wordOffset] that holds it as [kind] ([RcWireIdField]) says.
   */
  internal fun resolveId(id: Int, wordOffset: Int, kind: Int): Int {
    noteId(wordOffset, kind)
    return idRemapper?.resolve(id) ?: id
  }

  /** As [resolveId], for the id of a path, which its operation declares. */
  internal fun declarePathId(id: Int, wordOffset: Int, kind: Int): Int {
    noteId(wordOffset, kind)
    return idRemapper?.declarePath(id) ?: id
  }

  /** Reads an id declaration, allocating a collision-free macro-local id when expanding. */
  public fun readDeclaredId(field: String): Int =
    readInt(field).let {
      noteId(offset - 4, RcWireIdField.FULL)
      idRemapper?.declare(it) ?: it
    }

  public fun readLong(field: String): Long {
    requireAvailable(8, field)
    var result = 0L
    repeat(8) { result = (result shl 8) or readU8Unchecked().toLong() }
    return result
  }

  /** Reads a long, translating AndroidX's long-encoded resource-id form when present. */
  public fun readRemappedLong(field: String): Long {
    val value = readLong(field)
    if (value !in 0x100000000L..0x1003fffffL) return value
    val id = (value - 0x100000000L).toInt()
    // The id is the long's low word; its high word stays 1 whatever the id.
    noteId(offset - 4, RcWireIdField.FULL)
    val mapped = idRemapper?.resolve(id) ?: return value
    return 0x100000000L + mapped
  }

  /** Read a float as raw bits so NaN-boxed ids are never canonicalised. */
  public fun readFloatWord(field: String): RcFloatWord {
    val word = RcFloatWord(readInt(field))
    val id = word.referencedId ?: return word
    noteId(offset - 4, RcWireIdField.LOW22)
    val mapped = idRemapper?.resolve(id) ?: return word
    return RcFloatWord((word.bits and 0xffc00000.toInt()) or (mapped and 0x003fffff))
  }

  public fun readByteArray(field: String, maximum: Int = limits.maxBlobBytes): ByteArray {
    val count = readCount("$field.length", maximum)
    requireAvailable(count, field)
    return bytes.copyOfRange(offset, offset + count).also { offset += count }
  }

  /** Reads an already-sized byte region, such as a macro definition body. */
  public fun readRawBytes(
    count: Int,
    field: String,
    maximum: Int = limits.maxBlobBytes,
  ): ByteArray {
    if (count < 0 || count > maximum) fail(field, "Invalid byte count $count; expected 0..$maximum")
    requireAvailable(count, field)
    return bytes.copyOfRange(offset, offset + count).also { offset += count }
  }

  /** Advances over an already-sized region after validating its bounds. */
  public fun skipRawBytes(count: Int, field: String) {
    requireAvailable(count, field)
    offset += count
  }

  public fun readUtf8(field: String, maximum: Int = limits.maxStringBytes): String {
    val data = readByteArray(field, maximum)
    return try {
      data.decodeToString(throwOnInvalidSequence = true)
    } catch (failure: CharacterCodingException) {
      fail(field, "Invalid UTF-8", failure)
    }
  }

  public fun readCount(field: String, maximum: Int): Int {
    val count = readInt(field)
    if (count < 0 || count > maximum) {
      fail(field, "Invalid count $count; expected 0..$maximum")
    }
    return count
  }

  public fun ensureExhausted() {
    if (remaining != 0) fail(null, "$remaining trailing bytes")
  }

  public fun fail(field: String?, message: String, cause: Throwable? = null): Nothing {
    val detail = if (cause?.message.isNullOrEmpty()) message else "$message: ${cause.message}"
    throw RcWireException(offset, opcode, operationName, field, detail)
  }

  @PublishedApi internal fun currentOpcode(): Int? = opcode

  @PublishedApi internal fun currentOperationName(): String? = operationName

  @PublishedApi
  internal fun setOperation(opcode: Int?, name: String?) {
    this.opcode = opcode
    this.operationName = name
  }

  private fun requireAvailable(count: Int, field: String?) {
    if (count < 0 || remaining < count) {
      fail(field, "Truncated input: need $count bytes, have $remaining")
    }
  }

  private fun readU8Unchecked(): Int = bytes[offset++].toInt() and 0xff
}

/** Mutable, forkable ID translation context used while materializing macro bodies. */
public class RcIdRemapper
private constructor(
  initialMappings: Map<Int, Int>,
  /** Whether each copy has paths of its own. A macro's don't: AndroidX reads a path's id as is. */
  private val copiesPaths: Boolean,
  private val allocate: (Int) -> Int,
) {
  private val mappings: MutableMap<Int, Int> = initialMappings.toMutableMap()

  public fun resolve(id: Int): Int = mappings[id] ?: id

  public fun declare(id: Int): Int {
    if (id == -1 || id in 0..41) return resolve(id)
    return mappings.getOrPut(id) { allocate(id) }
  }

  internal fun declarePath(id: Int): Int = if (copiesPaths) declare(id) else resolve(id)

  public fun fork(additionalMappings: Map<Int, Int> = emptyMap()): RcIdRemapper =
    RcIdRemapper(mappings + additionalMappings, copiesPaths, allocate)

  public companion object {
    public fun expanding(
      mappings: Map<Int, Int> = emptyMap(),
      reservedIds: Set<Int> = emptySet(),
    ): RcIdRemapper {
      val ids = RcIdAllocator(reservedIds)
      return RcIdRemapper(mappings, copiesPaths = false) { ids.allocate() }
    }

    /** A remapper that asks [allocate] for the id each declared id becomes, once, and keeps it. */
    public fun allocating(
      mappings: Map<Int, Int> = emptyMap(),
      allocate: (declared: Int) -> Int,
    ): RcIdRemapper = RcIdRemapper(mappings, copiesPaths = true, allocate)
  }
}

private class RcIdAllocator(private val reservedIds: Set<Int>, private var next: Int = 42) {
  fun allocate(): Int {
    while (next in reservedIds) next++
    if (next > 0x3fffff) error("Macro expansion exhausted the RC id space")
    return next++
  }
}

public class RcWireLimits(
  public val maxDocumentBytes: Int = 16 * 1024 * 1024,
  public val maxBlobBytes: Int = 8 * 1024 * 1024,
  public val maxStringBytes: Int = 4_000,
  public val maxTableEntries: Int = 1_000,
  public val maxPaintWords: Int = 1_024,
  public val maxPathWords: Int = 20_000,
  public val maxCollectionEntries: Int = 2_000,
  public val maxImageDimension: Int = 8_192,
) {
  /** Decoder work ceiling kept outside the primary constructor to preserve its published ABI. */
  public var maxOperations: Int = 100_000
    private set

  public constructor(
    maxDocumentBytes: Int = 16 * 1024 * 1024,
    maxBlobBytes: Int = 8 * 1024 * 1024,
    maxStringBytes: Int = 4_000,
    maxTableEntries: Int = 1_000,
    maxPaintWords: Int = 1_024,
    maxPathWords: Int = 20_000,
    maxCollectionEntries: Int = 2_000,
    maxImageDimension: Int = 8_192,
    maxOperations: Int,
  ) : this(
    maxDocumentBytes,
    maxBlobBytes,
    maxStringBytes,
    maxTableEntries,
    maxPaintWords,
    maxPathWords,
    maxCollectionEntries,
    maxImageDimension,
  ) {
    this.maxOperations = maxOperations
  }

  public operator fun component1(): Int = maxDocumentBytes

  public operator fun component2(): Int = maxBlobBytes

  public operator fun component3(): Int = maxStringBytes

  public operator fun component4(): Int = maxTableEntries

  public operator fun component5(): Int = maxPaintWords

  public operator fun component6(): Int = maxPathWords

  public operator fun component7(): Int = maxCollectionEntries

  public operator fun component8(): Int = maxImageDimension

  public fun copy(
    maxDocumentBytes: Int = this.maxDocumentBytes,
    maxBlobBytes: Int = this.maxBlobBytes,
    maxStringBytes: Int = this.maxStringBytes,
    maxTableEntries: Int = this.maxTableEntries,
    maxPaintWords: Int = this.maxPaintWords,
    maxPathWords: Int = this.maxPathWords,
    maxCollectionEntries: Int = this.maxCollectionEntries,
    maxImageDimension: Int = this.maxImageDimension,
  ): RcWireLimits =
    RcWireLimits(
      maxDocumentBytes,
      maxBlobBytes,
      maxStringBytes,
      maxTableEntries,
      maxPaintWords,
      maxPathWords,
      maxCollectionEntries,
      maxImageDimension,
      maxOperations,
    )

  override fun equals(other: Any?): Boolean =
    other is RcWireLimits &&
      maxDocumentBytes == other.maxDocumentBytes &&
      maxBlobBytes == other.maxBlobBytes &&
      maxStringBytes == other.maxStringBytes &&
      maxTableEntries == other.maxTableEntries &&
      maxPaintWords == other.maxPaintWords &&
      maxPathWords == other.maxPathWords &&
      maxCollectionEntries == other.maxCollectionEntries &&
      maxImageDimension == other.maxImageDimension &&
      maxOperations == other.maxOperations

  override fun hashCode(): Int {
    var result = maxDocumentBytes
    result = 31 * result + maxBlobBytes
    result = 31 * result + maxStringBytes
    result = 31 * result + maxTableEntries
    result = 31 * result + maxPaintWords
    result = 31 * result + maxPathWords
    result = 31 * result + maxCollectionEntries
    result = 31 * result + maxImageDimension
    return 31 * result + maxOperations
  }

  override fun toString(): String =
    "RcWireLimits(maxDocumentBytes=$maxDocumentBytes, maxBlobBytes=$maxBlobBytes, " +
      "maxStringBytes=$maxStringBytes, maxTableEntries=$maxTableEntries, " +
      "maxPaintWords=$maxPaintWords, maxPathWords=$maxPathWords, " +
      "maxCollectionEntries=$maxCollectionEntries, maxImageDimension=$maxImageDimension, " +
      "maxOperations=$maxOperations)"
}

/** A shared decoder-work allowance for related operation bodies such as macro expansions. */
public class RcOperationBudget(public val maximum: Int = 100_000) {
  private var consumed: Int = 0

  internal fun consume(byteOffset: Int, opcode: Int, context: String) {
    consumed += 1
    if (consumed > maximum) {
      throw RcWireException(
        byteOffset,
        opcode,
        fieldName = "opcode",
        message = "$context exceeds $maximum operations",
      )
    }
  }
}

/** AndroidX document profile bits consumed by conditional [RcSkip] operations. */
public object RcWireProfiles {
  public const val ANDROIDX_BASELINE: Int = 0x200
  public const val ANDROIDX_EXPERIMENTAL: Int = 0x201
}

/** Growable, big-endian writer used by symmetric operation codecs and conformance tests. */
public class RcWireWriter(initialCapacity: Int = 256) {
  private var bytes: ByteArray = ByteArray(initialCapacity.coerceAtLeast(1))
  public var size: Int = 0
    private set

  public fun writeU8(value: Int) {
    ensureCapacity(1)
    bytes[size++] = value.toByte()
  }

  public fun writeBoolean(value: Boolean) {
    writeU8(if (value) 1 else 0)
  }

  public fun writeU16(value: Int) {
    ensureCapacity(2)
    bytes[size++] = (value ushr 8).toByte()
    bytes[size++] = value.toByte()
  }

  public fun writeInt(value: Int) {
    ensureCapacity(4)
    bytes[size++] = (value ushr 24).toByte()
    bytes[size++] = (value ushr 16).toByte()
    bytes[size++] = (value ushr 8).toByte()
    bytes[size++] = value.toByte()
  }

  public fun writeLong(value: Long) {
    ensureCapacity(8)
    for (shift in 56 downTo 0 step 8) bytes[size++] = (value ushr shift).toByte()
  }

  public fun writeFloatWord(value: RcFloatWord) {
    writeInt(value.bits)
  }

  public fun writeByteArray(value: ByteArray) {
    writeInt(value.size)
    ensureCapacity(value.size)
    value.copyInto(bytes, size)
    size += value.size
  }

  /** Writes bytes without a length prefix. */
  public fun writeRawBytes(value: ByteArray) {
    ensureCapacity(value.size)
    value.copyInto(bytes, size)
    size += value.size
  }

  public fun writeUtf8(value: String) {
    writeByteArray(value.encodeToByteArray())
  }

  public fun toByteArray(): ByteArray = bytes.copyOf(size)

  private fun ensureCapacity(additional: Int) {
    val required = size + additional
    if (required <= bytes.size) return
    var next = bytes.size
    while (next < required) next = (next * 2).coerceAtLeast(required)
    bytes = bytes.copyOf(next)
  }
}
