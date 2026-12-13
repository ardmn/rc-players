package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class RcInlineEmbeddedDocumentsTest {

  private fun childDoc(label: String = "default"): RcDocument =
    RcDocument(
      header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 120, legacyHeight = 32),
      operations =
        listOf(
          RcTextData(id = 42, text = label),
          RcNamedVariable(id = 42, type = RcNamedVariable.STRING_TYPE, name = "USER:label"),
          RcRootLayout(componentId = 1),
          RcLayoutContent(componentId = 2),
          RcBoxLayout(
            componentId = 3,
            animationId = -1,
            horizontalPositioning = 0,
            verticalPositioning = 0,
          ),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcBackgroundModifier(
            0,
            0,
            0,
            0,
            RcFloatWord.literal(0.8f),
            RcFloatWord.literal(0.8f),
            RcFloatWord.literal(0.8f),
            RcFloatWord.literal(1f),
            0,
          ),
          RcLayoutContent(componentId = 4),
          RcTextLayout(
            componentId = 5,
            animationId = -1,
            textId = 42,
            color = 0xFF000000.toInt(),
            fontSize = RcFloatWord.literal(14f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
            fontFamilyId = -1,
            textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
            overflow = 1,
            maxLines = 1,
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
    )

  private fun parentDoc(
    childBytes: ByteArray,
    mode: Int = RcMapRcDocVariables.MAP_FORWARD,
  ): RcDocument =
    RcDocument(
      header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
      operations =
        listOf(
          RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
          RcTextData(id = 43, text = "Parent Badge"),
          RcNamedVariable(id = 43, type = RcNamedVariable.STRING_TYPE, name = "USER:badge"),
          RcTextData(id = 45, text = "USER:label"),
          RcRootLayout(componentId = 1),
          RcLayoutContent(componentId = 2),
          RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(32f)),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcMapRcDocVariables(docId = 10, mode = mode, localId = 43, remoteTarget = 45),
        ),
    )

  @Test
  fun inlinesStaticInlineChildAndRewiresForwardMapping() {
    val childBytes = RcDocumentCodec.encode(childDoc())
    val parent = parentDoc(childBytes)

    val inlined = parent.inlineEmbeddedDocuments()
    assertFalse(inlined.operations.any { it is RcDocLayout }, "RcDocLayout should be inlined")
    assertFalse(
      inlined.operations.any { it is RcBinaryData },
      "Unused BinaryData should be dropped",
    )
    assertFalse(
      inlined.operations.any { it is RcMapRcDocVariables },
      "Consumed MapRcDocVariables should be dropped",
    )

    // The inlined child's TextLayout should now directly reference parent's localId (43).
    val inlinedText = inlined.operations.filterIsInstance<RcTextLayout>().single()
    assertEquals(43, inlinedText.textId)

    // Must round-trip cleanly through wire codec, linker, and layout tree.
    val decoded = RcDocumentCodec.decode(RcDocumentCodec.encode(inlined))
    assertNotNull(RcLayoutTree.build(RcDocumentLinker.link(decoded)))
  }

  @Test
  fun leavesReverseMappedEmbeddedDocUnchanged() {
    val childBytes = RcDocumentCodec.encode(childDoc())
    val parent = parentDoc(childBytes, mode = RcMapRcDocVariables.MAP_REVERSE)

    val result = parent.inlineEmbeddedDocuments()
    assertTrue(result.operations.any { it is RcDocLayout })
    assertTrue(result.operations.any { it is RcMapRcDocVariables })
  }

  @Test
  fun inlinesUrlResolvedChildWhenResolverProvided() {
    val childBytes = RcDocumentCodec.encode(childDoc("from-url"))
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
        operations =
          listOf(
            RcTextData(id = 50, text = "rc://badge"),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    // Without resolver, URL doc stays as RcDocLayout.
    assertTrue(parent.inlineEmbeddedDocuments().operations.any { it is RcDocLayout })

    // With resolver, URL doc is inlined and gets intrinsic 120x32 size.
    val inlined = parent.inlineEmbeddedDocuments { url ->
      if (url == "rc://badge") childBytes else null
    }
    assertFalse(inlined.operations.any { it is RcDocLayout })
    assertNotNull(RcLayoutTree.build(RcDocumentLinker.link(inlined)))
  }

  @Test
  fun retargetsNestedEmbeddingWithoutChangingItsOriginalText() {
    val grandchildBytes = RcDocumentCodec.encode(childDoc("leaf"))
    val midDoc =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 140, legacyHeight = 48),
        operations =
          listOf(
            RcBinaryData(
              id = 50,
              type = RcBinaryData.TYPE_RC_DOC,
              flags = 0,
              data = grandchildBytes,
            ),
            RcTextData(id = 51, text = "rc:embedded/50"),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 51),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val midBytes = RcDocumentCodec.encode(midDoc)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = midBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments(maxDepth = 1)
    val nestedDoc = inlined.operations.filterIsInstance<RcDocLayout>().singleOrNull()
    assertNotNull(nestedDoc, "Expected depth-2 RcDocLayout to remain at maxDepth = 1")
    assertTrue(
      inlined.operations.filterIsInstance<RcTextData>().any { it.text == "rc:embedded/50" },
      "The original URL text must remain intact for other consumers.",
    )
    val retainedBlob =
      inlined.operations.filterIsInstance<RcBinaryData>().singleOrNull { it.id == nestedDoc.urlId }
    assertNotNull(retainedBlob, "Expected the nested layout to refer to its remapped blob directly")
    assertTrue(retainedBlob.data.contentEquals(grandchildBytes))
  }

  @Test
  fun leavesChildUninlinedWhenChildWritesForwardMappedVariable() {
    val mutatingChild =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40),
        operations =
          listOf(
            RcIntegerConstant(id = 42, value = 1),
            RcNamedVariable(id = 42, type = RcNamedVariable.INT_TYPE, name = "USER:count"),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcBoxLayout(
              componentId = 3,
              animationId = -1,
              horizontalPositioning = 0,
              verticalPositioning = 0,
            ),
            RcClickModifier,
            RcValueIntegerChangeAction(targetValueId = 42, value = 99),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcLayoutContent(componentId = 4),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val childBytes = RcDocumentCodec.encode(mutatingChild)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcIntegerConstant(id = 43, value = 5),
            RcTextData(id = 44, text = "USER:count"),
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcMapRcDocVariables(
              docId = 10,
              mode = RcMapRcDocVariables.MAP_FORWARD,
              localId = 43,
              remoteTarget = 44,
            ),
          ),
      )

    val result = parent.inlineEmbeddedDocuments()
    assertTrue(
      result.operations.any { it is RcDocLayout },
      "Expected child writing a MAP_FORWARD variable to remain un-inlined",
    )
  }

  @Test
  fun leavesForwardMappedChildTextInputIsolated() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val textBinding =
      listOf(
        RcTextData(FORWARDED_TEXT_ID, "child"),
        RcNamedVariable(FORWARDED_TEXT_ID, RcNamedVariable.STRING_TYPE, "USER:label"),
      )
    val layout = listOf(RcRootLayout(1), RcLayoutContent(2))
    val field = RcTextInputLayout(CHILD_FIELD_ID, -1, FORWARDED_TEXT_ID, emptyList())
    val child = RcDocument(childDoc().header, textBinding + layout + listOf(field, end, end, end))
    val parent = parentDoc(RcDocumentCodec.encode(child))

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun leavesForwardMappedChildTextInputExpandedFromAMacroIsolated() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val macro =
      RcMacroDefine(
        FIELD_MACRO_ID,
        listOf(FIELD_PARAMETER_ID),
        RcWireWriter()
          .apply {
            RcDocumentCodec.encodeOperation(
              this,
              RcTextInputLayout(MACRO_FIELD_ID, -1, FIELD_PARAMETER_ID, emptyList()),
            )
            RcDocumentCodec.encodeOperation(this, end)
          }
          .toByteArray(),
      )
    val child =
      RcDocument(
        childDoc().header,
        listOf(
          RcTextData(FORWARDED_TEXT_ID, "child"),
          RcNamedVariable(FORWARDED_TEXT_ID, RcNamedVariable.STRING_TYPE, "USER:label"),
          macro,
          RcRootLayout(1),
          RcLayoutContent(2),
          RcMacroCall(FIELD_MACRO_ID, listOf(FORWARDED_TEXT_ID)),
          end,
          end,
          end,
        ),
      )
    val parent = parentDoc(RcDocumentCodec.encode(child))

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun leavesChildUninlinedWhenAParentTextInputEditsItsUrl() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
        operations =
          listOf(
            RcBinaryData(
              id = CHILD_BLOB_ID,
              type = RcBinaryData.TYPE_RC_DOC,
              flags = 0,
              data = RcDocumentCodec.encode(childDoc()),
            ),
            RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcTextInputLayout(PARENT_FIELD_ID, -1, URL_TEXT_ID, emptyList()),
            end,
            RcDocLayout(componentId = 10, animationId = -1, urlId = URL_TEXT_ID),
            end,
            end,
            end,
          ),
      )

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun keepsEveryInlineBlobAnEditableUrlCanReach() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
        operations =
          listOf(
            RcBinaryData(
              CHILD_BLOB_ID,
              RcBinaryData.TYPE_RC_DOC,
              0,
              RcDocumentCodec.encode(childDoc()),
            ),
            RcBinaryData(
              OTHER_CHILD_BLOB_ID,
              RcBinaryData.TYPE_RC_DOC,
              0,
              RcDocumentCodec.encode(childDoc("alternate")),
            ),
            RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcTextInputLayout(PARENT_FIELD_ID, -1, URL_TEXT_ID, emptyList()),
            end,
            RcDocLayout(componentId = 10, animationId = -1, urlId = URL_TEXT_ID),
            end,
            RcDocLayout(componentId = 11, animationId = -1, urlId = OTHER_CHILD_BLOB_ID),
            end,
            end,
            end,
          ),
      )

    val blobIds =
      parent.inlineEmbeddedDocuments().operations.filterIsInstance<RcBinaryData>().map { it.id }

    assertEquals(listOf(CHILD_BLOB_ID, OTHER_CHILD_BLOB_ID), blobIds)
  }

  @Test
  fun leavesChildUninlinedWhenAParentMacroTextInputEditsItsUrl() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val macro =
      RcMacroDefine(
        FIELD_MACRO_ID,
        listOf(FIELD_PARAMETER_ID),
        RcWireWriter()
          .apply {
            RcDocumentCodec.encodeOperation(
              this,
              RcTextInputLayout(MACRO_FIELD_ID, -1, FIELD_PARAMETER_ID, emptyList()),
            )
            RcDocumentCodec.encodeOperation(this, end)
          }
          .toByteArray(),
      )
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
        operations =
          listOf(
            RcBinaryData(
              CHILD_BLOB_ID,
              RcBinaryData.TYPE_RC_DOC,
              0,
              RcDocumentCodec.encode(childDoc()),
            ),
            RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
            macro,
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcMacroCall(FIELD_MACRO_ID, listOf(URL_TEXT_ID)),
            end,
            RcDocLayout(componentId = 10, animationId = -1, urlId = URL_TEXT_ID),
            end,
            end,
            end,
          ),
      )

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun leavesAnEmbeddingThatAMacroLoopRedirects() {
    val alternateUrl = RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_CHILD_BLOB_ID
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = URL_TEXT_ID,
      urlId = URL_TEXT_ID,
      declaration = RcTextData(FIELD_PARAMETER_ID, alternateUrl),
    )
  }

  @Test
  fun leavesAnEmbeddingWhosePrefixedBlobAMacroLoopReplaces() {
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = CHILD_BLOB_ID,
      urlId = URL_TEXT_ID,
      declaration =
        RcBinaryData(
          FIELD_PARAMETER_ID,
          RcBinaryData.TYPE_RC_DOC,
          0,
          RcDocumentCodec.encode(childDoc("replacement")),
        ),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseDirectBlobAMacroLoopReplaces() {
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = CHILD_BLOB_ID,
      urlId = CHILD_BLOB_ID,
      declaration =
        RcBinaryData(
          FIELD_PARAMETER_ID,
          RcBinaryData.TYPE_RC_DOC,
          0,
          RcDocumentCodec.encode(childDoc("replacement")),
        ),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseUrlDeclarationAnEmptyMacroLoopDrops() {
    val alternateUrl = RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_CHILD_BLOB_ID
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = null,
      urlId = URL_TEXT_ID,
      declaration = RcTextData(URL_TEXT_ID, alternateUrl),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseBlobAReferencedBlockReplacesWhenIncluded() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    assertInlinesOnlyTheStaticSibling(
      urlId = URL_TEXT_ID,
      declarations =
        listOf(
          RcReferencedOperations(REFERENCED_BLOB_BLOCK),
          blob(CHILD_BLOB_ID, "included"),
          end,
          blob(CHILD_BLOB_ID, "raw"),
          RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
          RcIncludeReferencedOperations(REFERENCED_BLOB_BLOCK),
        ),
    )
  }

  private fun assertInlinesOnlyTheStaticSibling(
    loopTargetId: Int?,
    urlId: Int,
    declaration: RcOperation,
  ) {
    assertInlinesOnlyTheStaticSibling(
      urlId,
      listOf(
        blob(CHILD_BLOB_ID, "initial"),
        blob(OTHER_CHILD_BLOB_ID, "redirected"),
        RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
        RcIdList(LOOP_IDS, listOfNotNull(loopTargetId)),
        RcMacroForEach(LOOP_IDS, FIELD_PARAMETER_ID),
        declaration,
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )
  }

  private fun assertInlinesOnlyTheStaticSibling(urlId: Int, declarations: List<RcOperation>) {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val embeddingId = PARENT_FIELD_ID
    val parent =
      RcDocument(
        childDoc().header,
        declarations +
          listOf(
            blob(SIBLING_BLOB_ID, "static sibling"),
            RcRootLayout(PARENT_ROOT_ID),
            RcDocLayout(embeddingId, -1, urlId),
            end,
            RcDocLayout(SIBLING_DOC_ID, -1, SIBLING_BLOB_ID),
            end,
            end,
          ),
      )

    val transformed = parent.inlineEmbeddedDocuments()

    assertEquals(
      listOf(embeddingId),
      transformed.operations.filterIsInstance<RcDocLayout>().map { it.componentId },
    )
    assertTrue(transformed.operations.any { it is RcBoxLayout && it.componentId == SIBLING_DOC_ID })
    assertEquals(declarations, transformed.operations.take(declarations.size))
  }

  private fun blob(id: Int, label: String) =
    RcBinaryData(id, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(childDoc(label)))

  @Test
  fun inlinesBesideAMacroCallTheLinkerRefuses() {
    val macroBody =
      RcWireWriter()
        .apply { RcDocumentCodec.encodeOperation(this, RcTextData(MACRO_TEXT_ID, "macro")) }
        .toByteArray()
    val unresolvedCall =
      listOf(
        RcMacroDefine(FIELD_MACRO_ID, emptyList(), macroBody),
        RcMacroCall(MISSING_MACRO_ID, emptyList()),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    val embedding = parentDoc(RcDocumentCodec.encode(childDoc()))
    val parent = embedding.copy(operations = unresolvedCall + embedding.operations)

    val inlined = parent.inlineEmbeddedDocuments()

    assertTrue(inlined.operations.none { it is RcDocLayout })
    assertEquals(
      embedding.operations.filterIsInstance<RcBinaryData>(),
      inlined.operations.filterIsInstance<RcBinaryData>(),
    )
  }

  @Test
  fun leavesAChildUninlinedWhenItsActionRewritesItsNestedUrl() {
    val parent =
      parentEmbedding(
        childRewritingItsNestedUrl(
          RcValueStringChangeAction(NESTED_URL_TEXT_ID, OTHER_NESTED_URL_TEXT_ID),
        ),
      )

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun leavesAChildUninlinedWhenItsTextInputEditsItsNestedUrl() {
    val field = RcTextInputLayout(CHILD_FIELD_ID, -1, NESTED_URL_TEXT_ID, emptyList())
    val parent =
      parentEmbedding(childRewritingItsNestedUrl(field, RcNoArg(RcOpcodes.CONTAINER_END)))

    assertEquals(parent.operations, parent.inlineEmbeddedDocuments().operations)
  }

  @Test
  fun keepsThePrefixedBlobWhenARawDeclarationShadowsTheDirectBlob() {
    val child = RcDocumentCodec.encode(childDoc())
    val original = parentDoc(child, mode = RcMapRcDocVariables.MAP_REVERSE)
    val contentStart = original.operations.indexOfFirst { it is RcLayoutContent } + 1
    val declarations =
      listOf(
        RcBinaryData(CHILD_BLOB_ID, RcBinaryData.TYPE_RAW, 0, byteArrayOf()),
        RcTextData(CHILD_BLOB_ID, RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_CHILD_BLOB_ID),
        RcBinaryData(OTHER_CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, child),
        RcBinaryData(SIBLING_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, child),
      )
    val sibling =
      listOf(
        RcDocLayout(SIBLING_DOC_ID, -1, SIBLING_BLOB_ID),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    val operations =
      original.operations.take(1) +
        declarations +
        original.operations.subList(1, contentStart) +
        sibling +
        original.operations.drop(contentStart)

    val inlined = original.copy(operations = operations).inlineEmbeddedDocuments()

    assertEquals(
      listOf(CHILD_BLOB_ID),
      inlined.operations.filterIsInstance<RcDocLayout>().map { it.urlId },
    )
    assertEquals(
      listOf(CHILD_BLOB_ID, OTHER_CHILD_BLOB_ID),
      inlined.operations.filterIsInstance<RcBinaryData>().map { it.id },
    )
  }

  @Test
  fun keepsEveryInlineBlobADerivedUrlCanReach() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val leaf = RcDocumentCodec.encode(childDoc())
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
        operations =
          listOf(
            RcBinaryData(CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, leaf),
            RcBinaryData(OTHER_CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, leaf),
            RcTextData(URL_PREFIX_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX),
            RcTextData(URL_TEXT_ID, "$CHILD_BLOB_ID"),
            RcTextMerge(MERGED_URL_TEXT_ID, URL_PREFIX_TEXT_ID, URL_TEXT_ID),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = MERGED_URL_TEXT_ID),
            end,
            RcDocLayout(componentId = 11, animationId = -1, urlId = OTHER_CHILD_BLOB_ID),
            end,
            end,
            end,
          ),
      )

    val blobIds =
      parent.inlineEmbeddedDocuments().operations.filterIsInstance<RcBinaryData>().map { it.id }

    assertEquals(listOf(CHILD_BLOB_ID, OTHER_CHILD_BLOB_ID), blobIds)
  }

  @Test
  fun aMissingNestedEmbeddedBlobDoesNotResolveAgainstTheParent() {
    val nested = childRewritingItsNestedUrl()
    val child = nested.copy(operations = nested.operations.filterNot { it is RcBinaryData })
    val parent = parentEmbedding(child)
    val unrelated =
      RcBinaryData(
        NESTED_BLOB_ID,
        RcBinaryData.TYPE_RC_DOC,
        0,
        RcDocumentCodec.encode(childDoc("unrelated")),
      )
    val source = parent.copy(operations = listOf(unrelated) + parent.operations)

    assertEquals(source.operations, source.inlineEmbeddedDocuments().operations)
  }

  /**
   * A child embedding its own blob through the URL text [NESTED_URL_TEXT_ID], beside a second blob
   * that [writer] can switch that URL to.
   */
  private fun childRewritingItsNestedUrl(vararg writer: RcOperation): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val leaf = RcDocumentCodec.encode(childDoc())
    return RcDocument(
      header = childDoc().header,
      operations =
        listOf(
          RcBinaryData(NESTED_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, leaf),
          RcBinaryData(OTHER_NESTED_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, leaf),
          RcTextData(NESTED_URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + NESTED_BLOB_ID),
          RcTextData(
            OTHER_NESTED_URL_TEXT_ID,
            RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_NESTED_BLOB_ID,
          ),
          RcRootLayout(componentId = 1),
          RcLayoutContent(componentId = 2),
        ) +
          writer +
          listOf(
            RcDocLayout(componentId = NESTED_DOC_ID, animationId = -1, urlId = NESTED_URL_TEXT_ID),
            end,
            end,
            end,
          ),
    )
  }

  /** A parent embedding [child] from its inline blob [CHILD_BLOB_ID]. */
  private fun parentEmbedding(child: RcDocument): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    return RcDocument(
      header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100),
      operations =
        listOf(
          RcBinaryData(CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(child)),
          RcRootLayout(componentId = 1),
          RcLayoutContent(componentId = 2),
          RcDocLayout(componentId = 10, animationId = -1, urlId = CHILD_BLOB_ID),
          end,
          end,
          end,
        ),
    )
  }

  @Test
  fun preservesChildRootModifiersWhenInlining() {
    val childWithRootPadding =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40),
        operations =
          listOf(
            RcRootLayout(componentId = 1),
            RcPaddingModifier(
              left = RcFloatWord.literal(12f),
              top = RcFloatWord.literal(8f),
              right = RcFloatWord.literal(12f),
              bottom = RcFloatWord.literal(8f),
            ),
            RcLayoutContent(componentId = 2),
            RcBoxLayout(
              componentId = 3,
              animationId = -1,
              horizontalPositioning = 0,
              verticalPositioning = 0,
            ),
            RcLayoutContent(componentId = 4),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val childBytes = RcDocumentCodec.encode(childWithRootPadding)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments()
    assertFalse(inlined.operations.any { it is RcDocLayout })
    assertTrue(
      inlined.operations.any {
        it is RcPaddingModifier &&
          it.left == RcFloatWord.literal(12f) &&
          it.top == RcFloatWord.literal(8f)
      },
      "Expected child RootLayout padding modifier to be preserved in inlined document",
    )
    assertNotNull(RcLayoutTree.build(RcDocumentLinker.link(inlined)))
  }

  @Test
  fun allocatedChildIdsStayWithin22BitResourceIdSpace() {
    val childWithFloatRef =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40),
        operations =
          listOf(
            RcFloatConstant(id = 45, value = RcFloatWord.literal(64f)),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcBoxLayout(
              componentId = 3,
              animationId = -1,
              horizontalPositioning = 0,
              verticalPositioning = 0,
            ),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00000 or 45)),
            RcLayoutContent(componentId = 4),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val childBytes = RcDocumentCodec.encode(childWithFloatRef)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments()
    val floatDecl = inlined.operations.filterIsInstance<RcFloatConstant>().single()
    assertTrue(
      floatDecl.id in 42 until 0x003fffff,
      "Expected allocated float id to stay within 22-bit resource ID space, got ${floatDecl.id}",
    )
    val widthRef =
      inlined.operations.filterIsInstance<RcWidthModifier>().firstNotNullOf {
        it.value.referencedId
      }
    assertEquals(floatDecl.id, widthRef)
  }

  @Test
  fun preservesComponentValueBindingsToChildRootAndContentIds() {
    val childWithBindings =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40),
        operations =
          listOf(
            RcComponentValue(type = 0, componentId = 1, valueId = 60),
            RcComponentValue(type = 1, componentId = 2, valueId = 61),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcBoxLayout(
              componentId = 3,
              animationId = -1,
              horizontalPositioning = 0,
              verticalPositioning = 0,
            ),
            RcLayoutContent(componentId = 4),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val childBytes = RcDocumentCodec.encode(childWithBindings)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments()
    val bindings = inlined.operations.filterIsInstance<RcComponentValue>()
    assertEquals(2, bindings.size)
    val componentIds = inlined.operations.mapNotNull { it.declaredComponentId() }.toSet()
    for (binding in bindings) {
      assertTrue(
        binding.componentId in componentIds,
        "Expected RcComponentValue binding componentId ${binding.componentId} to exist in $componentIds",
      )
    }
    assertEquals(10, bindings[0].componentId)
  }

  @Test
  fun stripsUnmappedChildNamedVariablesToProtectParentNamespace() {
    val childBytes = RcDocumentCodec.encode(childDoc("child-default"))
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcTextData(id = 42, text = "parent-title"),
            RcNamedVariable(id = 42, type = RcNamedVariable.STRING_TYPE, name = "USER:label"),
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments()
    val namedVars =
      inlined.operations.filterIsInstance<RcNamedVariable>().filter { it.name == "USER:label" }
    assertEquals(1, namedVars.size, "Expected unmapped child RcNamedVariable to be stripped")
    assertEquals(42, namedVars.single().id, "Expected parent's RcNamedVariable id to be preserved")
    assertTrue(
      inlined.operations.filterIsInstance<RcTextData>().any { it.text == "child-default" },
      "Expected child's default text constant to remain",
    )
  }

  @Test
  fun preservesExpressionOperatorsAndSystemVariablesWhenInlining() {
    val continuousSecWord = RcFloatWord(0x7fc00000 or 1) // RcSystemVariables.CONTINUOUS_SEC = 1
    val addOperatorWord = RcFloatWord(0x7ff10001) // RcFloatExpressionEvaluator.OFFSET + 1 (ADD)
    val childWithExpr =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40),
        operations =
          listOf(
            RcFloatConstant(id = 45, value = RcFloatWord.literal(10f)),
            RcFloatExpression(
              id = 46,
              expression =
                listOf(continuousSecWord, RcFloatWord(0x7fc00000 or 45), addOperatorWord),
              animation = null,
            ),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcBoxLayout(
              componentId = 3,
              animationId = -1,
              horizontalPositioning = 0,
              verticalPositioning = 0,
            ),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00000 or 46)),
            RcLayoutContent(componentId = 4),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val childBytes = RcDocumentCodec.encode(childWithExpr)
    val parent =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 80),
        operations =
          listOf(
            RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = childBytes),
            RcRootLayout(componentId = 1),
            RcLayoutContent(componentId = 2),
            RcDocLayout(componentId = 10, animationId = -1, urlId = 50),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )

    val inlined = parent.inlineEmbeddedDocuments()
    val expr = inlined.operations.filterIsInstance<RcFloatExpression>().single()
    val floatDecl = inlined.operations.filterIsInstance<RcFloatConstant>().single()
    // System variable CONTINUOUS_SEC (id 1) must NOT be remapped to docOp.componentId (10).
    assertEquals(continuousSecWord, expr.expression[0])
    // Child float resource 45 must be remapped to floatDecl.id.
    assertEquals(floatDecl.id, expr.expression[1].referencedId)
    // Arithmetic operator ADD (0x7ff10001) must remain untouched.
    assertEquals(addOperatorWord, expr.expression[2])
  }

  private companion object {
    const val CHILD_FIELD_ID = 3
    const val FIELD_MACRO_ID = 9
    const val MISSING_MACRO_ID = 99
    const val MACRO_TEXT_ID = 101
    const val FORWARDED_TEXT_ID = 42
    const val MACRO_FIELD_ID = 51
    const val FIELD_PARAMETER_ID = 100
    const val LOOP_IDS = 102
    const val REFERENCED_BLOB_BLOCK = 103
    const val PARENT_ROOT_ID = 1
    const val CHILD_BLOB_ID = 50
    const val OTHER_CHILD_BLOB_ID = 82
    const val SIBLING_BLOB_ID = 83
    const val SIBLING_DOC_ID = 11
    const val URL_TEXT_ID = 61
    const val PARENT_FIELD_ID = 12
    const val URL_PREFIX_TEXT_ID = 62
    const val MERGED_URL_TEXT_ID = 63
    const val NESTED_DOC_ID = 20
    const val NESTED_BLOB_ID = 60
    const val OTHER_NESTED_BLOB_ID = 64
    const val NESTED_URL_TEXT_ID = 70
    const val OTHER_NESTED_URL_TEXT_ID = 71
  }
}
