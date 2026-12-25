package ee.schimke.composeai.rcwidget

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.RcHardcodedValue
import ee.schimke.composeai.rcplayer.edit.RcProfiles
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.namedVariables
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll

private val END: RcOperation = RcNoArg(RcOpcodes.CONTAINER_END)

private fun document(vararg operations: RcOperation): RcDocument =
  RcDocument(RcHeader(RcVersion(1, 1, 0)), operations.toList())

private fun roundTrip(document: RcDocument): RcDocument =
  RcDocumentCodec.decode(RcDocumentCodec.encode(document))

val RcPlayerCapabilitiesTest by testSuite {
  test("header value round trips") {
    val caps = RcPlayerCapabilities(7, RcProfiles.WIDGETS, density = 2.625f, fontScale = 1.15f)
    assertEquals("api=7; profiles=0x100; density=2.625; font-scale=1.15", caps.headerValue())
    assertEquals(caps, RcPlayerCapabilities.parse(caps.headerValue()))
  }

  test("parse ignores unknown fields and defaults profiles") {
    assertEquals(
      RcPlayerCapabilities(6, RcProfiles.BASELINE),
      RcPlayerCapabilities.parse(" API=6 ; colour=blue"),
    )
    assertEquals(RcPlayerCapabilities(8, 0x201), RcPlayerCapabilities.parse("api=8; profiles=513"))
    assertNull(RcPlayerCapabilities.parse("profiles=0x100"))
  }

  test("negotiate picks the highest level the player draws") {
    assertSame(
      RcWidgetTargets.LauncherAndroid16,
      RcPlayerCapabilities.of(RcTargetProfiles.WIDGETS_V6).negotiate(),
    )
    assertSame(
      RcWidgetTargets.Launcher,
      RcPlayerCapabilities.of(RcTargetProfiles.WIDGETS_V7).negotiate(),
    )
    assertSame(
      RcWidgetTargets.WearWidget,
      RcPlayerCapabilities.of(RcTargetProfiles.WEAR_WIDGETS).negotiate(),
    )
    assertSame(
      RcWidgetTargets.App,
      RcPlayerCapabilities.of(RcTargetProfiles.ANDROIDX_EXPERIMENTAL).negotiate(),
    )
    assertNull(RcPlayerCapabilities(5, 0).negotiate())
  }

  testSuite("targets are found by id") {
    for (it in RcWidgetTargets.All) {
      test("$it") { assertSame(it, RcWidgetTargets.byId(it.id)) }
    }
  }
}

val RcWidgetDocumentsTest by testSuite {
  test("bake writes every value in") {
    val baked =
      RcWidgetDocuments.bake(
        template,
        RcNamedValues(strings = mapOf("label" to "Off"), floats = mapOf("progress" to 0.1f))
          .toHardcoded(),
      )
    assertTrue(baked.namedVariables.isEmpty())
    assertEquals(baked, roundTrip(baked))
  }

  test("bake leaves an unbound value bound") {
    val baked =
      RcWidgetDocuments.bake(template, mapOf("label" to RcHardcodedValue.Text("Off")), { null })
    assertNotNull(baked)
    assertEquals(listOf("USER:progress"), baked.namedVariables.map { it.name })
  }

  test("serve keeps bindings for an app and bakes them for a widget") {
    val values = mapOf("label" to RcHardcodedValue.Text("Off"))
    val app = RcWidgetDocuments.serve(template, RcWidgetTargets.App, values = values)
    assertEquals(2, app.document.namedVariables.size)
    val wear = RcWidgetDocuments.serve(template, RcWidgetTargets.WearWidget, values = values)
    assertEquals(listOf("USER:progress"), wear.document.namedVariables.map { it.name })
  }

  test("named values merge") {
    val merged = RcNamedValues(ints = mapOf("a" to 1)) + RcNamedValues(ints = mapOf("a" to 2))
    assertEquals(mapOf("a" to RcHardcodedValue.Integer(2)), merged.toHardcoded())
  }
}

private val template =
  document(
    RcNamedVariable(52, RcNamedVariable.FLOAT_TYPE, "USER:progress"),
    RcFloatConstant(52, RcFloatWord.literal(0.6f)),
    RcNamedVariable(65, RcNamedVariable.STRING_TYPE, "USER:label"),
    RcTextData(65, "On"),
  )

val RcBindingContractTest by testSuite {
  test("contract is read from the document") {
    val contract = RcBindingContract.of(rcBindingContractTemplate)
    assertEquals(
      listOf(RcBinding("progress", RcBindingType.FLOAT), RcBinding("label", RcBindingType.TEXT)),
      contract.bindings,
    )
    assertEquals(contract, RcBindingContract.decode(contract.encode()))
  }

  test("missing and mistyped values") {
    val contract = RcBindingContract.of(rcBindingContractTemplate)
    val values = mapOf("label" to RcHardcodedValue.FloatValue(1f))
    assertEquals(listOf(RcBinding("progress", RcBindingType.FLOAT)), contract.missing(values))
    assertEquals(emptyList(), contract.missing(values, ignoredPrefixes = setOf("prog")))
    assertEquals(listOf("label"), contract.mistyped(values))
  }

  test("a rcBindingContractTemplate reading an unknown value is rejected") {
    val candidate =
      document(
        RcNamedVariable(52, RcNamedVariable.STRING_TYPE, "USER:progress"),
        RcTextData(52, "x"),
        RcNamedVariable(53, RcNamedVariable.STRING_TYPE, "USER:secret"),
        RcTextData(53, "x"),
        RcNamedVariable(54, RcNamedVariable.FLOAT_TYPE, "USER:wear.container.corner_radius"),
        RcFloatConstant(54, RcFloatWord.literal(1f)),
      )
    val problems =
      RcTemplateCheck.problems(
        candidate,
        rcBindingContractTemplate,
        RcTargetProfiles.ANDROIDX_EXPERIMENTAL,
        allowedPrefixes = setOf("wear.container."),
      )
    assertEquals(
      listOf(
        RcTemplateProblem.TypeMismatch("progress", RcBindingType.FLOAT, RcBindingType.TEXT),
        RcTemplateProblem.UnknownBinding(RcBinding("secret", RcBindingType.TEXT)),
      ),
      problems,
    )
    assertEquals(
      emptyList(),
      RcTemplateCheck.problems(
        rcBindingContractTemplate,
        rcBindingContractTemplate,
        RcTargetProfiles.ANDROIDX_EXPERIMENTAL,
      ),
    )
  }

  test("a violation the base has is tolerated wherever it moves") {
    // Macros are experimental: the plain AndroidX player doesn't decode them.
    val macro =
      arrayOf<RcOperation>(
        RcMacroDefine(500, emptyList(), ByteArray(0)),
        RcMacroCall(500, emptyList()),
      )
    val base = document(*macro)
    assertTrue(base.validateFor(RcTargetProfiles.ANDROIDX).isNotEmpty())
    val shifted = document(RcTextData(1, "new"), *macro)
    assertEquals(emptyList(), RcTemplateCheck.problems(shifted, base, RcTargetProfiles.ANDROIDX))
    assertTrue(RcTemplateCheck.problems(shifted, null, RcTargetProfiles.ANDROIDX).isNotEmpty())
  }
}

private val rcBindingContractTemplate =
  document(
    RcNamedVariable(52, RcNamedVariable.FLOAT_TYPE, "USER:progress"),
    RcFloatConstant(52, RcFloatWord.literal(0.6f)),
    RcNamedVariable(65, RcNamedVariable.STRING_TYPE, "USER:label"),
    RcTextData(65, "On"),
  )

val RcWearTemplatesTest by testSuite {
  test("a rcWearTemplatesTemplate names its frame") {
    assertTrue(RcWearContainer.namesFrame(rcWearTemplatesTemplate))
    assertFalse(RcWearContainer.namesFrame(document(RcTextData(1, "x"))))
  }

  test("a templates own fill stays without a tint") {
    // The container's fill, read by its background as a rcWearTemplatesTemplate's container reads
    // it.
    val withFill =
      document(
        *rcWearTemplatesTemplate.operations.toTypedArray(),
        RcColorConstant(44, 0xFF101820.toInt()),
        RcNamedVariable(44, RcNamedVariable.COLOR_TYPE, "USER:${RcWearContainer.COLOR}"),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, -1, 0, 4),
        RcBackgroundModifier(
          RcBackgroundModifier.COLOR_REFERENCE_FLAG,
          44,
          0,
          0,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          0,
        ),
        RcLayoutContent(4),
        END,
        END,
        END,
        END,
      )
    fun fill(document: RcDocument): Int? {
      val background = document.operations.filterIsInstance<RcBackgroundModifier>().single()
      return document.operations
        .filterIsInstance<RcColorConstant>()
        .lastOrNull { it.id == background.colorId }
        ?.argb
    }
    val widget =
      RcWearTemplates.instantiate(withFill, RcWearHost.Pixel.large, RcDisplay(2f)).document
    assertEquals(0xFF101820.toInt(), fill(widget))
    assertTrue(widget.namedVariables.none { it.name.endsWith(RcWearContainer.COLOR) })
    val tinted =
      RcWearTemplates.instantiate(
        withFill,
        RcWearHost.Pixel.large,
        RcDisplay(2f),
        0xFF00FF00.toInt(),
      )
    assertEquals(0xFF00FF00.toInt(), fill(tinted.document))
    // The app's player can still push a tint.
    assertTrue(
      RcWearTemplates.forApp(withFill, RcWearHost.Pixel.large).namedVariables.any {
        it.name.endsWith(RcWearContainer.COLOR)
      },
    )
  }

  test("for app writes the frame and keeps other bindings") {
    val frame = RcWearHost.Galaxy.large
    val app = RcWearTemplates.forApp(rcWearTemplatesTemplate, frame)
    assertEquals(listOf("USER:label"), app.namedVariables.map { it.name })
    assertTrue(app.operations.contains(RcFloatConstant(40, RcFloatWord.literal(35f))))
    assertTrue(app.operations.contains(RcFloatConstant(41, RcFloatWord.literal(16f))))
    assertTrue(app.operations.contains(RcFloatConstant(42, RcFloatWord.literal(999f))))
  }

  test("frame sizes") {
    val frame = RcWearHost.Pixel.large
    assertEquals(216f, frame.outerWidthDp)
    assertEquals(124f, frame.outerHeightDp)
    assertEquals(RcWearContainerType.LARGE, RcWearContainerType.ofGlance(1))
    assertEquals(RcWearContainerType.SMALL, RcWearContainerType.ofGlance(2))
  }

  test("a card designs surface becomes the container") {
    val design =
      document(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, -1, 0, 4),
        RcRoundedClipRectModifier(
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
        ),
        RcBackgroundModifier(
          0,
          0,
          0,
          0,
          RcFloatWord.literal(1f),
          RcFloatWord.literal(1f),
          RcFloatWord.literal(1f),
          RcFloatWord.literal(1f),
          0,
        ),
        RcPaddingModifier(
          RcFloatWord.literal(16f),
          RcFloatWord.literal(16f),
          RcFloatWord.literal(16f),
          RcFloatWord.literal(16f),
        ),
        RcLayoutContent(4),
        END,
        END,
        END,
        END,
      )
    val reframed = assertNotNull(RcWearTemplates.fromCardDesign(design))
    assertTrue(RcWearContainer.namesFrame(reframed))
    assertEquals(
      RcWearContainer.FRAME_NAMES,
      reframed.namedVariables.map { it.name.removePrefix("USER:") }.toSet(),
    )
    // Centred vertically, as Glance Wear's container centres its content.
    assertEquals(
      2,
      reframed.operations.filterIsInstance<RcBoxLayout>().single().verticalPositioning,
    )
    assertEquals(reframed, roundTrip(reframed))
  }

  test("a design with no card box has no rcWearTemplatesTemplate") {
    assertNull(
      RcWearTemplates.fromCardDesign(document(RcRootLayout(1), RcLayoutContent(2), END, END)),
    )
  }
}

private fun named(id: Int, name: String, value: Float): List<RcOperation> =
  listOf(
    RcNamedVariable(id, RcNamedVariable.FLOAT_TYPE, "USER:$name"),
    RcFloatConstant(id, RcFloatWord.literal(value)),
  )

private val rcWearTemplatesTemplate =
  document(
    *named(40, RcWearContainer.HORIZONTAL_PADDING, 8f).toTypedArray(),
    *named(41, RcWearContainer.VERTICAL_PADDING, 8f).toTypedArray(),
    *named(42, RcWearContainer.CORNER_RADIUS, 26f).toTypedArray(),
    RcNamedVariable(43, RcNamedVariable.STRING_TYPE, "USER:label"),
    RcTextData(43, "On"),
  )

val RcHostActionRewritesTest by testSuite {
  test("named taps send the pending intent") {
    val source =
      document(
        RcTextData(10, "ha"),
        RcTextData(11, "{\"toggle\":\"light.kitchen\"}"),
        RcTextData(12, "other"),
        RcTextData(13, "payload"),
        RcHostNamedAction(10, RcHostNamedActionValue.TextValue(11)),
        RcHostNamedAction(12, RcHostNamedActionValue.TextValue(13)),
      )
    assertEquals(setOf("ha", "other"), RcHostActionRewrites.actionNames(source))
    val rewritten = RcHostActionRewrites.toPendingIntent(source, setOf("ha"), index = 3)
    val name =
      rewritten.operations.filterIsInstance<RcTextData>().single {
        it.text == RcHostActionRewrites.SEND_PENDING_INTENT
      }
    val index = rewritten.operations.filterIsInstance<RcIntegerConstant>().single()
    assertEquals(3, index.value)
    assertEquals(
      listOf(
        RcHostNamedAction(name.id, RcHostNamedActionValue.IntegerValue(index.id)),
        RcHostNamedAction(12, RcHostNamedActionValue.TextValue(13)),
      ),
      rewritten.operations.filterIsInstance<RcHostNamedAction>(),
    )
    // The tap's own name and payload stay: a writer may share them with text the document shows.
    assertTrue(source.operations.filterIsInstance<RcTextData>().all { it in rewritten.operations })
    assertEquals(rewritten, roundTrip(rewritten))
    assertSame(source, RcHostActionRewrites.toPendingIntent(source, setOf("none")))
  }
}

val RcWidgetActionsTest by testSuite {
  test("ids are stable and never zero") {
    val first = RcWidgetActionIds()
    val second = RcWidgetActionIds()
    val a = first.register("a")
    assertEquals(a, first.register("a"))
    assertEquals(a, second.register("a"))
    assertNotEquals(a, first.register("b"))
    assertNotEquals(0, a)
    assertEquals(listOf("a", "b"), first.entries.values.toList())
  }

  test("metadata round trips") {
    val metadata = RcWidgetActionMetadata("{}", "lock.front", "locked", "12:00:01")
    assertEquals(metadata, RcWidgetActionMetadata.decode(RcWidgetActionMetadata.encode(metadata)))
    assertEquals(RcWidgetActionMetadata("raw"), RcWidgetActionMetadata.decode("raw"))
    assertNull(RcWidgetActionMetadata.decode(null))
    assertIs<RcWidgetActionMetadata>(
      RcWidgetActionMetadata.decode("x" + RcWidgetActionMetadata.METADATA_MARKER + "broken"),
    )
  }
}

val RcDocumentCacheTest by testSuite {
  test("evicts the least recently used") {
    val cache = RcDocumentCache<String>(maxBytes = 10)
    cache.put("a", ByteArray(4))
    cache.put("b", ByteArray(4))
    assertNotNull(cache["a"])
    cache.put("c", ByteArray(4))
    assertNull(cache["b"])
    assertNotNull(cache["a"])
    assertEquals(8, cache.sizeBytes)
    assertEquals(4, cache.getOrPut("d") { ByteArray(4) }.size)
    assertEquals(2, cache.size)
    cache.clear()
    assertEquals(0, cache.sizeBytes)
  }
}

val RcTemplateLibraryTest by testSuite {
  test("captures once on a miss and persists") {
    val store = MemoryStore()
    var captures = 0
    val library =
      RcTemplateLibrary(listOf(store)) { key ->
        captures++
        key.encodeToByteArray()
      }
    assertEquals("a", library.get("a")?.decodeToString())
    assertEquals("a", library.get("a")?.decodeToString())
    assertEquals(1, captures)
    assertEquals("a", store.map["a"]?.decodeToString())
    // A new process reads the store instead of capturing.
    val restarted = RcTemplateLibrary(listOf(store)) { error("captured") }
    assertEquals("a", restarted.get("a")?.decodeToString())
  }

  test("a failed capture is reported once and not retried") {
    val failures = mutableListOf<String>()
    var captures = 0
    val library =
      RcTemplateLibrary(onCaptureFailure = { key, _ -> failures += key }) {
        captures++
        error("no")
      }
    assertNull(library.get("a"))
    assertNull(library.get("a"))
    assertEquals(listOf("a"), failures)
    assertEquals(1, captures)
    library.invalidate("a")
    assertNull(library.get("a"))
    assertEquals(2, captures)
  }

  test("callers queued behind a failed capture do not retry it") {
    testScope.run {
      var captures = 0
      val gate = kotlinx.coroutines.CompletableDeferred<Unit>()
      val library = RcTemplateLibrary { _ ->
        captures++
        gate.await()
        error("no")
      }
      val callers = List(3) { async { library.get("a") } }
      kotlinx.coroutines.yield()
      gate.complete(Unit)
      assertTrue(callers.awaitAll().all { it == null })
      assertEquals(1, captures)
    }
  }

  test("bundled templates are checked against their index") {
    val files =
      RcBundledTemplates.layout(
        mapOf("tile:large" to byteArrayOf(1, 2), "tile:small" to byteArrayOf(3)),
      )
    val bundle = RcBundledTemplates { files[it] }
    assertEquals(setOf("tile:large", "tile:small"), bundle.keys)
    assertEquals(listOf<Byte>(1, 2), bundle.read("tile:large")?.toList())
    val tampered = files.mapValues { (path, bytes) ->
      if (path.startsWith("blobs/")) byteArrayOf(9) else bytes
    }
    assertNull(RcBundledTemplates { tampered[it] }.read("tile:large"))
    assertNull(RcBundledTemplates { null }.read("tile:large"))
  }

  test("sha256 matches the standard") {
    assertEquals(
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      RcSha256.hex(ByteArray(0)),
    )
    assertEquals(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
      RcSha256.hex("abc".encodeToByteArray()),
    )
  }
}

private class MemoryStore : RcTemplateStore {
  val map = HashMap<String, ByteArray>()

  override fun read(key: String): ByteArray? = map[key]

  override fun write(key: String, bytes: ByteArray) {
    map[key] = bytes
  }
}
