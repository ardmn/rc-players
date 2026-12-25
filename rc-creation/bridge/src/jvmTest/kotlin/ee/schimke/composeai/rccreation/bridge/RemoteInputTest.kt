@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.ui.unit.*
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.*
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.*
import ee.schimke.composeai.rcplayer.protocol.*
import kotlin.test.*

val RemoteInputTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("published creation helper captures every control with typed return bindings") {
      val fields =
        listOf(
          RcInputs.text("message", "Message").copy(chrome = RcInputChrome.NONE),
          RcInputs.choice("room", "Room", listOf("Kitchen"), "Kitchen"),
          RcInputs.toggle("urgent", "Urgent"),
          RcInputs.number("temperature", "Temperature", 21.5),
          RcInputs.range("brightness", "Brightness", 50.0),
        )
      val bytes =
        captureCommonRemoteDocument(display, profile = ExperimentalProfile) {
          RemoteColumn {
            fields.forEach { field ->
              RemoteInput(field, field.value.rs, RemoteModifier.size(80.rdp))
            }
          }
        }
      val doc = RcDocumentCodec.decode(bytes)
      assertEquals(RcVersion(1, 2, 0), doc.header.version)
      assertEquals(
        RcHeaderValue.IntValue(RcWireProfiles.ANDROIDX_EXPERIMENTAL),
        doc.header.properties.single { it.key == RcHeader.DOC_PROFILES }.value,
      )
      val controls = doc.operations.filterIsInstance<RcCustomLayout>()
      assertEquals(5, controls.size)
      assertEquals(
        listOf(1, 0, 0, 0, 0),
        controls.map { it.properties.single { p -> p.type == RcInput.CHROME }.intValue },
      )
      controls.forEach { control ->
        val value = control.properties.single { it.type == RcInput.VALUE }
        val returned = control.properties.single { it.type == RcInput.VALUE_RETURN }
        assertEquals(RcCustomProperty.STRING_PROP, value.dataType)
        assertEquals(RcCustomProperty.TEXT_RETURN, returned.dataType)
        assertEquals(value.intValue, returned.intValue)
      }
    }

    test("unsupported writer calls fallback without creating dead controls") {
      var fallback = false
      val bytes =
        // AndroidX's profile has no custom component: that is an experimental operation.
        captureCommonRemoteDocument(display, profile = RcPlatformProfiles.ANDROIDX) {
          RemoteInput(
            RcInputs.text("message", "Message").copy(chrome = RcInputChrome.NONE),
            "".rs,
            fallback = { fallback = true },
          )
        }
      assertTrue(fallback)
      assertTrue(RcDocumentCodec.decode(bytes).operations.none { it is RcCustomLayout })
    }
  }

private val display = RemoteCreationDisplayInfo(360, 480, 160)
