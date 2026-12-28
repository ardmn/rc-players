package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.rs
import java.lang.ref.WeakReference
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

val RemoteDocumentSessionLeakTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a session does not keep a document it has written") {
      ManualRecomposer().use { composer ->
        val session =
          RemoteDocumentSession(
            creationDisplayInfo = sessionDisplay,
            parent = composer.recomposer,
          )
        try {
          session.reuseUnchangedComponents = true
          session.setContent {
            CompositionLocalProvider(LocalKeyedComponentIds provides true) {
              RemoteText("text".rs)
            }
          }
          composer.settle()

          val document = WeakReference(session.render(newDocumentWriter()))

          assertTrue(document.isCollected(), "The document is still held")
        } finally {
          session.dispose()
        }
      }
    }

    test("a render that fails before it starts keeps nothing of its document") {
      ManualRecomposer().use { composer ->
        val session =
          RemoteDocumentSession(
            creationDisplayInfo = sessionDisplay,
            parent = composer.recomposer,
          )
        val readOnly = Snapshot.takeSnapshot()
        fun failedDocument(): WeakReference<RemoteDocumentWriter> {
          val writer = newDocumentWriter()
          // A render needs a snapshot that it can write to, which a read-only one does not give.
          assertFailsWith<IllegalStateException> { readOnly.enter { session.render(writer) } }
          return WeakReference(writer)
        }
        try {
          session.reuseUnchangedComponents = true
          session.setContent { RemoteText("text".rs) }
          composer.settle()

          val document = failedDocument()

          assertTrue(document.isCollected(), "The document is still held")
        } finally {
          readOnly.dispose()
          session.dispose()
        }
      }
    }
  }
