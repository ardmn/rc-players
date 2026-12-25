package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.remoteComponent
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.graphicsLayer
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.shapes.RemoteCircleShape
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteCompositingStrategy
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteColor
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteDp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.text.RemoteFontVariation
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/**
 * The API the fork took from androidx-main `1448d6497..21a1a95e4`, after AndroidX's own tests for
 * it (`RemoteStateDomainTest`, `RemoteFontVariationTest`, `RemoteComponentTest`,
 * `RemoteColorTest`).
 */
val CreationRefresh21a1a95e4Test by testSuite {
  test("domains name and prefix their variables") {
    val home = RemoteValue.Domain("HOME")
    assertEquals("USER", RemoteValue.Domain.User.toString())
    assertEquals("SYSTEM", RemoteValue.Domain.System.toString())
    assertEquals("", RemoteValue.Domain.None.toString())
    assertEquals("HOME", home.toString())
    assertEquals("HOME", HomeDomain.toString())

    assertEquals("USER:shutter.is_open", RemoteValue.Domain.User.prefixed("shutter.is_open"))
    assertEquals("SYSTEM:heart_rate_bpm", RemoteValue.Domain.System.prefixed("heart_rate_bpm"))
    assertEquals("raw_value", RemoteValue.Domain.None.prefixed("raw_value"))
    assertEquals("HOME:sun.elevation", home.prefixed("sun.elevation"))
  }

  test("domains are equal by namespace") {
    val home = RemoteValue.Domain("HOME")
    assertEquals<RemoteValue.Domain>(RemoteValue.Domain.User, RemoteValue.Domain("USER"))
    assertEquals(RemoteValue.Domain.User.hashCode(), RemoteValue.Domain("USER").hashCode())
    assertEquals<RemoteValue.Domain>(RemoteValue.Domain.System, RemoteValue.Domain("SYSTEM"))
    assertEquals<RemoteValue.Domain>(RemoteValue.Domain.None, RemoteValue.Domain(null))
    assertEquals(RemoteValue.Domain.None.hashCode(), RemoteValue.Domain(null).hashCode())
    assertEquals(home, RemoteValue.Domain("HOME"))
    assertEquals(home, HomeDomain)
    assertEquals(home.hashCode(), HomeDomain.hashCode())
    assertNotEquals<RemoteValue.Domain>(RemoteValue.Domain.User, home)
    assertNotEquals<RemoteValue.Domain>(RemoteValue.Domain.System, home)
    assertNotEquals<RemoteValue.Domain>(RemoteValue.Domain.None, home)
  }

  test("a domain namespace is neither empty nor qualified") {
    assertFailsWith<IllegalArgumentException> { RemoteValue.Domain("") }
    assertFailsWith<IllegalArgumentException> { RemoteValue.Domain("HOME:SUB") }
    assertFailsWith<IllegalArgumentException> { RemoteValue.Domain(":HOME") }
  }

  test("named states across domains write distinct qualified variables") {
    val names = operations {
      val card = RemoteFloat.createNamedRemoteFloat("temperature", 21.5f)
      val home = RemoteFloat.createNamedRemoteFloat("temperature", 14f, RemoteValue.Domain("HOME"))
      // The same (domain, name) read again is the same variable, whichever instance names it.
      val homeAgain = RemoteFloat.createNamedRemoteFloat("temperature", 14f, HomeDomain)
      val raw = RemoteFloat.createNamedRemoteFloat("temperature", 20f, RemoteValue.Domain.None)
      RemoteBox(
        RemoteModifier.size(40.rdp)
          .graphicsLayer(translationX = card + home, translationY = homeAgain + raw),
      ) {}
    }
      .filterIsInstance<RcNamedVariable>()
      .map { it.name }
    assertEquals(listOf("HOME:temperature", "USER:temperature", "temperature"), names.sorted())
  }

  // 6979e8551: RemoteFontVariation.weight / width / slant.
  test("font variation factories name their axes") {
    assertEquals(RemoteFontVariation.Setting("wght", 500f.rf), RemoteFontVariation.weight(500.rf))
    assertEquals(RemoteFontVariation.Setting("wdth", 80f.rf), RemoteFontVariation.width(80f.rf))
    assertEquals(
      RemoteFontVariation.Setting("slnt", (-10f).rf),
      RemoteFontVariation.slant((-10f).rf),
    )
    assertNotEquals(RemoteFontVariation.weight(400f.rf), RemoteFontVariation.width(400f.rf))

    val named = RemoteFloat.createNamedRemoteFloat("weight", 600f)
    val setting = RemoteFontVariation.weight(named)
    assertEquals("wght", setting.axisName)
    assertSame(named, setting.value)
    assertEquals("wdth", RemoteFontVariation.width(named).axisName)
    assertEquals("slnt", RemoteFontVariation.slant(named).axisName)
  }

  // 02bc68077: RemoteComponent.positionInParent / positionInRoot.
  test("a components positions are its own component values") {
    val operations = operations {
      RemoteBox(RemoteModifier.size(40.rdp)) {
        val component = remoteComponent()
        val inParent = component.positionInParent
        val inRoot = component.positionInRoot
        RemoteBox(
          RemoteModifier.size(10.rdp)
            .graphicsLayer(
              translationX = inParent.x + inRoot.x,
              translationY = inParent.y + inRoot.y,
            ),
        ) {}
      }
    }
    val boxes = operations.filterIsInstance<RcBoxLayout>()
    val outer = boxes[boxes.size - 2].componentId
    val values = operations.filterIsInstance<RcComponentValue>()
    assertEquals(
      setOf(
        RcComponentValue.LOCAL_X,
        RcComponentValue.LOCAL_Y,
        RcComponentValue.ROOT_X,
        RcComponentValue.ROOT_Y,
      ),
      values.map { it.type }.toSet(),
    )
    assertEquals(setOf(outer), values.map { it.componentId }.toSet())
  }

  // af1bac731: named colours and dps default to a Remote* value, constant or not.
  test("a named color with a constant default is a named constant") {
    val operations = operations {
      val fill = rememberNamedRemoteColor("theme.surface", RemoteColor(0xFF1C1B1F.toInt()))
      RemoteBox(RemoteModifier.size(40.rdp).background(fill)) {}
    }
    val named = operations.filterIsInstance<RcNamedVariable>().single()
    assertEquals("USER:theme.surface", named.name)
    assertEquals(RcNamedVariable.COLOR_TYPE, named.type)
    assertEquals(
      0xFF1C1B1F.toInt(),
      operations.filterIsInstance<RcColorConstant>().single { it.id == named.id }.argb,
    )
  }

  test("a named color with a dynamic default names an expression of it") {
    val operations = operations {
      val red = RemoteFloat.createNamedRemoteFloat("red", 0.2f)
      val fill =
        RemoteColor.createNamedRemoteColor(
          "accent",
          RemoteColor.rgb(red, 0.4f.rf, 0.6f.rf),
          RemoteValue.Domain("HOME"),
        )
      RemoteBox(RemoteModifier.size(40.rdp).background(fill)) {}
    }
    val named = operations.filterIsInstance<RcNamedVariable>().single { it.name == "HOME:accent" }
    assertEquals(RcNamedVariable.COLOR_TYPE, named.type)
    // AndroidX writes the name on an id-to-id interpolation of the default with itself.
    val alias = operations.filterIsInstance<RcColorExpression>().single { it.outId == named.id }
    assertEquals(alias.first, alias.second)
    assertTrue(operations.filterIsInstance<RcColorExpression>().any { it.outId == alias.first })
  }

  test("a named dp takes a remote dp default") {
    val named = operations {
      val inset = rememberNamedRemoteDp("inset", 8.rdp)
      RemoteBox(RemoteModifier.size(40.rdp).padding(inset)) {}
    }
      .filterIsInstance<RcNamedVariable>()
      .single()
    assertEquals("USER:inset", named.name)
    assertEquals(RcNamedVariable.FLOAT_TYPE, named.type)
  }

  // af1bac731: the graphics layer scope holds Remote* types and writes what the arguments do.
  test("the graphics layer scope writes what the arguments do") {
    val scoped = capture {
      RemoteBox(
        RemoteModifier.size(40.rdp).graphicsLayer {
          alpha = 0.5f.rf
          shape = RemoteCircleShape
          compositingStrategy = RemoteCompositingStrategy.Offscreen
        },
      ) {}
    }
    val arguments = capture {
      RemoteBox(
        RemoteModifier.size(40.rdp)
          .graphicsLayer(
            alpha = 0.5f.rf,
            shape = RemoteCircleShape,
            compositingStrategy = RemoteCompositingStrategy.Offscreen,
          ),
      ) {}
    }
    assertContentEquals(arguments, scoped)
  }
}

// de4a9909e: custom RemoteValue.Domain namespaces.

private object HomeDomain : RemoteValue.Domain("HOME")

private fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(RemoteCreationDisplayInfo(360, 480, 160), content = content)
}

private fun operations(content: @Composable @RemoteComposable () -> Unit): List<RcOperation> =
  RcDocumentCodec.decode(capture(content)).operations
