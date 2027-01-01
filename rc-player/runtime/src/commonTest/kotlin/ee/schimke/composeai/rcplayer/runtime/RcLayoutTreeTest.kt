package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsiblePriorityModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcCustomProperty
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTouchCancelModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

val RcLayoutTreeTest by testSuite {
  test("custom copy keeps remote children and the original destructuring contract") {
    val modifiers = RcLayoutModifiers()
    val child = RcLayoutNode.Custom(RcCustomLayout(2, 0, 50, emptyList()), modifiers)
    val parent =
      RcLayoutNode.Custom(RcCustomLayout(1, 0, 50, emptyList()), modifiers, listOf(child))
    val copied = parent.copy(operation = parent.operation.copy(componentId = 3))
    assertEquals(listOf(child), copied.children)
    val (operation, copiedModifiers) = copied
    assertEquals(3, operation.componentId)
    assertEquals(modifiers, copiedModifiers)
  }

  test("empty box retains its identity and modifiers without inventing content") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcBoxLayout(2, 20, 1, 4),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)),
          ends = 2,
        ),
      )
    val box = assertIs<RcLayoutNode.Box>(root.children.single())
    assertEquals(2, box.componentId)
    assertEquals(20, box.animationId)
    assertEquals(40f, box.modifiers.width?.value?.value)
    assertNull(box.content)
  }

  test("a box cannot silently discard children outside its content") {
    assertFailsWith<RcLayoutException> {
      treeOf(RcRootLayout(1), RcBoxLayout(2, 20, 1, 4), RcBoxLayout(3, 30, 1, 4), ends = 3)
    }
  }

  test("retains custom components and their layout modifiers") {
    val custom =
      RcCustomLayout(
        componentId = 3,
        animationId = 30,
        configId = 40,
        properties = listOf(RcCustomProperty.int(1, 7)),
      )
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          custom,
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          ends = 3,
        ),
      )

    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val node = assertIs<RcLayoutNode.Custom>(content.children.single())
    assertEquals(custom, node.operation)
    assertEquals(RcDimensionType.EXACT, node.modifiers.width?.type)
    assertEquals(20f, node.modifiers.width?.value?.value)
  }

  test("validates nested component value targets and conflicting outputs") {
    // CoreDocument discovers ComponentValue recursively, including inside CanvasOperations.
    requireNotNull(
      treeOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcComponentValue(RcComponentValue.WIDTH, componentId = 3, valueId = 90),
        ends = 4,
      ),
    )
    // AndroidX skips a value naming no component rather than rejecting the document; RemoteSlider
    // writes one with component 0 ahead of its root.
    requireNotNull(
      treeOf(
        RcComponentValue(RcComponentValue.WIDTH, componentId = 0, valueId = 91),
        RcRootLayout(1),
        RcComponentValue(RcComponentValue.WIDTH, componentId = 404, valueId = 90),
        ends = 1,
      ),
    )
    assertFailsWith<RcLayoutException> {
      treeOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcComponentValue(RcComponentValue.WIDTH, componentId = 1, valueId = 90),
        RcComponentValue(RcComponentValue.HEIGHT, componentId = 2, valueId = 90),
        ends = 2,
      )
    }
  }

  test("retains ripple in paint decorator wire order") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcRippleModifier,
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(listOf(RcRippleModifier), canvas.modifiers.paintDecorators)
  }

  test("preserves click actions as an immutable modifier block") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcClickModifier,
          RcHostAction(77),
          RcNoArg(RcOpcodes.CONTAINER_END),
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(
      RcHostAction(77),
      assertIs<RcLinkedNode.Operation>(canvas.modifiers.clicks.single().children.single())
        .operation,
    )
  }

  /**
   * Where the first click or touch handler sits among the component's direct operations: an offset
   * before it moves where the component is pressed, one after it does not
   * (`interactivity_click_before_and_after_offset`).
   */
  test("records how many operations precede the first press handler") {
    fun handlerPosition(vararg modifiers: ee.schimke.composeai.rcplayer.protocol.RcOperation) =
      assertIs<RcLayoutNode.Box>(
          requireNotNull(
              treeOf(RcRootLayout(1), RcBoxLayout(2, 20, 1, 4), *modifiers, ends = 2),
            )
            .children
            .single(),
        )
        .modifiers
        .pressHandlerPosition
    val offset = RcOffsetModifier(RcFloatWord.literal(50f), RcFloatWord.literal(20f))
    val width = RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f))
    val end = RcNoArg(RcOpcodes.CONTAINER_END)

    assertEquals(1, handlerPosition(width, RcClickModifier, RcHostAction(1), end, offset))
    assertEquals(2, handlerPosition(offset, width, RcClickModifier, RcHostAction(1), end))
    assertEquals(
      1,
      handlerPosition(width, RcTouchDownModifier, RcHostAction(1), end, offset),
      "a touch handler is a press handler too",
    )
    assertEquals(
      0,
      handlerPosition(
        RcMultiClickModifier(RcMultiClickType.LONG),
        RcHostAction(1),
        end,
        offset,
        RcClickModifier,
        RcHostAction(2),
        end,
      ),
      "the first handler decides",
    )
    assertNull(handlerPosition(width, offset))
  }

  test("preserves scroll touch expression as an immutable modifier block") {
    val touch =
      RcTouchExpression(
        id = 41,
        defaultValue = RcFloatWord.literal(0f),
        min = RcFloatWord.literal(0f),
        max = RcFloatWord.literal(100f),
        velocityId = RcFloatWord.literal(Float.NaN),
        touchEffects = 0,
        expression = emptyList(),
        stopMode = RcTouchExpression.STOP_INSTANTLY,
        stopSpec = emptyList(),
        easingSpec = emptyList(),
      )
    val scroll =
      RcScrollModifier(
        RcScrollModifier.VERTICAL,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(100f),
        RcFloatWord.literal(0f),
      )
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          scroll,
          touch,
          RcNoArg(RcOpcodes.CONTAINER_END),
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(scroll, canvas.modifiers.scrolls.single().operation)
    assertEquals(
      touch,
      assertIs<RcLinkedNode.Operation>(canvas.modifiers.scrolls.single().children.single())
        .operation,
    )
  }

  /**
   * `padding -> verticalScroll -> padding -> horizontalScroll`: both scrolls are kept, each at its
   * place in the chain, as AndroidX's compositional measure applies each. The deprecated single
   * fields still name the last.
   */
  test("keeps every scroll modifier at its place in the chain") {
    fun scroll(direction: Int) =
      RcScrollModifier(
        direction,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(100f),
        RcFloatWord.literal(0f),
      )
    fun padding() =
      RcPaddingModifier(
        RcFloatWord.literal(1f),
        RcFloatWord.literal(1f),
        RcFloatWord.literal(1f),
        RcFloatWord.literal(1f),
      )
    val vertical = scroll(RcScrollModifier.VERTICAL)
    val horizontal = scroll(RcScrollModifier.HORIZONTAL)
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcBoxLayout(2, 20, 1, 4),
          padding(),
          vertical,
          RcNoArg(RcOpcodes.CONTAINER_END),
          padding(),
          horizontal,
          RcNoArg(RcOpcodes.CONTAINER_END),
          ends = 2,
        ),
      )
    val box = assertIs<RcLayoutNode.Box>(root.children.single())

    assertEquals(listOf(vertical, horizontal), box.modifiers.scrolls.map { it.operation })
    assertEquals(listOf(1, 2), box.modifiers.scrollPositions)
    @Suppress("DEPRECATION")
    assertEquals(horizontal to 2, box.modifiers.scroll?.operation to box.modifiers.scrollPosition)
  }

  test("extracts marquee as an immutable modifier") {
    val marquee =
      RcMarqueeModifier(
        iterations = 3,
        animationMode = 1,
        repeatDelayMillis = RcFloatWord.literal(250f),
        initialDelayMillis = RcFloatWord.literal(500f),
        spacing = RcFloatWord.literal(12f),
        velocity = RcFloatWord.literal(40f),
      )
    val root =
      requireNotNull(
        treeOf(RcRootLayout(1), RcLayoutContent(2), RcCanvasLayout(3, 30), marquee, ends = 3),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(marquee, canvas.modifiers.marquee)
  }

  test("preserves touch lifecycle actions in wire order") {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcTouchDownModifier,
          RcHostAction(71),
          end,
          RcTouchUpModifier,
          RcHostAction(72),
          end,
          RcTouchCancelModifier,
          RcHostAction(73),
          end,
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(
      listOf(RcTouchActionType.DOWN, RcTouchActionType.UP, RcTouchActionType.CANCEL),
      canvas.modifiers.touchActions.map { it.type },
    )
    assertEquals(
      listOf(71, 72, 73),
      canvas.modifiers.touchActions.map {
        assertIs<RcHostAction>(assertIs<RcLinkedNode.Operation>(it.children.single()).operation)
          .actionId
      },
    )
  }

  test("preserves multi click actions in wire order") {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcMultiClickModifier(RcMultiClickType.SINGLE),
          RcHostAction(71),
          end,
          RcMultiClickModifier(RcMultiClickType.LONG),
          RcHostAction(72),
          end,
          RcMultiClickModifier(RcMultiClickType.DOUBLE),
          RcHostAction(73),
          end,
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(
      listOf(RcClickActionType.SINGLE, RcClickActionType.LONG, RcClickActionType.DOUBLE),
      canvas.modifiers.clicks.map { it.type },
    )
    assertEquals(
      listOf(71, 72, 73),
      canvas.modifiers.clicks.map {
        assertIs<RcHostAction>(assertIs<RcLinkedNode.Operation>(it.children.single()).operation)
          .actionId
      },
    )
  }

  test("a click is positioned by the operations before it") {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val side = RcFloatWord.literal(4f)
    val padding = RcPaddingModifier(side, side, side, side)
    val canvasAnimationId = 30
    val actionId = 71
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, canvasAnimationId),
          RcClickModifier,
          RcHostAction(actionId),
          end,
          padding,
          RcClickModifier,
          end,
          padding,
          RcClickModifier,
          end,
          ends = 3,
        ),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(listOf(0, 1, 2), canvas.modifiers.clicks.map { it.position })
  }

  test("copying a click keeps its position") {
    val click =
      RcClickActionBlock(emptyList(), RcClickActionType.CLICK, position = 3, scrollsBefore = 1)

    val copied = click.copy(type = RcClickActionType.SINGLE)

    assertEquals(3, copied.position)
    assertEquals(1, copied.scrollsBefore)
  }

  test("clicks that differ only in their place are not equal") {
    fun clickAt(position: Int, scrollsBefore: Int) =
      RcClickActionBlock(emptyList(), RcClickActionType.CLICK, position, scrollsBefore)

    val click = clickAt(position = 0, scrollsBefore = 0)

    assertNotEquals(click, clickAt(position = 1, scrollsBefore = 0))
    assertNotEquals(click, clickAt(position = 0, scrollsBefore = 1))
  }

  test("extracts accessibility modifiers in wire order") {
    val first =
      RcAccessibilitySemantics(10, RcAccessibilitySemantics.ROLE_BUTTON, 11, 12, 0, true, false)
    val second =
      RcAccessibilitySemantics(20, RcAccessibilitySemantics.ROLE_IMAGE, 21, 22, 2, false, false)
    val root =
      requireNotNull(
        treeOf(RcRootLayout(1), RcLayoutContent(2), RcCanvasLayout(3, 30), first, second, ends = 3),
      )
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())

    assertEquals(listOf(first, second), canvas.modifiers.accessibility)
  }

  test("preserves and evaluates layout compute as an immutable modifier block") {
    val operations =
      listOf(
        RcDynamicFloatList(42, RcFloatWord.literal(6f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        RcLayoutCompute(RcLayoutCompute.MEASURE, boundsId = 42, animateChanges = false),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(2f), RcFloatWord.literal(37f)),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(3f), RcFloatWord.literal(19f)),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    val document = RcDocument(header, operations)
    val root = requireNotNull(RcLayoutTree.build(RcDocumentLinker.link(document)))
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())
    val block = canvas.modifiers.layoutComputes.single()

    assertEquals(RcLayoutCompute.MEASURE, block.operation.type)
    assertEquals(2, block.children.size)
    assertContentEquals(
      floatArrayOf(4f, 5f, 37f, 19f, 100f, 80f),
      RcPlayerState(document)
        .evaluateLayoutCompute(block, floatArrayOf(4f, 5f, 20f, 10f, 100f, 80f)),
    )
  }

  test("extracts align by as typed child layout metadata") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcAlignByModifier(RcFloatWord(0x7fc00001), flags = 5),
          ends = 3,
        ),
      )

    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(content.children.single())
    assertEquals(RcAlignByModifier.FIRST_BASELINE_ID, canvas.modifiers.alignBy?.line?.referencedId)
    assertEquals(5, canvas.modifiers.alignBy?.flags)
  }

  test("extracts collapsible priority from a child without mutating the tree") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          RcCollapsiblePriorityModifier(
            RcCollapsiblePriorityModifier.HORIZONTAL,
            RcFloatWord.literal(12f),
          ),
          ends = 5,
        ),
      )

    val outerContent = assertIs<RcLayoutNode.Content>(root.children.single())
    val row = assertIs<RcLayoutNode.CollapsibleRow>(outerContent.children.single())
    val child = assertIs<RcLayoutNode.Canvas>(row.content.children.single())
    assertEquals(12f, child.modifiers.collapsiblePriority?.priority?.value)
  }

  test("links flow as an immutable layout container") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFlowLayout(3, 30, 6, 2, RcFloatWord.literal(8f), 4, 3),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          ends = 5,
        ),
      )

    val outerContent = assertIs<RcLayoutNode.Content>(root.children.single())
    val flow = assertIs<RcLayoutNode.Flow>(outerContent.children.single())
    assertEquals(4, flow.operation.maxItemsInEachRow)
    assertEquals(3, flow.operation.maxLines)
    assertIs<RcLayoutNode.Canvas>(flow.content.children.single())
  }

  test("links state layout and its child states") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcStateLayout(3, 30, 1, 4, 51),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          ends = 5,
        ),
      )

    val outerContent = assertIs<RcLayoutNode.Content>(root.children.single())
    val state = assertIs<RcLayoutNode.State>(outerContent.children.single())
    assertEquals(51, state.operation.indexId)
    assertIs<RcLayoutNode.Canvas>(state.content.children.single())
  }

  test("extracts modifiers content and canvas paint without mutating the linked tree") {
    val operations =
      listOf(
        RcRootLayout(1),
        RcBoxLayout(2, 20, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
        RcPaddingModifier(
          RcFloatWord.literal(1f),
          RcFloatWord.literal(2f),
          RcFloatWord.literal(3f),
          RcFloatWord.literal(4f),
        ),
        RcPaddingModifier(
          RcFloatWord.literal(5f),
          RcFloatWord.literal(6f),
          RcFloatWord.literal(7f),
          RcFloatWord.literal(8f),
        ),
        RcLayoutContent(3),
        RcCanvasLayout(4, 40),
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcNoArg(RcOpcodes.MATRIX_SAVE),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    val linked = RcDocumentLinker.link(RcDocument(header, operations))

    val root = requireNotNull(RcLayoutTree.build(linked))
    val box = assertIs<RcLayoutNode.Box>(root.children.single())
    val canvas = assertIs<RcLayoutNode.Canvas>(assertNotNull(box.content).children.single())

    assertEquals(100f, box.modifiers.width?.value?.value)
    assertEquals(listOf(1f, 5f), box.modifiers.padding.map { it.left.value })
    assertEquals(
      RcOpcodes.MATRIX_SAVE,
      assertIs<RcLinkedNode.Operation>(requireNotNull(canvas.canvasOperations).single())
        .operation
        .opcode,
    )
    assertEquals(operations, linked.source.operations)
  }

  test("lays out direct layout children as a containers content") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcColumnLayout(2, 20, 0, 0, RcFloatWord.literal(0f)),
          RcImageLayout(3, 30, 42, 4, RcFloatWord.literal(1f)),
          ends = 3,
        ),
      )
    val column = assertIs<RcLayoutNode.Column>(root.children.single())

    assertEquals(3, column.content.children.single().componentId)
    assertEquals(2, column.content.componentId)
  }

  test("treats direct operations as canvas content without a canvas operations wrapper") {
    val root = requireNotNull(treeOf(RcRootLayout(1), RcNoArg(RcOpcodes.MATRIX_SAVE), ends = 1))

    assertEquals(
      listOf(RcOpcodes.MATRIX_SAVE, RcOpcodes.DRAW_CONTENT),
      requireNotNull(root.canvasOperations).map {
        assertIs<RcLinkedNode.Operation>(it).operation.opcode
      },
    )
  }

  test("promotes canvas operations from layout content to its component") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcBoxLayout(2, 20, 1, 4),
          RcLayoutContent(3),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcNoArg(RcOpcodes.MATRIX_SAVE),
          ends = 4,
        ),
      )
    val box = assertIs<RcLayoutNode.Box>(root.children.single())

    assertEquals(
      RcOpcodes.MATRIX_SAVE,
      assertIs<RcLinkedNode.Operation>(requireNotNull(box.canvasOperations).single())
        .operation
        .opcode,
    )
  }

  test("rejects missing content and duplicate ids but keeps first required dimension") {
    assertFailsWith<RcLayoutException> {
      treeOf(RcRootLayout(1), RcStateLayout(2, 20, 1, 4, 40), ends = 2)
    }
    val repeatedDimensions =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcCanvasLayout(2, 20),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(10f)),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          ends = 2,
        ),
      )
    assertEquals(
      10f,
      assertIs<RcLayoutNode.Canvas>(repeatedDimensions.children.single())
        .modifiers
        .width
        ?.value
        ?.value,
    )
    assertFailsWith<RcLayoutException> {
      treeOf(RcRootLayout(1), RcLayoutContent(2), RcCanvasLayout(2, 20), ends = 3)
    }
  }

  /**
   * AndroidX writes every `LayoutComponentContent` with -1, its "no id", and never checks ids for
   * uniqueness: `interactivity_click_before_and_after_offset` has three content wrappers at -1. Ids
   * a document can name stay unique.
   */
  test("content wrappers may share the unset id while named ids stay unique") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(-2),
          RcColumnLayout(-3, -1, 0, 0, RcFloatWord.literal(0f)),
          RcLayoutContent(-1),
          RcBoxLayout(-4, -1, 1, 4),
          RcLayoutContent(-1),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcBoxLayout(-5, -1, 1, 4),
          RcLayoutContent(-1),
          ends = 5,
        ),
      )
    val column = assertIs<RcLayoutNode.Column>(root.children.single())
    assertEquals(listOf(-4, -5), column.content.children.map { it.componentId })

    assertFailsWith<RcLayoutException> {
      treeOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, -1, 1, 4),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcBoxLayout(3, -1, 1, 4),
        ends = 3,
      )
    }
  }

  /**
   * AndroidX lays out only a `RootLayoutComponent`. A component with no root around it is never
   * measured, so the document has no layout tree but still plays (`text_style_and_layout_text`,
   * `wire_component_value_and_custom_layout`).
   */
  test("a layout component outside a root leaves the document without a layout tree") {
    assertNull(treeOf(RcCustomLayout(30, 0, 1, emptyList()), RcRippleModifier, ends = 1))
    assertNull(treeOf(RcBoxLayout(2, -1, 1, 4), RcLayoutContent(3), ends = 2))
  }

  test("retains leaf layout content ids for component values") {
    val coreText =
      RcCoreText(
        42,
        listOf(
          RcTextStyleProperty.IntValue(1, 3),
          RcTextStyleProperty.IntValue(4, 0xff000000.toInt()),
        ),
      )
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          coreText,
          RcLayoutContent(4),
          RcComponentValue(RcComponentValue.WIDTH, componentId = 4, valueId = 90),
          ends = 4,
        ),
      )

    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    assertEquals(4, assertIs<RcLayoutNode.CoreText>(content.children.single()).contentComponentId)
  }

  test("resolves immutable text style inheritance before core text rendering") {
    val parent =
      RcTextStyle(
        listOf(
          RcTextStyleProperty.IntValue(1, 100),
          RcTextStyleProperty.IntValue(3, 0xffff0000.toInt()),
          RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(18f)),
        ),
      )
    val child =
      RcTextStyle(
        listOf(
          RcTextStyleProperty.IntValue(1, 101),
          RcTextStyleProperty.IntValue(24, 100),
          RcTextStyleProperty.FloatValue(7, RcFloatWord.literal(700f)),
        ),
      )
    val core =
      RcCoreText(
        textId = 7,
        properties =
          listOf(
            RcTextStyleProperty.IntValue(1, 3),
            RcTextStyleProperty.IntValue(2, 30),
            RcTextStyleProperty.IntValue(24, 101),
            RcTextStyleProperty.IntValue(3, 0xff0000ff.toInt()),
          ),
      )
    val root =
      requireNotNull(treeOf(parent, child, RcRootLayout(1), RcLayoutContent(2), core, ends = 3))
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val text = assertIs<RcLayoutNode.CoreText>(content.children.single())

    assertEquals(
      0xff0000ff.toInt(),
      text.resolvedStyle
        .filterIsInstance<RcTextStyleProperty.IntValue>()
        .single { it.id == 3 }
        .value,
    )
    assertEquals(
      18f,
      text.resolvedStyle
        .filterIsInstance<RcTextStyleProperty.FloatValue>()
        .single { it.id == 5 }
        .value
        .value,
    )
    assertEquals(
      700f,
      text.resolvedStyle
        .filterIsInstance<RcTextStyleProperty.FloatValue>()
        .single { it.id == 7 }
        .value
        .value,
    )
  }

  test("accepts alpha16 core text without optional component or animation ids") {
    val core =
      RcCoreText(
        textId = 7,
        properties = listOf(RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(18f))),
      )

    val root = requireNotNull(treeOf(RcRootLayout(1), RcLayoutContent(2), core, ends = 3))
    val content = assertIs<RcLayoutNode.Content>(root.children.single())
    val text = assertIs<RcLayoutNode.CoreText>(content.children.single())

    assertEquals(-1, text.operation.componentId)
    assertEquals(-1, text.operation.animationId)
    assertEquals(core.properties, text.resolvedStyle)
  }

  test("text input layout builds as start top box") {
    val root =
      requireNotNull(
        treeOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextData(58, "hello"),
          RcTextInputLayout(10, -1, 58, inputFlags = 1),
          RcLayoutContent(11),
          RcTextLayout(
            componentId = 12,
            animationId = -1,
            textId = 58,
            color = 0xff000000.toInt(),
            fontSize = RcFloatWord.literal(16f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
            fontFamilyId = -1,
            textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
            overflow = RcTextLayout.OVERFLOW_CLIP,
            maxLines = 1,
          ),
          ends = 5,
        ),
      )

    val rootContent = assertIs<RcLayoutNode.Content>(root.children.single())
    val box = assertIs<RcLayoutNode.Box>(rootContent.children.single())
    assertEquals(10, box.operation.componentId)
    assertEquals(RcTextInputLayout.HORIZONTAL_POSITIONING, box.operation.horizontalPositioning)
    assertEquals(RcTextInputLayout.VERTICAL_POSITIONING, box.operation.verticalPositioning)
    val child = assertIs<RcLayoutNode.Text>(box.content?.children?.single())
    assertEquals(12, child.operation.componentId)
  }
}

private val header = RcHeader(RcVersion(1, 0, 0), modern = false)

private fun treeOf(
  vararg operations: ee.schimke.composeai.rcplayer.protocol.RcOperation,
  ends: Int,
) =
  RcLayoutTree.build(
    RcDocumentLinker.link(
      RcDocument(header, operations.toList() + List(ends) { RcNoArg(RcOpcodes.CONTAINER_END) }),
    ),
  )
