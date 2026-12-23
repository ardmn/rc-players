package ee.schimke.composeai.rcplayer.runtime

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.operations.layout.ClickModifierOperation2
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.managers.BoxLayout
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * Runs AndroidX's real `CoreDocument.performClick` (alpha26; :1872-1906 at 6640f95471fa) on a host
 * that clicks again from events. Known difference: AndroidX notifies a component's id (:1898), ours
 * does not, so [AndroidxHost] ignores events with [COMPONENT_ID].
 */
class RcClickReentrancyDifferentialTest {
  @Test
  fun aClickAreaClickedAgainByItsHostRunsAsManyEventsAsAndroidXAtTheDefault() {
    val expected = AndroidxHost().clickFromEveryEvent(Click.AREA) { Click.AREA }

    val actual = OurHost().clickFromEveryEvent(Click.AREA) { Click.AREA }

    assertEquals(expected, actual)
  }

  @Test
  fun aHostActionClickedAgainByItsHostRunsAsManyEventsAsAndroidXAtTheDefault() {
    val expected = AndroidxHost().clickFromEveryEvent(Click.HOST_ACTION) { Click.HOST_ACTION }

    val actual = OurHost().clickFromEveryEvent(Click.HOST_ACTION) { Click.HOST_ACTION }

    assertEquals(expected, actual)
  }

  @Test
  fun aComponentClickedAgainByItsHostRunsAsManyEventsAsAndroidXAtTheDefault() {
    val expected = AndroidxHost().clickFromEveryEvent(Click.COMPONENT) { Click.COMPONENT }

    val actual = OurHost().clickFromEveryEvent(Click.COMPONENT) { Click.COMPONENT }

    assertEquals(expected, actual)
  }

  @Test
  fun aHostActionWhoseHostClicksTheComponentRunsAsManyEventsAsAndroidXAtTheDefault() {
    val expected = AndroidxHost().clickFromEveryEvent(Click.HOST_ACTION) { Click.COMPONENT }

    val actual = OurHost().clickFromEveryEvent(Click.HOST_ACTION) { Click.COMPONENT }

    assertEquals(expected, actual)
  }

  @Test
  fun aClickAreaAndAComponentClickingEachOtherRunAsManyEventsAsAndroidXAtTheDefault() {
    val clickTheOtherKind = { eventId: Int ->
      if (eventId == HOST_ACTION_ID) Click.AREA else Click.COMPONENT
    }

    val expected = AndroidxHost().clickFromEveryEvent(Click.AREA, clickTheOtherKind)

    val actual = OurHost().clickFromEveryEvent(Click.AREA, clickTheOtherKind)

    assertEquals(expected, actual)
  }

  /** The three clicks of the document, as AndroidX's id and as our player runs them. */
  private enum class Click(val androidxId: Int, val ours: (RcPlayerState) -> Unit) {
    AREA(AREA_ID, { it.executeClickArea(CLICK_AREA) }),
    HOST_ACTION(HOST_ACTION_ID, { it.executeClick(HOST_ACTION_BLOCK) }),
    COMPONENT(COMPONENT_ID, { it.performClick(listOf(HOST_ACTION_BLOCK)) }),
  }

  /** What one nested run did: the id of every host event, and why the deepest click failed. */
  private data class NestedRun(val eventIds: List<Int>, val refusal: String?)

  /**
   * AndroidX's document with a click area, a host action and a component whose click block is that
   * host action, which the context sends to `performClick` as `ComposeRemoteContext.runAction` does
   * (ComposeRemoteContext.kt:204-206).
   */
  private class AndroidxHost {
    private val eventIds = mutableListOf<Int>()
    private val component: Component by lazy { componentWithHostActionClick() }
    private val document =
      object : CoreDocument() {
        override fun getComponent(id: Int): Component? = component.takeIf { id == COMPONENT_ID }
      }
    private val context: PointerInputTestContext =
      PointerInputTestContext(FakeClock()) { id, metadata ->
        document.performClick(context, id, metadata)
      }

    init {
      document.addClickArea(AREA_ID, "", 0f, 0f, AREA_SIDE, AREA_SIDE, "")
    }

    fun clickFromEveryEvent(first: Click, next: (eventId: Int) -> Click): NestedRun {
      document.addIdActionListener { id, _ ->
        if (id != COMPONENT_ID) {
          eventIds += id
          document.performClick(context, next(id).androidxId, "")
        }
      }

      val refusal =
        assertFailsWith<RuntimeException> { document.performClick(context, first.androidxId, "") }

      return NestedRun(eventIds, refusal.message)
    }

    private fun componentWithHostActionClick(): Component {
      val box = BoxLayout(null, COMPONENT_ID, 0, 0f, 0f, AREA_SIDE, AREA_SIDE, 0, 0)
      val click = ClickModifierOperation2()
      click.list.add(HostActionOperation(HOST_ACTION_ID))
      box.mList.add(click)
      box.inflate()
      box.componentModifiers.layout(context, box, AREA_SIDE, AREA_SIDE)
      return box
    }
  }

  private class OurHost {
    private val eventIds = mutableListOf<Int>()
    private lateinit var state: RcPlayerState

    fun clickFromEveryEvent(first: Click, next: (eventId: Int) -> Click): NestedRun {
      state =
        RcPlayerState(
          DOCUMENT,
          eventSink = {
            val eventId = hostEventId(it)
            eventIds += eventId
            next(eventId).ours(state)
          },
          onInvalidated = {},
        )

      val refusal = assertFailsWith<RuntimeException> { first.ours(state) }

      return NestedRun(eventIds, refusal.message)
    }

    private fun hostEventId(event: RcPlayerEvent): Int =
      when (event) {
        is RcPlayerEvent.HostAction -> event.actionId
        is RcPlayerEvent.HostActionMetadata -> event.actionId
        else -> error("Not a host event: $event")
      }
  }

  private companion object {
    const val AREA_ID = 55
    const val AREA_DESCRIPTION_ID = 10
    const val HOST_ACTION_ID = 73
    const val COMPONENT_ID = 91
    const val AREA_SIDE = 1f

    val HOST_ACTION_BLOCK =
      RcClickActionBlock(listOf(RcLinkedNode.Operation(RcHostAction(HOST_ACTION_ID))))
    val CLICK_AREA =
      RcClickArea(
        id = AREA_ID,
        contentDescriptionId = AREA_DESCRIPTION_ID,
        left = RcFloatWord.literal(0f),
        top = RcFloatWord.literal(0f),
        right = RcFloatWord.literal(AREA_SIDE),
        bottom = RcFloatWord.literal(AREA_SIDE),
        metadataId = AREA_DESCRIPTION_ID,
      )
    val DOCUMENT =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcTextData(AREA_DESCRIPTION_ID, "Area"), CLICK_AREA),
      )
  }
}
