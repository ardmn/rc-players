package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

/**
 * The Kotlin player as the oracle for the Swift session's value resolution: seeded documents and
 * steps, with every observed view after each step, recorded for
 * `NativeSwiftValueResolutionDifferentialTests`.
 *
 * Regenerate after a deliberate change, then rerun the Swift suite:
 * ```
 * scripts/agent-gradle.sh :rc-player-runtime:jvmTest \
 *   --tests '*RcValueResolutionDifferentialTest*' -Prc.valueResolutionDifferential.update=true
 * ```
 */
class RcValueResolutionDifferentialTest {
  @Test
  fun theCommittedFixtureIsWhatTheKotlinPlayerProduces() {
    val generatedFixture = fixture()
    val file =
      File(
        requireNotNull(System.getProperty(FIXTURE_PROPERTY)) {
          "$FIXTURE_PROPERTY is unset; run this through Gradle"
        },
      )
    val update =
      requireNotNull(System.getProperty(UPDATE_PROPERTY)) {
          "$UPDATE_PROPERTY is unset; run this through Gradle"
        }
        .toBooleanStrict()
    if (update) file.writeText(generatedFixture)
    if (!file.isFile) fail("$file is missing; see this class's KDoc")
    val committed = file.readText().replace("\r\n", "\n").lines()
    val generated = generatedFixture.lines()
    val firstDifferentLine =
      committed.indices.firstOrNull { committed[it] != generated.getOrNull(it) }
        ?: minOf(committed.size, generated.size).takeIf { committed.size != generated.size }
    if (firstDifferentLine != null) {
      fail(
        "${file.name} is stale; see this class's KDoc. First difference at line " +
          "${firstDifferentLine + 1}:\n" +
          "  committed: ${committed.getOrNull(firstDifferentLine)?.take(DIFF_PREVIEW_CHARS)}\n" +
          "  generated: ${generated.getOrNull(firstDifferentLine)?.take(DIFF_PREVIEW_CHARS)}",
      )
    }
  }

  /** The generator reaches every kind of operation and step, so a change cannot drop one. */
  @Test
  fun theGeneratedDocumentsCoverEveryKind() {
    val generatedKinds = generatedCases.flatMap { it.kinds }.toSet()
    val generatedStepKinds = generatedCases.flatMap { it.steps }.map { it.kind }.toSet()
    val generatedActionKinds = generatedCases.flatMap { it.actionKinds }.toSet()

    assertEquals(OperationKind.entries.toSet(), generatedKinds)
    assertEquals(StepKind.entries.toSet(), generatedStepKinds)
    assertEquals(ActionKind.entries.toSet(), generatedActionKinds)
  }

  /** What a generated operation is, for [theGeneratedDocumentsCoverEveryKind]. */
  private enum class OperationKind {
    FLOAT_CONSTANT,
    INTEGER_CONSTANT,
    FLOAT_EXPRESSION,
    INTEGER_EXPRESSION,
    ID_LOOKUP,
    DATA_MAP_LOOKUP,
    TEXT_MERGE,
    TEXT_LENGTH,
    TEXT_FROM_FLOAT,
    TEXT_SUBTEXT,
    TEXT_TRANSFORM,
    TEXT_LOOKUP,
    IMAGE_ATTRIBUTE,
    COLOR_EXPRESSION,
    COLOR_ATTRIBUTE,
  }

  /** What a generated click action writes. */
  private enum class ActionKind {
    INTEGER,
    FLOAT,
    INTEGER_EXPRESSION,
    FLOAT_EXPRESSION,
  }

  /** A kind of step and its fixture letter, which the Swift suite's `StepKind` reads. */
  private enum class StepKind(val letter: String) {
    FRAME("P"),
    SET_FLOAT_BY_ID("F"),
    SET_NAMED_FLOAT("N"),
    SET_NAMED_INTEGER("I"),
    CLICK("K"),
  }

  /** [argument] is a [FRAME_TIMES] index, a float's bits, an integer, or 0 for a click. */
  private data class Step(val kind: StepKind, val argument: Int, val targetId: Int = 0)

  /** The generated documents, built once for both tests. */
  private val generatedCases by lazy {
    (0 until DOCUMENTS).map { generate(SplitMix64(FIRST_SEED + it)) }
  }

  /** A seeded document, what it contains, and the steps the replay drives it with. */
  private class GeneratedCase(
    val seed: Long,
    val document: RcDocument,
    val kinds: Set<OperationKind>,
    val actionKinds: Set<ActionKind>,
    val steps: List<Step>,
  )

  private fun generate(random: SplitMix64): GeneratedCase {
    val operations = mutableListOf<RcOperation>()
    val kinds = mutableSetOf<OperationKind>()
    val floatExpressionIds = mutableSetOf<Int>()
    val integerExpressionIds = mutableSetOf<Int>()

    /** An id an operation reads: now and then the player's own. */
    fun readID(): Int =
      if (random.nextInt(SYSTEM_READ_ODDS) == 0) SYSTEM_IDS[random.nextInt(SYSTEM_IDS.size)]
      else NUMERIC_IDS[random.nextInt(NUMERIC_IDS.size)]

    /** An id an operation writes: rarely a system id, which the write then claims. */
    fun writeID(): Int =
      if (random.nextInt(SYSTEM_WRITE_ODDS) == 0) SYSTEM_IDS[random.nextInt(SYSTEM_IDS.size)]
      else NUMERIC_IDS[random.nextInt(NUMERIC_IDS.size)]

    fun quarters(limit: Int): Float = random.nextInt(-limit, limit + 1) / QUARTERS_PER_UNIT

    fun smallInteger(): Int = random.nextInt(-INTEGER_LIMIT, INTEGER_LIMIT + 1)

    fun floatOperand(): RcFloatWord =
      if (random.nextBoolean()) floatReference(readID())
      else RcFloatWord.literal(quarters(OPERAND_QUARTERS))

    operations += TEXT_IDS.zip(TEXTS) { textId, text -> RcTextData(textId, text) }
    operations += COLOR_IDS.zip(COLORS) { colorId, color -> RcColorConstant(colorId, color) }
    operations += RcIdList(ID_LIST, LOOKUP_IDS)
    operations += RcIdList(TEXT_LIST, TEXT_IDS)
    operations +=
      RcBitmapData(BITMAP, BITMAP_WIDTH, BITMAP_HEIGHT, 0, 0, ByteArray(BITMAP_PIXEL_BYTES))
    // Ids nothing else writes: Kotlin refuses a missing key or unset value; Swift keeps the output.
    operations += DATA_MAP_KEYS.zip(TEXTS) { keyId, key -> RcTextData(keyId, key) }
    operations += RcFloatConstant(DATA_MAP_FLOAT, RcFloatWord.literal(DATA_MAP_FLOAT_VALUE))
    operations += RcIntegerConstant(DATA_MAP_INTEGER, DATA_MAP_INTEGER_VALUE)
    operations +=
      RcIdMap(
        DATA_MAP,
        listOf(
          RcDataMapEntry(TEXTS[0], RcIdMap.TYPE_FLOAT, DATA_MAP_FLOAT),
          RcDataMapEntry(TEXTS[1], RcIdMap.TYPE_INT, DATA_MAP_INTEGER),
        ),
      )
    // Declared before any read: Kotlin reads an unset id as its NaN bits, Swift as 0.
    operations += NUMERIC_IDS.map { valueId ->
      if (random.nextBoolean()) RcFloatConstant(valueId, RcFloatWord.literal(quarters(QUARTERS)))
      else RcIntegerConstant(valueId, smallInteger())
    }
    repeat(random.nextInt(MIN_OPERATIONS, MAX_OPERATIONS + 1)) {
      val kind = OperationKind.entries[random.nextInt(OperationKind.entries.size)]
      val operation =
        when (kind) {
          OperationKind.FLOAT_CONSTANT ->
            RcFloatConstant(writeID(), RcFloatWord.literal(quarters(QUARTERS)))
          OperationKind.INTEGER_CONSTANT -> RcIntegerConstant(writeID(), smallInteger())
          OperationKind.FLOAT_EXPRESSION -> {
            // `a (b op)*`; a literal multiplier keeps a self-multiplying cycle finite.
            val words = mutableListOf(floatOperand())
            repeat(random.nextInt(MAX_OPERATORS + 1)) {
              val operator = FLOAT_OPERATORS[random.nextInt(FLOAT_OPERATORS.size)]
              words +=
                if (operator == RcFloatOperator.MUL) {
                  RcFloatWord.literal(MULTIPLIERS[random.nextInt(MULTIPLIERS.size)])
                } else {
                  floatOperand()
                }
              words += RcFloatExpressionEvaluator.operatorWord(operator)
            }
            // Kotlin's memo keys by output id, so a second float expression at one id never runs.
            val freeIDs = generateSequence(::writeID).take(FREE_ID_DRAWS)
            val outputId = freeIDs.firstOrNull { it !in floatExpressionIds }
            if (outputId == null) {
              RcFloatConstant(writeID(), RcFloatWord.literal(quarters(QUARTERS)))
            } else {
              floatExpressionIds += outputId
              RcFloatExpression(outputId, words, null)
            }
          }
          OperationKind.INTEGER_EXPRESSION -> {
            val expressionWords = mutableListOf<Int>()
            var mask = 0
            fun operand() {
              if (random.nextBoolean()) {
                mask = mask or (1 shl expressionWords.size)
                expressionWords += readID()
              } else {
                expressionWords += random.nextInt(-LITERAL_LIMIT, LITERAL_LIMIT + 1)
              }
            }
            operand()
            repeat(random.nextInt(MAX_OPERATORS + 1)) {
              operand()
              mask = mask or (1 shl expressionWords.size)
              expressionWords += INTEGER_OPERATORS[random.nextInt(INTEGER_OPERATORS.size)]
            }
            val outputId = writeID()
            integerExpressionIds += outputId
            RcIntegerExpression(outputId, mask, expressionWords)
          }
          OperationKind.ID_LOOKUP ->
            RcIdLookup(
              writeID(),
              ID_LIST,
              RcFloatWord.literal(random.nextInt(LOOKUP_IDS.size).toFloat()),
            )
          OperationKind.DATA_MAP_LOOKUP ->
            RcDataMapLookup(writeID(), DATA_MAP, DATA_MAP_KEYS[random.nextInt(DATA_MAP_KEYS.size)])
          OperationKind.TEXT_MERGE ->
            RcTextMerge(
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
            )
          OperationKind.TEXT_LENGTH ->
            RcTextLength(writeID(), TEXT_IDS[random.nextInt(TEXT_IDS.size)])
          OperationKind.TEXT_FROM_FLOAT ->
            RcTextFromFloat(
              outId = TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              value = floatReference(readID()),
              digitsBefore = TEXT_DIGITS_BEFORE_POINT,
              digitsAfter = TEXT_DIGITS_AFTER_POINT,
              flags = 0,
            )
          OperationKind.TEXT_SUBTEXT ->
            RcTextSubtext(
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              RcFloatWord.literal(random.nextInt(MAX_SUBTEXT_START + 1).toFloat()),
              RcFloatWord.literal(
                random.nextInt(TO_THE_END.toInt(), MAX_SUBTEXT_LENGTH + 1).toFloat(),
              ),
            )
          // The whole text: Kotlin refuses a range past a shorter text, where Swift clamps it.
          OperationKind.TEXT_TRANSFORM ->
            RcTextTransform(
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              RcFloatWord.literal(0f),
              RcFloatWord.literal(TO_THE_END),
              TEXT_TRANSFORMS[random.nextInt(TEXT_TRANSFORMS.size)],
            )
          OperationKind.TEXT_LOOKUP ->
            RcTextLookup(
              TEXT_IDS[random.nextInt(TEXT_IDS.size)],
              TEXT_LIST,
              RcFloatWord.literal(random.nextInt(TEXT_IDS.size).toFloat()),
            )
          OperationKind.IMAGE_ATTRIBUTE ->
            RcImageAttribute(
              writeID(),
              BITMAP,
              if (random.nextBoolean()) RcImageAttribute.IMAGE_WIDTH
              else RcImageAttribute.IMAGE_HEIGHT,
              emptyList(),
            )
          OperationKind.COLOR_EXPRESSION ->
            RcColorExpression(
              COLOR_IDS[random.nextInt(COLOR_IDS.size)],
              RcColorExpression.ID_ID_INTERPOLATE,
              COLOR_IDS[random.nextInt(COLOR_IDS.size)],
              COLOR_IDS[random.nextInt(COLOR_IDS.size)],
              RcFloatWord.literal(
                  random.nextInt(COLOR_FRACTION_STEPS + 1) / COLOR_FRACTION_STEPS.toFloat(),
                )
                .bits,
            )
          OperationKind.COLOR_ATTRIBUTE ->
            RcColorAttribute(
              writeID(),
              COLOR_IDS[random.nextInt(COLOR_IDS.size)],
              COLOR_ATTRIBUTES[random.nextInt(COLOR_ATTRIBUTES.size)],
            )
        }
      // What was emitted, not what was drawn: a float expression with no free id is a constant.
      kinds += if (operation is RcFloatConstant) OperationKind.FLOAT_CONSTANT else kind
      operations += operation
    }
    operations += RcNamedVariable(NAMED_FLOAT_ID, RcNamedVariable.FLOAT_TYPE, NAMED_FLOAT)
    operations += RcNamedVariable(NAMED_INTEGER_ID, RcNamedVariable.INT_TYPE, NAMED_INTEGER)

    val actions =
      List(random.nextInt(1, MAX_ACTIONS + 1)) {
        when (ActionKind.entries[random.nextInt(ActionKind.entries.size)]) {
          ActionKind.INTEGER -> RcValueIntegerChangeAction(writeID(), smallInteger())
          ActionKind.FLOAT ->
            RcValueFloatChangeAction(writeID(), RcFloatWord.literal(quarters(QUARTERS)))
          ActionKind.INTEGER_EXPRESSION ->
            integerExpressionIds.randomOrNull(random)?.let {
              RcValueIntegerExpressionChangeAction(writeID().toLong(), it.toLong())
            } ?: RcValueIntegerChangeAction(writeID(), smallInteger())
          ActionKind.FLOAT_EXPRESSION ->
            floatExpressionIds.randomOrNull(random)?.let {
              RcValueFloatExpressionChangeAction(writeID(), it)
            } ?: RcValueFloatChangeAction(writeID(), RcFloatWord.literal(quarters(QUARTERS)))
        }
      }
    val document =
      RcDocument(
        RcHeader(
          DOCUMENT_VERSION,
          legacyWidth = DOCUMENT_SIDE,
          legacyHeight = DOCUMENT_SIDE,
          modern = false,
        ),
        buildList {
          addAll(operations)
          addAll(listOf(RcRootLayout(ROOT_COMPONENT), RcLayoutContent(ROOT_CONTENT_COMPONENT)))
          addAll(listOf(clickBox(), RcClickModifier))
          addAll(actions)
          addAll(listOf(CONTAINER_END, RcLayoutContent(BOX_CONTENT_COMPONENT)))
          addAll(listOf(CONTAINER_END, CONTAINER_END))
          addAll(listOf(CONTAINER_END, CONTAINER_END))
        },
      )
    val steps = buildList {
      add(Step(StepKind.FRAME, 0))
      repeat(random.nextInt(MIN_STEPS, MAX_STEPS + 1)) {
        val kind = StepKind.entries[random.nextInt(StepKind.entries.size)]
        add(
          when (kind) {
            StepKind.FRAME -> Step(kind, random.nextInt(FRAME_TIMES.size))
            StepKind.SET_FLOAT_BY_ID -> Step(kind, quarters(QUARTERS).toRawBits(), writeID())
            StepKind.SET_NAMED_FLOAT -> Step(kind, quarters(QUARTERS).toRawBits())
            StepKind.SET_NAMED_INTEGER -> Step(kind, smallInteger())
            StepKind.CLICK -> Step(kind, 0)
          },
        )
      }
    }
    val actionKinds =
      actions.mapTo(mutableSetOf()) { action ->
        when (action) {
          is RcValueIntegerChangeAction -> ActionKind.INTEGER
          is RcValueFloatChangeAction -> ActionKind.FLOAT
          is RcValueIntegerExpressionChangeAction -> ActionKind.INTEGER_EXPRESSION
          else -> ActionKind.FLOAT_EXPRESSION
        }
      }
    return GeneratedCase(random.seed, document, kinds, actionKinds, steps)
  }

  /** The box whose click modifier holds the generated actions. */
  private fun clickBox() =
    RcBoxLayout(
      CLICK_COMPONENT,
      animationId = NO_ANIMATION,
      horizontalPositioning = BOX_START,
      verticalPositioning = BOX_START,
    )

  /** The document's state after each step, as the Kotlin player gets there: one entry per slot. */
  private fun play(generatedCase: GeneratedCase, bytes: ByteArray): List<List<String>> {
    val document = RcDocumentCodec.decode(bytes)
    val state = RcPlayerState(document, timeSource = UtcTime)
    val linkedDocument = RcDocumentLinker.link(document)
    val clicks = buildList {
      fun visit(node: RcLayoutNode) {
        if (node.componentId == CLICK_COMPONENT) addAll(node.modifiers.clicks)
        when (node) {
          is RcLayoutNode.Root -> node.children.forEach(::visit)
          is RcLayoutNode.Content -> node.children.forEach(::visit)
          is RcLayoutNode.Box -> node.content?.let(::visit)
          else -> Unit
        }
      }
      visit(requireNotNull(RcLayoutTree.build(linkedDocument)))
    }
    return generatedCase.steps.map { step ->
      when (step.kind) {
        StepKind.FRAME -> {
          val time = FRAME_TIMES[step.argument]
          state.beginFrame(time, EPOCH_MILLIS + (time * MILLIS_PER_SECOND).toLong())
          state.applyLayoutContentStateOperations(linkedDocument.operations)
        }
        // A gesture's write by id (Swift `setFloat(_:forID:)`), which a pin stops as `loadFloat`.
        StepKind.SET_FLOAT_BY_ID ->
          state.updateFloat(id = step.targetId, value = Float.fromBits(step.argument))
        StepKind.SET_NAMED_FLOAT ->
          state.setNamedValue(NAMED_FLOAT, RcNamedValue.FloatValue(Float.fromBits(step.argument)))
        StepKind.SET_NAMED_INTEGER ->
          state.setNamedValue(NAMED_INTEGER, RcNamedValue.Integer(step.argument))
        StepKind.CLICK -> clicks.forEach(state::executeClick)
      }
      observe(state)
    }
  }

  /**
   * Each observed id as `integer/floatBits`, each text and colour, as JSON values. The integer is
   * the stored one, since `integer()` answers some unwritten ids with the id itself.
   */
  private fun observe(state: RcPlayerState): List<String> {
    val numbers = OBSERVED_IDS.map { valueId ->
      val integer = state.storedInteger(valueId)?.toString() ?: "-"
      val floatBits = state.float(valueId)?.toRawBits()?.toUInt()?.toString(HEX_RADIX) ?: "-"
      jsonString("$integer/$floatBits")
    }
    val texts = TEXT_IDS.map { textId -> state.text(textId)?.let(::jsonString) ?: "null" }
    val colors = COLOR_IDS.map { colorId ->
      jsonString(state.storedColor(colorId)?.toUInt()?.toString(HEX_RADIX) ?: "-")
    }
    return numbers + texts + colors
  }

  private fun fixture(): String = buildString {
    appendLine("{")
    appendLine("  \"format\": $FIXTURE_FORMAT,")
    appendLine("  \"epochMillis\": $EPOCH_MILLIS,")
    appendLine("  \"frameTimes\": [${FRAME_TIMES.joinToString(", ")}],")
    appendLine("  \"observedIds\": [${OBSERVED_IDS.joinToString(", ")}],")
    // Sorted, so the fixture does not follow the set's declaration order.
    appendLine("  \"systemIds\": [${RcSystemVariables.ALL.sorted().joinToString(", ")}],")
    appendLine("  \"documents\": $DOCUMENTS,")
    appendLine("  \"textIds\": [${TEXT_IDS.joinToString(", ")}],")
    appendLine("  \"colorIds\": [${COLOR_IDS.joinToString(", ")}],")
    appendLine("  \"clickComponent\": $CLICK_COMPONENT,")
    appendLine("  \"namedFloat\": ${jsonString(NAMED_FLOAT)},")
    appendLine("  \"namedInteger\": ${jsonString(NAMED_INTEGER)},")
    appendLine("  \"cases\": [")
    appendLine(
      generatedCases.joinToString(",\n") { generatedCase ->
        val bytes = RcDocumentCodec.encode(generatedCase.document)
        // Later steps list only changed slots, so the fixture stays a reviewable size.
        var previous: List<String>? = null
        val steps =
          generatedCase.steps.zip(play(generatedCase, bytes)).joinToString(",\n") { (step, observed)
            ->
            val changes =
              observed.indices
                .filter { previous?.get(it) != observed[it] }
                .joinToString(", ") { "[$it, ${observed[it]}]" }
            previous = observed
            "        [${jsonString(step.kind.letter)}, ${step.argument}, ${step.targetId}, [$changes]]"
          }
        "    {\"seed\": ${generatedCase.seed}, " +
          "\"document\": ${jsonString(Base64.getEncoder().encodeToString(bytes))},\n" +
          "      \"steps\": [\n$steps\n      ]}"
      },
    )
    appendLine("  ]")
    appendLine("}")
  }

  private fun jsonString(text: String): String = buildString {
    append('"')
    text.forEach { character ->
      when (character) {
        '"' -> append("\\\"")
        '\\' -> append("\\\\")
        in '\u0000'..'\u001f' -> append("\\u%04x".format(character.code))
        else -> append(character)
      }
    }
    append('"')
  }

  /** UTC, so the calendar fields are the ones the Swift replay's offset-0 wall clock reads. */
  private object UtcTime : RcTimeSource {
    override fun currentTimeMillis(): Long = EPOCH_MILLIS

    override fun snapshot(epochMillis: Long): RcTimeSnapshot {
      val local = Instant.ofEpochMilli(epochMillis).atOffset(ZoneOffset.UTC)
      return RcTimeSnapshot(
        epochMillis = epochMillis,
        year = local.year,
        month = local.monthValue,
        dayOfMonth = local.dayOfMonth,
        dayOfYear = local.dayOfYear,
        hour = local.hour,
        minute = local.minute,
        second = local.second,
        isoDayOfWeek = local.dayOfWeek.value,
        offsetSeconds = 0,
      )
    }
  }

  /**
   * SplitMix64 (Steele, Lea and Flood, 2014, "Fast splittable pseudorandom number generators"), so
   * a Kotlin upgrade cannot change the documents. The constants are the paper's.
   */
  private class SplitMix64(val seed: Long) {
    private var state = seed

    private fun next(): Long {
      state += GOLDEN_GAMMA
      var z = state
      z = (z xor (z ushr FIRST_SHIFT)) * FIRST_MULTIPLIER
      z = (z xor (z ushr SECOND_SHIFT)) * SECOND_MULTIPLIER
      return z xor (z ushr FINAL_SHIFT)
    }

    /** Uniform in `0 until bound`, by rejection. */
    fun nextInt(bound: Int): Int {
      require(bound > 0)

      val limit = Long.MAX_VALUE - Long.MAX_VALUE % bound
      while (true) {
        val candidate = next() ushr 1
        if (candidate < limit) return (candidate % bound).toInt()
      }
    }

    fun nextInt(from: Int, until: Int): Int = from + nextInt(until - from)

    fun nextBoolean(): Boolean = nextInt(2) == 1

    private companion object {
      const val GOLDEN_GAMMA = -0x61c8864680b583ebL
      const val FIRST_MULTIPLIER = -0x40a7b892e31b1a47L
      const val SECOND_MULTIPLIER = -0x6b2fb644ecceee15L
      const val FIRST_SHIFT = 30
      const val SECOND_SHIFT = 27
      const val FINAL_SHIFT = 31
    }
  }

  /** One element, chosen by [random]; insertion order, so a seed always picks the same one. */
  private fun <T> Set<T>.randomOrNull(random: SplitMix64): T? =
    if (isEmpty()) null else elementAt(random.nextInt(size))

  private companion object {
    const val FIXTURE_PROPERTY = "rc.valueResolutionDifferential.fixture"
    const val UPDATE_PROPERTY = "rc.valueResolutionDifferential.update"
    const val FIXTURE_FORMAT = 2
    const val DOCUMENTS = 300
    const val FIRST_SEED = 9_600L
    const val DIFF_PREVIEW_CHARS = 200
    const val HEX_RADIX = 16
    const val MILLIS_PER_SECOND = 1000

    /** The Swift suite's `KotlinReference.epochMillis` names the same instant. */
    const val EPOCH_MILLIS = RcSystemVariableTest.EPOCH_MILLIS
    val FRAME_TIMES = listOf(0f, 0.25f, 0.5f, 1f, 2f)

    /** The ids the generated operations write and read, so they collide often. */
    val NUMERIC_IDS = (60..71).toList()

    /** The player's ids an operation reads, or (rarely) writes, which claims one. */
    val SYSTEM_IDS =
      listOf(
        RcSystemVariables.CONTINUOUS_SEC,
        RcSystemVariables.TIME_IN_SEC,
        RcSystemVariables.TIME_IN_MIN,
        RcSystemVariables.DENSITY,
        RcSystemVariables.ANIMATION_TIME,
        RcSystemVariables.EPOCH_SECOND,
        RcSystemVariables.YEAR,
      )
    val OBSERVED_IDS = NUMERIC_IDS + SYSTEM_IDS

    /** One read in this many, and one write in that many, targets a system id. */
    const val SYSTEM_READ_ODDS = 8
    const val SYSTEM_WRITE_ODDS = 16
    val TEXT_IDS = listOf(200, 201, 202, 203)
    val TEXTS = listOf("a", "bc", "", "def")
    val COLOR_IDS = listOf(300, 301, 302)
    const val OPAQUE_BLACK = 0xff000000.toInt()
    const val OPAQUE_WHITE = 0xffffffff.toInt()
    const val HALF_ALPHA_BLUE_GREY = 0x80336699.toInt()
    val COLORS = listOf(OPAQUE_BLACK, OPAQUE_WHITE, HALF_ALPHA_BLUE_GREY)
    const val ID_LIST = 400
    /** Two generated ids and one below them that nothing writes. */
    val LOOKUP_IDS = listOf(61, 62, 7)
    const val TEXT_LIST = 420
    const val BITMAP = 430
    const val BITMAP_WIDTH = 8
    const val BITMAP_HEIGHT = 4

    /** The encoded bitmap's payload; its pixels are never read, only its declared size. */
    const val BITMAP_PIXEL_BYTES = 4

    /** `RcTextTransform` operations: lower, upper, trim, capitalise words, first. */
    val TEXT_TRANSFORMS = (1..5).toList()
    const val DATA_MAP = 410
    val DATA_MAP_KEYS = listOf(210, 211)
    const val DATA_MAP_FLOAT = 80
    const val DATA_MAP_INTEGER = 81
    const val DATA_MAP_FLOAT_VALUE = 2.75f
    const val DATA_MAP_INTEGER_VALUE = 7
    const val NAMED_FLOAT_ID = 64
    const val NAMED_INTEGER_ID = 65
    const val NAMED_FLOAT = "f"
    const val NAMED_INTEGER = "i"
    val DOCUMENT_VERSION = RcVersion(1, 1, 0)
    const val DOCUMENT_SIDE = 100
    const val ROOT_COMPONENT = 1
    const val ROOT_CONTENT_COMPONENT = 2
    const val CLICK_COMPONENT = 3
    const val BOX_CONTENT_COMPONENT = 4

    /** AndroidX `Component` animation id for none, and `BoxLayout.START`. */
    const val NO_ANIMATION = -1
    const val BOX_START = 1
    val CONTAINER_END = RcNoArg(RcOpcodes.CONTAINER_END)

    val FLOAT_OPERATORS =
      listOf(
        RcFloatOperator.ADD,
        RcFloatOperator.SUB,
        RcFloatOperator.MUL,
        RcFloatOperator.MIN,
        RcFloatOperator.MAX,
      )

    /** A product's second operand, so a value that multiplies itself each frame stays finite. */
    val MULTIPLIERS = listOf(-1f, 0.5f, 2f)

    /** The range of an integer constant and of an action's integer value. */
    const val INTEGER_LIMIT = 20

    /** The range of an integer expression's literal operand. */
    const val LITERAL_LIMIT = 10

    /** How many ids a float expression draws for one no other float expression writes. */
    const val FREE_ID_DRAWS = 8

    /** Operations, operators per expression, actions and steps a document gets. */
    const val MIN_OPERATIONS = 6
    const val MAX_OPERATIONS = 17
    const val MAX_OPERATORS = 2
    const val MAX_ACTIONS = 3
    const val MIN_STEPS = 4
    const val MAX_STEPS = 9

    /** A text length or end of -1 runs to the end of the text. */
    const val TO_THE_END = -1f
    const val MAX_SUBTEXT_START = 2
    const val MAX_SUBTEXT_LENGTH = 2
    const val TEXT_DIGITS_BEFORE_POINT = 3
    const val TEXT_DIGITS_AFTER_POINT = 2

    /** A colour interpolation's fraction is a multiple of 1 / this. */
    const val COLOR_FRACTION_STEPS = 4

    /** Float constants and writes are quarters, at most this many from zero. */
    const val QUARTERS_PER_UNIT = 4f
    const val QUARTERS = 32
    const val OPERAND_QUARTERS = 16
    val COLOR_ATTRIBUTES =
      listOf(
        RcColorAttribute.COLOR_HUE,
        RcColorAttribute.COLOR_SATURATION,
        RcColorAttribute.COLOR_BRIGHTNESS,
        RcColorAttribute.COLOR_RED,
        RcColorAttribute.COLOR_GREEN,
        RcColorAttribute.COLOR_BLUE,
        RcColorAttribute.COLOR_ALPHA,
      )
    val INTEGER_OPERATORS =
      listOf(
        RcIntegerExpression.ADD,
        RcIntegerExpression.SUB,
        RcIntegerExpression.DIV,
        RcIntegerExpression.MOD,
        RcIntegerExpression.MIN,
        RcIntegerExpression.MAX,
      )
  }
}
