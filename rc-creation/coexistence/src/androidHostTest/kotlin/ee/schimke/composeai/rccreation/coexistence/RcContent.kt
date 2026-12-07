@file:Suppress("RestrictedApi", "INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")

package ee.schimke.composeai.rccreation.coexistence

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.RemoteContext
import ee.schimke.composeai.rccreation.common.Utils
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeWriterAdapter
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteArrangement
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clip
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.modifier.visibility
import ee.schimke.composeai.rccreation.compose.shapes.RemoteCircleShape
import ee.schimke.composeai.rccreation.compose.shapes.RemoteRoundedCornerShape
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteFlowRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.RemoteAllStatesLayout
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.layout.remoteComponent
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.onTouchDown
import ee.schimke.composeai.rccreation.compose.modifier.onTouchUp
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.animateRemoteFloatAsState
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.remoteTween
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp

/** The parity content, on rc-players' creation API. [AndroidxContent] is the same text. */
internal object RcContent {
  /**
   * A slider, as a consumer writes one: a canvas whose touch expression moves a value by half a
   * unit per pixel dragged from 30, text made from the value, a bar twice the value wide, and a
   * touch-up that sends the text.
   */
  @Composable
  fun Slider() {
    val value = MutableRemoteFloat.createReserved()
    val label = value.toRemoteStringWithPadding(3, 0, 0)
    RemoteBox(modifier = RemoteModifier.fillMaxSize()) {
      RemoteCanvas(
        modifier =
          RemoteModifier.fillMaxWidth()
            .height(40.rdp)
            .onTouchDown(hostAction("down".rs))
            .onTouchUp(hostAction("set".rs, label))
      ) {
        val state = remoteComposeCreationState
        (state.document as RemoteComposeWriterAdapter).delegate.addTouchExpression(
          Utils.idFromNan(state.getFloatId(value)),
          30f,
          0f,
          100f,
          0f,
          0,
          floatArrayOf(RemoteContext.FLOAT_TOUCH_POS_X, 0.5f, AnimatedFloatExpression.MUL),
          0,
          null,
          null,
        )
        drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(value * 2f, 40f.rf))
      }
    }
  }

  /** A canvas that draws a bar half its own measured width, eased in: a canvas-local expression. */
  @Composable
  fun MeasuredCanvas() {
    RemoteBox(modifier = RemoteModifier.fillMaxSize()) {
      RemoteCanvas(modifier = RemoteModifier.fillMaxWidth().height(40.rdp)) {
        val grown = animateRemoteFloatAsState(width * 0.5f, remoteTween(200))
        drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(grown, height))
      }
    }
  }

  /**
   * The same bar in one branch of a state layout: an animated float that reads a measured size
   * inside a branch.
   */
  @Composable
  fun MeasuredInStateLayout() {
    val mode = RemoteInt.createNamedRemoteInt("mode", 0)
    RemoteBox(modifier = RemoteModifier.fillMaxSize()) {
      RemoteAllStatesLayout(mode, 2, modifier = RemoteModifier.fillMaxSize()) { branch ->
        if (branch == 0) {
          RemoteCanvas(modifier = RemoteModifier.fillMaxWidth().height(40.rdp)) {
            val grown = animateRemoteFloatAsState(width * 0.25f, remoteTween(200))
            drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(grown, height))
          }
        } else {
          RemoteBox(modifier = RemoteModifier.fillMaxWidth().height(20.rdp))
        }
      }
    }
  }

  /** Two texts and a canvas: what a restricted profile writes otherwise (text) and as it is. */
  @Composable
  fun Labelled() {
    RemoteColumn(modifier = RemoteModifier.fillMaxSize()) {
      RemoteText("Title".rs, fontSize = 20.rsp)
      RemoteText("Body".rs)
      RemoteCanvas(modifier = RemoteModifier.fillMaxWidth().height(20.rdp)) {
        drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(width, height))
      }
    }
  }

  /** A flow row, which only AndroidX's experimental profile has an operation for. */
  @Composable
  fun Flowing() {
    RemoteFlowRow(modifier = RemoteModifier.fillMaxSize()) { RemoteText("Body".rs) }
  }

  /** A box that runs a host action when clicked. */
  @Composable
  fun Clickable() {
    RemoteBox(modifier = RemoteModifier.fillMaxSize()) {
      RemoteBox(
        modifier =
          RemoteModifier.fillMaxWidth().height(40.rdp).clickable(hostAction("tap".rs))
      )
    }
  }

  /** A named float two canvases and a box's width read. */
  @Composable
  fun NamedInTwoCanvases() {
    val level = RemoteFloat.createNamedRemoteFloat("level", 10f)
    RemoteColumn(modifier = RemoteModifier.fillMaxSize()) {
      RemoteCanvas(modifier = RemoteModifier.fillMaxWidth().height(20.rdp)) {
        drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(level * 2f, 20f.rf))
      }
      RemoteCanvas(modifier = RemoteModifier.fillMaxWidth().height(20.rdp)) {
        drawRect(RemotePaint(), RemoteOffset(0f.rf, 0f.rf), RemoteSize(level * 3f, 20f.rf))
      }
    }
  }

  /**
   * A named float that starts as its component's measured width, read by text and by a state
   * layout: how a consumer sizes or switches content by the space it is given. It is asked for in
   * a layout, as `remoteComponent()` has to be: the root is not a component it can name.
   */
  @Composable
  fun NamedMeasuredWidth() {
    RemoteColumn(modifier = RemoteModifier.fillMaxSize()) {
      val width = RemoteFloat.createNamedRemoteFloat("measured", remoteComponent().width)
      RemoteText(width.toRemoteStringWithPadding(4, 0, 0))
      RemoteAllStatesLayout(width.isGreaterThanOrEqualTo(200f.rf)) { wide ->
        RemoteText(if (wide) "WIDE".rs else "NARROW".rs)
      }
    }
  }

  /**
   * A column of three texts whose middle child, a clipped box of a named integer's visibility, is
   * hidden: it takes no room and no spacing. [clipped] is whether that child has a rounded clip.
   * [shown] is the named integer's start, above 3 shows the child.
   */
  @Composable
  fun HiddenClipped(clipped: Boolean, shown: Int) {
    RemoteColumn(
      modifier = RemoteModifier.fillMaxSize(),
      verticalArrangement = RemoteArrangement.spacedBy(10.rdp),
    ) {
      val state = RemoteInt.createNamedRemoteInt("poll_state", shown)
      RemoteText("HEAD".rs)
      val visible = state.isGreaterThan(3.ri).toRemoteInt()
      var box = RemoteModifier.fillMaxWidth().visibility(visible)
      if (clipped) box = box.clip(RemoteRoundedCornerShape(12.rdp))
      RemoteColumn(modifier = box.background(0xFF3366FF.toInt().rc)) { RemoteText("MIDDLE".rs) }
      RemoteText("FOOT".rs)
    }
  }

  /** A 40 px box clipped to a circle, with a named integer's visibility on it (1) or on its parent (2). */
  @Composable
  fun CircleClipUnderVisibility(where: Int) {
    val shown = RemoteInt.createNamedRemoteInt("poll_state", 5).isGreaterThan(3.ri).toRemoteInt()
    RemoteBox(
      (if (where == 2) RemoteModifier.visibility(shown) else RemoteModifier).fillMaxSize()
    ) {
      RemoteBox(
        (if (where == 1) RemoteModifier.visibility(shown) else RemoteModifier)
          .size(40.rdp)
          .clip(RemoteCircleShape)
          .background(0xFF3366FF.toInt().rc)
      ) {}
    }
  }
}
