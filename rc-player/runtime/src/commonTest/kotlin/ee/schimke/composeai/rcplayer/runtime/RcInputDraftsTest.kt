package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcInputDraftsTest by testSuite {
  test("live snapshots and document replacement do not discard drafts") {
    val drafts = RcInputDrafts()
    assertEquals("initial", drafts.value("message", "initial"))
    drafts.update("message", "Hello 🏡\nRoom")
    drafts.update("channel", "matrix")
    assertEquals("Hello 🏡\nRoom", drafts.value("message", "stale snapshot"))
    val submitted = drafts.snapshot()
    drafts.update("message", "next")
    assertEquals("Hello 🏡\nRoom", submitted["message"])
    assertEquals("matrix", submitted["channel"])
    drafts.reset("message")
    assertEquals("server", drafts.value("message", "server"))
    assertEquals("matrix", drafts.value("channel", "other"))
  }

  test("unnamed fields cannot share a draft") {
    assertFailsWith<IllegalArgumentException> { RcInputDrafts().update(" ", "hello") }
  }
}
