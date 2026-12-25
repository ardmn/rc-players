package ee.schimke.composeai.rcplayer.wasm

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

val RcHostExtensionsTest by testSuite {
  test("no parameter turns nothing on") {
    assertEquals(emptySet(), parseExtensionsParameter(null))
    assertEquals(emptySet(), parseExtensionsParameter(""))
    assertEquals(emptySet(), parseExtensionsParameter(" , "))
  }

  test("names are case insensitive and trimmed") {
    assertEquals(setOf(RcHostExtension.ThreeD), parseExtensionsParameter("3d"))
    assertEquals(setOf(RcHostExtension.ThreeD), parseExtensionsParameter(" 3D "))
  }

  test("unknown names are ignored") {
    assertEquals(setOf(RcHostExtension.ThreeD), parseExtensionsParameter("holograms,3d"))
    assertEquals(emptySet(), parseExtensionsParameter("holograms"))
  }

  test("the renderer defaults to auto") {
    assertEquals(Rc3DRendererParameter.Auto, parse3DRendererParameter(null))
    assertEquals(Rc3DRendererParameter.Auto, parse3DRendererParameter("fastest"))
    assertEquals(Rc3DRendererParameter.Software, parse3DRendererParameter("Software"))
    assertEquals(Rc3DRendererParameter.Gpu, parse3DRendererParameter("gpu"))
  }
}
