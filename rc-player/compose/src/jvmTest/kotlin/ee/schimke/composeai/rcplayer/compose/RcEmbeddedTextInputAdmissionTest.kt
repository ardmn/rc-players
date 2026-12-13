package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.edit.inlineEmbeddedDocuments
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfiles
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcEmbeddedTextInputAdmissionTest {
  private val referenceBytes =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/TextInputLayout-160x100.rc")).use {
      it.readBytes()
    }

  private val reference = RcDocumentCodec.decode(referenceBytes)
  private val config = RcEmbeddedDocuments()
  private val profile = RcOperationProfiles.CMP_MACOS_ALPHA18
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)
  private val viewport = Size(width = 160f, height = 100f)
  private val blobId = 200
  private val rootId = 1
  private val contentId = 2
  private val embeddingId = 3
  private val canvasId = 4
  private val canvasFieldId = 5
  private val canvasFieldTextId = 6
  private val noAnimation = -1
  private val placementCount = 100
  private val unusedReferenceId = 201
  private val childRootContentId = 202

  @Test
  fun strictReportMatchesOptInPlayback() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      assertFailsWith<IllegalArgumentException> {
        reference.composeSupportReport(profile).requireRenderable(lenient = false)
      }
      val ordinary = parent(referenceBytes)
      ordinary.composeSupportReport(profile).requireRenderable(lenient = false)
      val strictReport = ordinary.composeSupportReport(profile, embeddedDocuments = config)
      assertEquals(listOf("TextInputLayout"), strictReport.issues.map { it.operation })
      assertFailsWith<IllegalArgumentException> { strictReport.requireRenderable(lenient = false) }
      strictReport.requireRenderable(lenient = true)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(ordinary))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodes(hasSetTextAction(), useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun optInReportHonorsDepth() {
    val nested = parent(RcDocumentCodec.encode(parent(referenceBytes)))
    nested
      .composeSupportReport(profile, embeddedDocuments = config)
      .requireRenderable(lenient = false)
    val report =
      nested.composeSupportReport(profile, embeddedDocuments = RcEmbeddedDocuments(maxDepth = 2))
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
  }

  @Test
  fun prewarmingUsesTheBlobThatPlaybackAndAdmissionResolve() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val empty = RcDocument(reference.header, listOf(RcRootLayout(rootId), end))
      val source = parent(referenceBytes, RcDocumentCodec.encode(empty))
      source
        .composeSupportReport(profile, embeddedDocuments = config)
        .requireRenderable(lenient = false)
      val prepared = mutableStateOf(RcPreparedDocument(source))
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(prepared.value)
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      runOnIdle {
        prepared.value = RcPreparedDocument(source).also { it.prepareEmbeddedDocuments() }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
    }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  @Test
  fun repeatedPlacementsDecodeTheSharedChildOnlyOnce() {
    val codec = MarkerCodec()
    val extensions = RcPlayerExtensions(MarkerExtension(codec))
    val source = reference.copy(operations = listOf(MarkerOperation) + reference.operations)
    val childBytes = RcDocumentCodec.encode(source, extensions.wire)
    val placements =
      List(placementCount) { position ->
          listOf(RcDocLayout(embeddingId + position, noAnimation, blobId), end)
        }
        .flatten()
    val root =
      RcDocument(
        reference.header,
        listOf(
          RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, childBytes),
          RcRootLayout(rootId),
          RcLayoutContent(contentId),
        ) + placements + listOf(end, end),
      )
    val report =
      root.composeSupportReport(profile, embeddedDocuments = config, extensions = extensions)
    assertEquals(placementCount, report.issues.count { it.operation == "TextInputLayout" })
    assertEquals(1, codec.decodes)
  }

  @Test
  fun canvasChildrenParticipateInStrictAdmission() {
    val fieldInCanvas =
      RcDocument(
        reference.header,
        listOf(
          RcTextData(canvasFieldTextId, "initial"),
          RcRootLayout(rootId),
          RcLayoutContent(contentId),
          RcCanvasLayout(canvasId, noAnimation),
          RcTextInputLayout(canvasFieldId, noAnimation, canvasFieldTextId, emptyList()),
          end,
          end,
          end,
          end,
        ),
      )
    val parentCanvas = parent(referenceBytes, insideCanvas = true)
    val embeddedCanvas = parent(RcDocumentCodec.encode(fieldInCanvas))
    for (document in listOf(fieldInCanvas, parentCanvas, embeddedCanvas)) {
      val report = document.composeSupportReport(profile, embeddedDocuments = config)
      assertEquals(
        listOf("TextInputLayout"),
        report.issues.map { it.operation },
        report.issues.toString(),
      )
      assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
    }
  }

  @Test
  fun aReusedEmbeddingReportsItsPlayedOccurrence() {
    val original = parent(referenceBytes)
    val embedding = original.operations.filterIsInstance<RcDocLayout>().single()
    val unused = listOf(RcReferencedOperations(unusedReferenceId), embedding, end, end)
    val operations = unused + original.operations

    val report =
      original
        .copy(operations = operations)
        .composeSupportReport(profile, embeddedDocuments = config)

    assertEquals(
      operations.indexOfLast { it is RcDocLayout },
      report.issues.single().operationIndex,
    )
  }

  @Test
  fun inliningKeepsTheLastBinaryDeclarationEvenWhenItsTypeDiffers() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val original = parent(RcDocumentCodec.encode(inlinableChild()))
      check(original.inlineEmbeddedDocuments().operations.any { it is RcTextInputLayout })
      val overwritten = RcBinaryData(blobId, RcBinaryData.TYPE_RAW, 0, byteArrayOf())
      val source =
        original.copy(
          operations = original.operations.take(1) + overwritten + original.operations.drop(1),
        )
      source
        .composeSupportReport(profile, embeddedDocuments = config)
        .requireRenderable(lenient = false)
      val shown = mutableStateOf(source)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)

      runOnIdle { shown.value = source.inlineEmbeddedDocuments() }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun inlinerKeepsAMergedUrl() = assertComputedUrlRemainsLive { output, first, second ->
    listOf(
      RcTextData(first, RcDocLayout.EMBEDDED_URL_PREFIX),
      RcTextData(second, "$blobId"),
      RcTextMerge(output, first, second),
    )
  }

  @Test
  fun inlinerKeepsASlicedUrl() = assertComputedUrlRemainsLive { output, source, _ ->
    val start = RcFloatWord.literal(1f)
    val toEnd = RcFloatWord.literal(-1f)
    listOf(
      RcTextData(source, "@" + RcDocLayout.EMBEDDED_URL_PREFIX + blobId),
      RcTextSubtext(output, source, start, toEnd),
    )
  }

  @Test
  fun inlinerKeepsATransformedUrl() = assertComputedUrlRemainsLive { output, source, _ ->
    val start = RcFloatWord.literal(0f)
    val toEnd = RcFloatWord.literal(-1f)
    val trim = 3
    listOf(
      RcTextData(source, " " + RcDocLayout.EMBEDDED_URL_PREFIX + blobId + " "),
      RcTextTransform(output, source, start, toEnd, trim),
    )
  }

  @Test
  fun inlinerKeepsAUrlFromAStringMap() = assertComputedUrlRemainsLive { output, source, key ->
    val map = key + 1
    listOf(
      RcTextData(source, RcDocLayout.EMBEDDED_URL_PREFIX + blobId),
      RcTextData(key, "url"),
      RcIdMap(map, listOf(RcDataMapEntry("url", RcIdMap.TYPE_STRING, source))),
      RcDataMapLookup(output, map, key),
    )
  }

  private fun assertComputedUrlRemainsLive(producer: (Int, Int, Int) -> List<RcOperation>) =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val playable = inlinableChild()
      val stale = inlinableChild("stale")
      val staleId = 201
      val urlId = 202
      val sourceId = 203
      val argumentId = 204
      val source =
        RcDocument(
          reference.header,
          listOf(
            RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(playable)),
            RcBinaryData(staleId, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(stale)),
            RcTextData(urlId, "rc:embedded/$staleId"),
          ) +
            producer(urlId, sourceId, argumentId) +
            listOf(
              RcRootLayout(rootId),
              RcLayoutContent(contentId),
              RcDocLayout(embeddingId, noAnimation, urlId),
              end,
              end,
              end,
            ),
        )
      val shown = mutableStateOf(source)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("stale", useUnmergedTree = true).assertCountEquals(0)
      runOnIdle {
        shown.value = source.inlineEmbeddedDocuments()
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("stale", useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun inlinedInputPreservesTextThatLooksLikeAnEmbeddedUrl() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val matchingResourceId = 301
      val originalText = "rc:embedded/$matchingResourceId"
      val input = inlinableChild(originalText)
      val unrelatedBlob = RcBinaryData(matchingResourceId, RcBinaryData.TYPE_RAW, 0, byteArrayOf())
      val child = input.copy(operations = listOf(unrelatedBlob) + input.operations)
      val original = parent(RcDocumentCodec.encode(child))
      val shown = mutableStateOf(original)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText(originalText, useUnmergedTree = true).assertCountEquals(2)
      runOnIdle {
        shown.value = original.inlineEmbeddedDocuments()
        check(shown.value.operations.any { it is RcTextInputLayout })
      }
      onAllNodesWithText(originalText, useUnmergedTree = true).assertCountEquals(2)
    }

  @Test
  fun inlinerKeepsTheBlobUsedByAPlayedMacro() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val macroBlobId = 301
      val unusedBlobId = 302
      val macroLabel = "macro label"
      val macroBytes = RcDocumentCodec.encode(inlinableChild(macroLabel))
      val original = parent(RcDocumentCodec.encode(inlinableChild()))
      val withMacro = withMacroEmbedding(original, macroBlobId, macroBytes)
      val unused = RcBinaryData(unusedBlobId, RcBinaryData.TYPE_RC_DOC, 0, macroBytes)
      val source = withMacro.copy(operations = listOf(unused) + withMacro.operations)
      val shown = mutableStateOf(source)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText(macroLabel, useUnmergedTree = true).assertCountEquals(2)

      val inlined = source.inlineEmbeddedDocuments()
      assertEquals(emptyList(), inlined.operations.filterIsInstance<RcDocLayout>())
      runOnIdle { shown.value = inlined }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText(macroLabel, useUnmergedTree = true).assertCountEquals(2)
      assertEquals(
        listOf(macroBlobId),
        inlined.operations.filterIsInstance<RcBinaryData>().map { it.id },
      )
    }

  @Test
  fun inlinerKeepsAMacroChildInItsOwnDocument() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val macroBlobId = 301
      val macroLabel = "macro label"
      val macroBytes = RcDocumentCodec.encode(inlinableChild(macroLabel))
      val child = withMacroEmbedding(inlinableChild(), macroBlobId, macroBytes)
      val source = parent(RcDocumentCodec.encode(child))
      val shown = mutableStateOf(source)
      val twoEmbeddedLevels = RcEmbeddedDocuments(maxDepth = 2)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides twoEmbeddedLevels) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText(macroLabel, useUnmergedTree = true).assertCountEquals(2)

      val inlined = source.inlineEmbeddedDocuments()
      runOnIdle { shown.value = inlined }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText(macroLabel, useUnmergedTree = true).assertCountEquals(2)
      assertEquals(source.operations, inlined.operations)
    }

  private fun withMacroEmbedding(
    original: RcDocument,
    macroBlobId: Int,
    macroBytes: ByteArray,
  ): RcDocument {
    val macroId = 303
    val urlParameterId = 304
    val macroEmbeddingId = 305
    val body = RcWireWriter()
    RcDocumentCodec.encodeOperation(
      body,
      RcDocLayout(macroEmbeddingId, noAnimation, urlParameterId),
    )
    RcDocumentCodec.encodeOperation(body, end)
    return original.copy(
      operations =
        listOf(
          RcBinaryData(macroBlobId, RcBinaryData.TYPE_RC_DOC, 0, macroBytes),
          RcMacroDefine(macroId, listOf(urlParameterId), body.toByteArray()),
        ) +
          original.operations.dropLast(2) +
          listOf(RcMacroCall(macroId, listOf(macroBlobId)), end, end, end),
    )
  }

  @Test
  fun inlinerKeepsAComputedForwardMappingTarget() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val child = inlinableChild()
      val textId = child.operations.filterIsInstance<RcTextInputLayout>().single().textId
      val fieldName = "USER:message"
      val inputValueId = 301
      val targetId = 302
      val prefixId = 303
      val keyId = 304
      val forwarded = "forwarded value"
      val named =
        child.copy(
          operations =
            listOf(RcNamedVariable(textId, RcNamedVariable.STRING_TYPE, fieldName)) +
              child.operations,
        )
      val root = parent(RcDocumentCodec.encode(named))
      val source =
        root.copy(
          operations =
            listOf(
              RcTextData(inputValueId, forwarded),
              RcTextData(targetId, "USER:unrelated"),
              RcTextData(prefixId, "USER:"),
              RcTextData(keyId, "message"),
              RcTextMerge(targetId, prefixId, keyId),
            ) +
              root.operations +
              RcMapRcDocVariables(
                embeddingId,
                RcMapRcDocVariables.MAP_FORWARD,
                inputValueId,
                targetId,
              ),
        )
      val shown = mutableStateOf(source)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText(forwarded, useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      runOnIdle { shown.value = source.inlineEmbeddedDocuments() }
      onAllNodesWithText(forwarded, useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun inlinerKeepsTheUrlWrittenByAStandaloneMacroLoop() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val alternateBlobId = 301
      val urlId = 302
      val alternateUrlId = 303
      val targetsId = 304
      val itemId = 305
      val switcherId = 306
      val prefix = RcDocLayout.EMBEDDED_URL_PREFIX
      val alternate = "alternate document"
      val source =
        RcDocument(
          reference.header,
          listOf(
            RcBinaryData(
              blobId,
              RcBinaryData.TYPE_RC_DOC,
              0,
              RcDocumentCodec.encode(inlinableChild()),
            ),
            RcBinaryData(
              alternateBlobId,
              RcBinaryData.TYPE_RC_DOC,
              0,
              RcDocumentCodec.encode(inlinableChild(alternate)),
            ),
            RcTextData(urlId, "$prefix$blobId"),
            RcTextData(alternateUrlId, "$prefix$alternateBlobId"),
            RcIdList(targetsId, listOf(urlId)),
            RcRootLayout(rootId),
            RcLayoutContent(contentId),
            RcBoxLayout(switcherId, noAnimation, RcBoxLayout.START, RcBoxLayout.TOP),
            RcClickModifier,
            RcMacroForEach(targetsId, itemId),
            RcValueStringChangeAction(itemId, alternateUrlId),
            end,
            end,
            RcDocLayout(embeddingId, noAnimation, urlId),
            end,
            end,
            end,
            end,
          ),
        )
      val optimize = mutableStateOf(false)
      setContent {
        key(optimize.value) {
          CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
            val document = if (optimize.value) source.inlineEmbeddedDocuments() else source
            RcComposePlayer(RcDocumentCodec.encode(document))
          }
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onNode(hasClickAction()).performClick()
      onAllNodesWithText(alternate, useUnmergedTree = true).assertCountEquals(2)

      runOnIdle { optimize.value = true }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onNode(hasClickAction()).performClick()
      onAllNodesWithText(alternate, useUnmergedTree = true).assertCountEquals(2)
    }

  @Test
  fun inliningKeepsTheTextOfAnInputBuiltByAMacro() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val child = inlinableChild()
      val textId = child.operations.filterIsInstance<RcTextInputLayout>().single().textId
      val macroId = 301
      val textParameter = 302
      val macroColumnId = 303
      val macroFieldId = 304
      val rootIndex = child.operations.indexOfFirst { it is RcRootLayout }
      val contentIndex = rootIndex + 1
      val body = RcWireWriter()
      child.operations.drop(contentIndex + 1).dropLast(2).forEach { operation ->
        val parameterized =
          when (operation) {
            is RcColumnLayout -> operation.copy(componentId = macroColumnId)
            is RcTextInputLayout ->
              operation.copy(componentId = macroFieldId, textId = textParameter)
            is RcCoreText -> operation.copy(textId = textParameter)
            else -> operation
          }
        RcDocumentCodec.encodeOperation(body, parameterized)
      }
      val macro = RcMacroDefine(macroId, listOf(textParameter), body.toByteArray())
      val withMacro =
        child.copy(
          operations =
            child.operations.take(rootIndex) +
              macro +
              child.operations.subList(rootIndex, contentIndex + 1) +
              listOf(RcMacroCall(macroId, listOf(textId)), end, end, end),
        )
      val source = parent(RcDocumentCodec.encode(withMacro))
      val shown = mutableStateOf(source)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(shown.value))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)

      runOnIdle { shown.value = source.inlineEmbeddedDocuments() }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
    }

  private fun inlinableChild(fieldText: String = "initial"): RcDocument {
    val childOps =
      reference.operations
        .filterNot { it is RcRootContentBehavior || it is RcTheme }
        .map { op ->
          if (op is RcTextData && op.text == "initial") op.copy(text = fieldText) else op
        }
    val afterRoot = childOps.indexOfFirst { it is RcRootLayout } + 1
    return reference.copy(
      operations =
        childOps.take(afterRoot) +
          RcLayoutContent(childRootContentId) +
          childOps.drop(afterRoot) +
          end,
    )
  }

  private fun parent(vararg childBytes: ByteArray, insideCanvas: Boolean = false): RcDocument {
    val embedded = listOf(RcDocLayout(embeddingId, noAnimation, blobId), end)
    val children =
      if (insideCanvas) listOf(RcCanvasLayout(canvasId, noAnimation)) + embedded + end else embedded
    val blobs = childBytes.map { RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, it) }
    val operations =
      blobs + listOf(RcRootLayout(rootId), RcLayoutContent(contentId)) + children + listOf(end, end)
    return RcDocumentCodec.decode(RcDocumentCodec.encode(RcDocument(reference.header, operations)))
  }

  @OptIn(ExperimentalRcWireExtension::class)
  private object MarkerOperation : RcExtensionOperation {
    override val opcode: Int = markerOpcode
    override val extensionId: String = markerExtensionId
  }

  @OptIn(ExperimentalRcWireExtension::class)
  private class MarkerCodec : RcOperationCodec<MarkerOperation> {
    override val spec = RcOperationSpec(markerOpcode, markerExtensionId)
    var decodes = 0
      private set

    override fun decode(input: RcWireReader): MarkerOperation {
      decodes++
      return MarkerOperation
    }

    override fun encode(output: RcWireWriter, value: MarkerOperation) = Unit
  }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  private class MarkerExtension(codec: MarkerCodec) : RcPlayerExtension {
    override val wire: RcWireExtension =
      object : RcWireExtension {
        override val id: String = markerExtensionId // lint-ok: RcWireExtension.id override
        override val codecs = listOf(codec)
      }

    override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
      object : RcExtensionSession {
        override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) = Unit
      }
  }

  private companion object {
    /** The first wire extension opcode in the 3D protocol. */
    const val markerOpcode = 110
    const val markerExtensionId = "test.marker"
  }
}
