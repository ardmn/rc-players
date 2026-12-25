package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcPathExpression
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.referencesContinuousSystemVariable
import ee.schimke.composeai.rcplayer.protocol.referencesMovingSystemVariable
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The ids the player owes a document — AndroidX's `TimeVariables`, in this player's terms.
 *
 * The regression these guard is silent by construction: an unloaded id resolves to its own raw
 * `NaN` bits rather than throwing, so a document that reads one still renders, just without the
 * geometry derived from it. `remote-m3`'s indeterminate circular progress indicator came out as a
 * completely empty frame that way (#4264) — track and arc alike — while every other player animated
 * it. So these assert the *values*, not merely that something was loaded.
 */
val RcSystemVariableTest by testSuite {
  test("every time variable AndroidX publishes is loaded at the top of a frame") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    // `minute * 60 + second` plus the sub-second remainder, which is what makes this one usable as
    // an animation clock at all: the whole-second sibling below steps once a second.
    assertEquals(1845.25f, state.system(RcSystemVariables.CONTINUOUS_SEC))
    assertEquals(1845f, state.system(RcSystemVariables.TIME_IN_SEC))
    assertEquals(990f, state.system(RcSystemVariables.TIME_IN_MIN))
    assertEquals(16f, state.system(RcSystemVariables.TIME_IN_HR))
    assertEquals(8f, state.system(RcSystemVariables.CALENDAR_MONTH))
    assertEquals(7200f, state.system(RcSystemVariables.OFFSET_TO_UTC))
    assertEquals(3f, state.system(RcSystemVariables.WEEK_DAY))
    assertEquals(19f, state.system(RcSystemVariables.DAY_OF_MONTH))
    assertEquals(231f, state.system(RcSystemVariables.DAY_OF_YEAR))
    assertEquals(2026f, state.system(RcSystemVariables.YEAR))
    assertEquals(EPOCH_MILLIS / 1000, state.integer(RcSystemVariables.EPOCH_SECOND)?.toLong())
  }

  test("the animation clock follows the frame time and reports no delta on the first frame") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)

    state.beginFrame(timeSeconds = 0.5f, epochMillis = EPOCH_MILLIS)
    assertEquals(0.5f, state.system(RcSystemVariables.ANIMATION_TIME))
    // Constructing the state already ran one frame at t=0, so this frame has a predecessor.
    assertEquals(0.5f, state.system(RcSystemVariables.ANIMATION_DELTA_TIME))

    state.beginFrame(timeSeconds = 0.75f, epochMillis = EPOCH_MILLIS)
    assertEquals(0.75f, state.system(RcSystemVariables.ANIMATION_TIME))
    assertEquals(0.25f, state.system(RcSystemVariables.ANIMATION_DELTA_TIME))
  }

  test("an expression over the continuous clock evaluates to a number and moves between frames") {
    // `CONTINUOUS_SEC * 2` — the shape `remote-m3`'s indeterminate progress sweep is built from.
    val expression =
      RcFloatExpression(
        id = 100,
        expression =
          listOf(
            RcFloatWord(NAN_REFERENCE or RcSystemVariables.CONTINUOUS_SEC),
            RcFloatWord.literal(2f),
            RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3),
          ),
        animation = null,
      )
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(expression)),
        timeSource = clock,
      )

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    state.applyFloatExpression(expression)
    val first = state.resolve(RcFloatWord(NAN_REFERENCE or 100))
    assertEquals(1845.25f * 2f, first)

    state.beginFrame(timeSeconds = 1f, epochMillis = EPOCH_MILLIS + 500)
    state.applyFloatExpression(expression)
    assertTrue(
      state.resolve(RcFloatWord(NAN_REFERENCE or 100)) != first,
      "the expression did not move when the clock did",
    )
  }

  test("a documents own declaration outranks the system variable at the same id") {
    // No conforming writer reaches here — `RemoteComposeState.START_ID` is 42 and everything below
    // belongs to `RemoteContext` — but a hand-built document can, and its own constant standing is
    // less surprising than the clock silently replacing it.
    val constant = RcFloatConstant(RcSystemVariables.WEEK_DAY, RcFloatWord.literal(20f))
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(constant)),
        timeSource = clock,
      )

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    assertEquals(20f, state.system(RcSystemVariables.WEEK_DAY))
    // Every id it did *not* claim is still the player's to supply.
    assertEquals(1845.25f, state.system(RcSystemVariables.CONTINUOUS_SEC))
  }

  test("naming a system variable does not claim it") {
    // AndroidX's `NamedVariable` registers a name against an id and writes no value, so naming the
    // calendar fields — how `clock_digital_calendar` exposes them to its host — must leave the
    // player loading them. Counting the name as a claim drew every named field as 0.
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcNamedVariable(RcSystemVariables.YEAR, RcNamedVariable.FLOAT_TYPE, "cal_year"),
            RcNamedVariable(RcSystemVariables.DAY_OF_MONTH, RcNamedVariable.FLOAT_TYPE, "cal_day"),
          ),
        ),
        timeSource = clock,
      )

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    assertEquals(2026f, state.system(RcSystemVariables.YEAR))
    assertEquals(19f, state.system(RcSystemVariables.DAY_OF_MONTH))
    assertEquals(RcSystemVariables.YEAR, state.namedVariable("cal_year")?.id)
  }

  test("a host override of a named system variable holds until cleared") {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcNamedVariable(RcSystemVariables.YEAR, RcNamedVariable.FLOAT_TYPE, "cal_year")),
      )
    val state =
      RcPlayerState(
        document,
        mapOf("cal_year" to RcNamedValue.FloatValue(1999f)),
        timeSource = clock,
      )

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertEquals(1999f, state.system(RcSystemVariables.YEAR))

    state.clearNamedValue("cal_year")
    state.beginFrame(timeSeconds = 1f, epochMillis = EPOCH_MILLIS)
    assertEquals(2026f, state.system(RcSystemVariables.YEAR))
  }

  test("a host write to a system id claims it for good") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)

    state.setFloat(RcSystemVariables.OFFSET_TO_UTC, 2f)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    // The write survives the next frame rather than being silently replaced by the zone offset.
    assertEquals(2f, state.system(RcSystemVariables.OFFSET_TO_UTC))
    assertEquals(1845.25f, state.system(RcSystemVariables.CONTINUOUS_SEC))
  }

  test("a document that reads only whole seconds does not need every frame") {
    fun documentReading(id: Int) =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcFloatExpression(100, listOf(RcFloatWord(NAN_REFERENCE or id)), null)),
      )

    // A digital clock moves, but only once a second.
    val seconds = documentReading(RcSystemVariables.TIME_IN_SEC)
    assertTrue(seconds.referencesMovingSystemVariable())
    assertFalse(seconds.referencesContinuousSystemVariable())
    assertFalse(
      documentReading(RcSystemVariables.EPOCH_SECOND).referencesContinuousSystemVariable(),
    )
    // A sweep over continuous seconds needs every frame.
    assertTrue(
      documentReading(RcSystemVariables.CONTINUOUS_SEC).referencesContinuousSystemVariable(),
    )
  }

  test("only whole seconds ask for a tick each second") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    // Minutes, hours and the calendar change at most once a minute.
    for (id in
      listOf(
        RcSystemVariables.TIME_IN_MIN,
        RcSystemVariables.TIME_IN_HR,
        RcSystemVariables.DAY_OF_MONTH,
        RcSystemVariables.OFFSET_TO_UTC,
      )) {
      state.forgetRecentClockReads()
      state.system(id)
      assertTrue(state.readClockRecently, "id $id")
      assertFalse(state.readSecondsClockRecently, "id $id")
    }
    // Whole seconds change every second.
    for (id in listOf(RcSystemVariables.TIME_IN_SEC, RcSystemVariables.EPOCH_SECOND)) {
      state.forgetRecentClockReads()
      state.system(id)
      assertTrue(state.readSecondsClockRecently, "id $id")
    }
  }

  test("a clock is read when the document reads it") {
    // Loading the clock at the top of a frame is not reading it.
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertFalse(state.readsClock)
    assertFalse(state.readsContinuousClock)

    // A date that has to turn over at midnight, read in any field: once a second, not every frame.
    state.system(RcSystemVariables.DAY_OF_MONTH)
    assertTrue(state.readsClock)
    assertFalse(state.readsContinuousClock)

    // A sweep over continuous seconds needs every frame.
    state.system(RcSystemVariables.CONTINUOUS_SEC)
    assertTrue(state.readsContinuousClock)
  }

  test("a clock an expression reads is read when the expression is used") {
    // A "live" badge's pulse over the clock, which the player evaluates each composition whether
    // or not the badge is shown. Only reading its value asks for frames.
    val pulse =
      RcFloatExpression(
        PULSE,
        listOf(RcFloatWord(0x7fc00000 or RcSystemVariables.CONTINUOUS_SEC)),
        animation = null,
      )
    val scaled =
      RcFloatExpression(
        SCALED,
        listOf(RcFloatWord(0x7fc00000 or PULSE)),
        animation = null,
      )
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(pulse, scaled)),
        timeSource = clock,
      )
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    state.applyFloatExpression(pulse)
    state.applyFloatExpression(scaled)
    assertFalse(state.readsContinuousClock, "evaluating an expression used it")

    // Through another expression too: what the outer one computes from carries the clock.
    state.resolve(RcFloatWord(0x7fc00000 or SCALED))
    assertTrue(state.readsContinuousClock)
  }

  test("a clock an expression reads is read when its value is read as an integer") {
    // A component's visibility reads its id as an integer.
    val pulse =
      RcFloatExpression(
        PULSE,
        listOf(RcFloatWord(0x7fc00000 or RcSystemVariables.CONTINUOUS_SEC)),
        animation = null,
      )
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(pulse)), timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    state.applyFloatExpression(pulse)
    assertFalse(state.readsContinuousClock)
    state.integer(PULSE)
    assertTrue(state.readsContinuousClock)
  }

  test("a paths commands are not reads") {
    // AndroidX marks path commands with NaN-boxed words: MOVE is 10 and LINE 11, the ids of
    // OFFSET_TO_UTC and WEEK_DAY, and CUBIC is 14, the touch position's Y. An icon is not a clock.
    fun command(id: Int) = RcFloatWord(PATH_COMMAND or id)
    val point = RcFloatWord.literal(4f)
    val path =
      RcPathData(
        300,
        listOf(
          command(RcPathCommands.MOVE),
          point,
          point,
          command(RcPathCommands.CUBIC),
          point,
          point,
          point,
          point,
          point,
          point,
          point,
          point,
          command(RcPathCommands.CLOSE),
        ),
      )
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(path)), timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertEquals(path, state.path(300))
    assertFalse(state.readsClock)
    assertFalse(state.publishTouchPosition(1f, 2f), "an icon repainted on every pointer move")
  }

  test("a document that reads the pointer repaints when it moves") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertFalse(state.publishTouchPosition(1f, 2f))
    state.system(RcTouchExpressionRuntime.ID_TOUCH_POS_X)
    assertTrue(state.publishTouchPosition(3f, 4f))
  }

  test("a claimed system id is not a clock") {
    // A document that declares its own value at a reserved id reads its own value, not the clock.
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcFloatConstant(RcSystemVariables.TIME_IN_SEC, RcFloatWord.literal(7f))),
        ),
        timeSource = clock,
      )
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertEquals(7f, state.system(RcSystemVariables.TIME_IN_SEC))
    assertFalse(state.readsClock)
  }

  test("an unset id below forty two is its own value") {
    // Creation code writes some enum constants as bare ids. 40 is below 42 and nothing writes it.
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()))
    assertEquals(40, state.integer(40))
    // Id 1 is also the continuous-seconds clock, but a float one: loading the clock must not make
    // `Visibility.VISIBLE` read as the seconds into the hour.
    state.beginFrame(0f, epochMillis = 1_787_157_045_000L)
    assertEquals(1, state.integer(RcSystemVariables.CONTINUOUS_SEC))
    assertEquals(null, state.integer(142))
  }

  /**
   * An integer expression that marks a clock id as a variable reads the clock, truncated, as
   * AndroidX `RemoteComposeState.updateFloat` mirrors it into the integers and the embedded player
   * resolves it (androidx/androidx@c73c596e9). It resolved 0 here.
   */
  test("an integer expression over the clock reads it truncated") {
    // `TIME_IN_SEC % 60`: the seconds digit of a digital clock.
    val expression =
      RcIntegerExpression(
        outId = 150,
        mask = 0b101,
        values = listOf(RcSystemVariables.TIME_IN_SEC, 60, RcIntegerExpression.MOD),
      )
    val document = RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(expression))
    val state = RcPlayerState(document, timeSource = clock)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    state.applyIntegerExpression(expression)
    assertEquals(45, state.integer(150))
    assertTrue(state.readsClock)
    assertFalse(state.readsContinuousClock)

    // ...and a document that reads the clock that way asks for its once-a-second refresh.
    assertTrue(document.referencesMovingSystemVariable())
    assertFalse(document.referencesContinuousSystemVariable())
    // An unmarked word is a literal, however small.
    val literal =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcIntegerExpression(150, 0b100, listOf(2, 60, RcIntegerExpression.MOD))),
      )
    assertFalse(literal.referencesMovingSystemVariable())
  }

  test("a draw id with the dereference bit is read through an integer") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(RcIntegerConstant(150, 77))))
    assertEquals(77, state.drawId(0x40000000 or 150))
    // Without the bit it is the id itself, masked to 16 bits.
    assertEquals(150, state.drawId(150))
  }

  test("a document that reads a moving clock asks for continuous frames") {
    fun documentReading(id: Int) =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcFloatExpression(100, listOf(RcFloatWord(NAN_REFERENCE or id)), null)),
      )

    assertTrue(documentReading(RcSystemVariables.CONTINUOUS_SEC).referencesMovingSystemVariable())
    assertTrue(documentReading(RcSystemVariables.ANIMATION_TIME).referencesMovingSystemVariable())
    // The date fields settle for a whole day; spinning a frame loop for them would buy nothing.
    assertFalse(documentReading(RcSystemVariables.DAY_OF_MONTH).referencesMovingSystemVariable())
    // A document id, not a system one.
    assertFalse(documentReading(142).referencesMovingSystemVariable())

    val path =
      RcPathExpression(
        id = 100,
        flags = 0,
        min = RcFloatWord.literal(0f),
        max = RcFloatWord.literal(1f),
        count = RcFloatWord.literal(8f),
        expressionX = listOf(RcFloatWord(NAN_REFERENCE or RcSystemVariables.CONTINUOUS_SEC)),
        expressionY = listOf(RcFloatWord.literal(0f)),
      )
    assertTrue(
      RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(path)).referencesMovingSystemVariable(),
    )
  }

  test("a particle system that reads the clock asks for frames it cannot request itself") {
    // The deadlock this covers is specific to `ParticlesCompare`. `RcParticleRuntime.forEach` asks
    // for the next frame while any particle is unfrozen, so a loop keeps itself alive whatever the
    // scan says. `compare` asks only when a comparison MATCHED — deliberately, because the
    // reference guards its own `needsRepaint()` the same way — so a standalone comparison whose
    // condition reads the clock starts false, requests nothing, and can never become true. Without
    // this the document is animated in the AndroidX player and frozen on its first pose here.
    val clock = RcFloatWord(NAN_REFERENCE or RcSystemVariables.CONTINUOUS_SEC)
    val still = RcFloatWord.literal(0f)
    // `resolvedIndex` reads a negative bound as "the whole system": 0 for the minimum, the particle
    // count for the maximum. Every case below that is not ABOUT the index range says so with this,
    // because `still` as a maximum would select nothing and decide the answer on its own.
    val all = RcFloatWord.literal(-1f)
    fun document(vararg operations: RcOperation) =
      RcDocument(RcHeader(RcVersion(1, 0, 0)), operations.toList())

    assertTrue(
      document(RcParticleCompare(1, 0, all, all, listOf(clock), listOf(listOf(still)), emptyList()))
        .referencesMovingSystemVariable(),
      "a comparison CONDITION over the clock",
    )
    // A RESULT equation is not scheduled: `compare` evaluates one only on a match, and a match
    // already ends in `requestNextFrame()`. A clock the condition never selects animates nothing,
    // and answering true would repaint for the life of the document.
    assertFalse(
      document(RcParticleCompare(1, 0, all, all, listOf(still), listOf(listOf(clock)), emptyList()))
        .referencesMovingSystemVariable(),
      "a comparison RESULT over the clock",
    )
    // Neither is a LOOP, whichever of its equations reads the clock: `forEach` ends with
    // `if (hasActiveParticles) requestNextFrame()`, so it keeps its own frames coming while any
    // particle is unfrozen. Scheduling it here would be redundant while that holds and wrong once
    // it stops — a system whose particles have all frozen at `maxLifetimeFrames`, or one with no
    // particles at all, would repaint forever.
    assertFalse(
      document(RcParticleLoop(1, listOf(clock), listOf(listOf(still))))
        .referencesMovingSystemVariable(),
      "a restart equation over the clock",
    )
    assertFalse(
      document(RcParticleLoop(1, listOf(still), listOf(listOf(clock))))
        .referencesMovingSystemVariable(),
      "an update equation over the clock",
    )
    // The index range is resolved per paint as well, so a bound over the clock deadlocks the same
    // way a condition does.
    assertTrue(
      document(
          RcParticleCompare(1, 0, clock, all, listOf(still), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a minimumIndex over the clock",
    )
    assertTrue(
      document(
          RcParticleCompare(1, 0, still, clock, listOf(still), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a maximumIndex over the clock",
    )

    // A DEFINE that seeds from the clock does NOT ask for frames. Its equations run when the system
    // is defined and on restart, and restart happens only inside `forEach`, which keeps its own
    // frames coming. Answering true here would spin the frame loop forever for a document that
    // seeds once and then stands still.
    assertFalse(
      document(RcParticleDefine(1, 4, listOf(7), listOf(listOf(clock))))
        .referencesMovingSystemVariable(),
      "an initialization equation over the clock, with no loop to restart it",
    )

    // A particle VARIABLE whose id collides with a clock's shadows it inside the condition:
    // `evaluate` resolves `system.variableIds` before the global store, so this reads the particle,
    // not the clock. The bounds are not shadowed, because `resolvedIndex` resolves them directly.
    assertFalse(
      document(
          RcParticleDefine(
            1,
            4,
            listOf(RcSystemVariables.CONTINUOUS_SEC),
            listOf(listOf(still)),
          ),
          RcParticleCompare(1, 0, all, all, listOf(clock), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a condition over a particle variable that shadows the clock's id",
    )
    assertTrue(
      document(
          RcParticleDefine(
            1,
            4,
            listOf(RcSystemVariables.CONTINUOUS_SEC),
            listOf(listOf(still)),
          ),
          RcParticleCompare(1, 0, still, clock, listOf(still), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a maximumIndex over the clock is not shadowed by a particle variable of that id",
    )

    // A document that declares its OWN value at a clock's id claims it: `loadSystem` writes a
    // system
    // value only `if (id !in claimedSystemIds)`, so the clock stops refreshing and the word is
    // static however much it reads like a clock.
    assertFalse(
      document(
          RcFloatConstant(RcSystemVariables.CONTINUOUS_SEC, RcFloatWord.literal(3f)),
          RcParticleDefine(1, 4, listOf(7), listOf(listOf(still))),
          RcParticleCompare(1, 0, all, all, listOf(clock), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a condition over a clock id the document has claimed",
    )
    assertFalse(
      document(
          RcFloatConstant(RcSystemVariables.CONTINUOUS_SEC, RcFloatWord.literal(3f)),
          RcFloatExpression(100, listOf(clock), null),
        )
        .referencesMovingSystemVariable(),
      "a float expression over a clock id the document has claimed",
    )

    // …but only while that word is a LIVE clock. A claimed id holds whatever the document set,
    // which can be negative — and `resolvedIndex` reads a negative bound as 0 for the minimum and
    // the whole system for the maximum, so identical bounds then select EVERY particle. Withholding
    // frames here would strand a condition that really can deadlock.
    assertTrue(
      document(
          RcFloatConstant(RcSystemVariables.CONTINUOUS_SEC, RcFloatWord.literal(-1f)),
          RcParticleDefine(1, 4, listOf(7), listOf(listOf(still))),
          RcParticleCompare(
            1,
            0,
            clock,
            clock,
            listOf(RcFloatWord(NAN_REFERENCE or RcSystemVariables.ANIMATION_TIME)),
            listOf(listOf(still)),
            emptyList(),
          ),
        )
        .referencesMovingSystemVariable(),
      "identical bounds over a claimed clock stay scheduled",
    )

    // Identical moving bounds are NOT excluded, though `resolvedIndex` does resolve one word to one
    // index. The exclusion needs the value to be non-negative, and no clock guarantees that:
    // `EPOCH_SECOND` is `frameEpochMillis.floorDiv(1000L).toInt()`, which is negative before 1970
    // and after the 2038 Int overflow — and a negative bound means 0 for the minimum and the whole
    // system for the maximum, so the range is everything rather than nothing. Withholding frames on
    // a premise that fails freezes the document, which is the costlier of the two mistakes.
    assertTrue(
      document(
          RcParticleDefine(1, 4, listOf(7), listOf(listOf(still))),
          RcParticleCompare(1, 0, clock, clock, listOf(clock), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "identical moving bounds stay scheduled — no clock is provably non-negative",
    )

    // An EMPTY condition never matches: `evaluate` returns `0f` for an empty expression and the
    // branch is taken only on `> 0f`. No clock can change that, so there is nothing to animate.
    assertFalse(
      document(
          RcParticleDefine(1, 4, listOf(7), listOf(listOf(still))),
          RcParticleCompare(1, 0, still, clock, emptyList(), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a comparison with an empty condition, whatever its bounds do",
    )

    // Pair mode nests `firstIndex in secondIndex + 1 until end`, so one particle is one too few.
    assertFalse(
      document(
          RcParticleDefine(1, 1, listOf(7), listOf(listOf(still))),
          RcParticleCompare(
            1,
            0,
            all,
            all,
            listOf(clock),
            listOf(listOf(still)),
            listOf(listOf(still)),
          ),
        )
        .referencesMovingSystemVariable(),
      "a clock-reading PAIR comparison over a one-particle system",
    )
    // …while one particle is enough for single mode, which is the deadlock this scan exists for.
    assertTrue(
      document(
          RcParticleDefine(1, 1, listOf(7), listOf(listOf(still))),
          RcParticleCompare(1, 0, all, all, listOf(clock), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
      "a clock-reading single comparison over a one-particle system",
    )

    // …and a particle system that reads no clock still asks for nothing, so an ordinary static
    // comparison is not repainted for the life of the document.
    assertFalse(
      document(
          RcParticleDefine(1, 4, listOf(7), listOf(listOf(still))),
          RcParticleLoop(1, listOf(still), listOf(listOf(still))),
          RcParticleCompare(1, 0, all, all, listOf(still), listOf(listOf(still)), emptyList()),
        )
        .referencesMovingSystemVariable(),
    )
  }

  test("the density built ins are loaded and default to an unscaled host") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    // A host that has said nothing plays at 1:1 rather than at a guess, and 14sp is 14px there.
    assertEquals(1f, state.system(RcSystemVariables.DENSITY))
    assertEquals(14f, state.system(RcSystemVariables.FONT_SIZE))

    state.setHostDensity(density = 2.2625f, fontScale = 1.3f)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    assertEquals(2.2625f, state.system(RcSystemVariables.DENSITY))
    assertEquals(14f * 1.3f * 2.2625f, state.system(RcSystemVariables.FONT_SIZE))
  }

  test("the window is the declared size in pixels at the played density") {
    fun header(behavior: Int) =
      RcHeader(
        RcVersion(1, 0, 0),
        listOf(
          RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(216)),
          RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(124)),
          RcHeaderProperty(RcHeader.DOC_DENSITY_BEHAVIOR, RcHeaderValue.IntValue(behavior)),
        ),
      )

    // A dp document is as wide as it declares, at whatever density it is played: as AndroidX's
    // `RemoteContext.header` scales it. `RemoteConfiguration.windowWidth` divides it back to dp.
    val dp =
      RcPlayerState(
        RcDocument(header(RcHeader.DENSITY_BEHAVIOR_DP), emptyList()),
        timeSource = clock,
      )
    dp.setHostDensity(density = 2f)
    dp.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertEquals(432f, dp.system(RcSystemVariables.WINDOW_WIDTH))
    assertEquals(248f, dp.system(RcSystemVariables.WINDOW_HEIGHT))

    // A pixel document already declares pixels.
    val px =
      RcPlayerState(
        RcDocument(header(RcHeader.DENSITY_BEHAVIOR_PIXELS), emptyList()),
        timeSource = clock,
      )
    px.setHostDensity(density = 2f)
    px.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    assertEquals(216f, px.system(RcSystemVariables.WINDOW_WIDTH))
  }

  test("the window size is not a clock") {
    // A responsive document reads its window; that must not wake the player every second.
    assertFalse(RcSystemVariables.WINDOW_WIDTH in RcSystemVariables.CLOCK)
    assertFalse(RcSystemVariables.WINDOW_HEIGHT in RcSystemVariables.CLOCK)
    assertTrue(RcSystemVariables.WINDOW_WIDTH in RcSystemVariables.ALL)
  }

  test("a density that would poison a document is ignored rather than stored") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)
    state.setHostDensity(density = 3f, fontScale = 1.5f)

    // These reach a document as a divisor. A host mid-layout reporting zero must not turn every
    // size derived from DENSITY into an infinity, and NaN would be worse than the bug being fixed.
    state.setHostDensity(density = 0f, fontScale = 1.5f)
    state.setHostDensity(density = Float.NaN, fontScale = Float.NaN)
    state.setHostDensity(density = Float.NEGATIVE_INFINITY, fontScale = -2f)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    assertEquals(3f, state.system(RcSystemVariables.DENSITY))
    assertEquals(14f * 1.5f * 3f, state.system(RcSystemVariables.FONT_SIZE))
  }

  test("each host density argument is judged on its own") {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()), timeSource = clock)
    state.setHostDensity(density = 3f, fontScale = 1.5f)

    // Deliberately not all-or-nothing: a host correcting one of the two should not have to restate
    // the other, and a real font scale arriving beside a momentarily unusable density is still a
    // real font scale.
    state.setHostDensity(density = 0f, fontScale = 2f)
    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)

    assertEquals(3f, state.system(RcSystemVariables.DENSITY))
    assertEquals(14f * 2f * 3f, state.system(RcSystemVariables.FONT_SIZE))
  }

  test("a host capture text size resolves to a number instead of NaN") {
    // The shape a `RemoteDensity.Host` capture writes for a 15sp text: `([33] 14.0 / [27] / 15.0
    // *)`
    // — recover the host's font scale from the two built-ins, then apply it to the authored size.
    // Without both ids loaded every word of this is NaN, and the text it sizes is never drawn.
    val expression =
      RcFloatExpression(
        id = 100,
        expression =
          listOf(
            RcFloatWord(NAN_REFERENCE or RcSystemVariables.FONT_SIZE),
            RcFloatWord.literal(14f),
            RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4),
            RcFloatWord(NAN_REFERENCE or RcSystemVariables.DENSITY),
            RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4),
            RcFloatWord.literal(15f),
            RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3),
          ),
        animation = null,
      )
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(expression)),
        timeSource = clock,
      )
    state.setHostDensity(density = 2f, fontScale = 1.5f)

    state.beginFrame(timeSeconds = 0f, epochMillis = EPOCH_MILLIS)
    state.applyFloatExpression(expression)
    val size = state.resolve(RcFloatWord(NAN_REFERENCE or 100))

    assertFalse(size.isNaN(), "a deferred-density text size resolved to NaN")
    assertEquals(15f * 1.5f, size)
  }
}

internal const val EPOCH_MILLIS = 1_787_243_445_250L

private const val PULSE = 100

private const val SCALED = 101

private const val NAN_REFERENCE = 0x7fc00000

private const val PATH_COMMAND = 0xff800000.toInt()

/** 2026-08-19T16:30:45.250, a Wednesday, in a zone two hours ahead of UTC. */
private val clock =
  object : RcTimeSource {
    override fun currentTimeMillis(): Long = EPOCH_MILLIS

    override fun snapshot(epochMillis: Long) =
      RcTimeSnapshot(
        epochMillis = epochMillis,
        year = 2026,
        month = 8,
        dayOfMonth = 19,
        dayOfYear = 231,
        hour = 16,
        minute = 30,
        second = 45,
        isoDayOfWeek = 3,
        offsetSeconds = 7_200,
      )
  }

private fun RcPlayerState.system(id: Int): Float = resolve(RcFloatWord(NAN_REFERENCE or id))
