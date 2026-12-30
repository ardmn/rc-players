package ee.schimke.composeai.rcmedia.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.drawExtension
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionInt
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcDrawMedia
import ee.schimke.composeai.rcmedia.RcMediaAge
import ee.schimke.composeai.rcmedia.RcMediaScale
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.RcMediaStatus

/** A camera or a video of the host's, in a document. [rememberRemoteMedia] makes one. */
@ExperimentalRcLiveMedia
@Stable
public class RemoteMedia internal constructor(source: RemoteString, play: RemoteBoolean) {
  /** An [RcMediaStatus], as its number; [isStatus] reads it. */
  public val status: RemoteInt = remoteExtensionInt { RcMediaSource(it, id(source), id(play)) }

  /**
   * The whole seconds since the last picture came, and -1 before the first and while it is paused.
   * It counts on after the source is lost, to say when it was last seen.
   */
  public val pictureAgeSeconds: RemoteInt = remoteExtensionInt { RcMediaAge(it, id(status)) }

  public fun isStatus(status: RcMediaStatus): RemoteBoolean =
    this.status.isEqualTo(status.wireValue.ri)
}

/**
 * The camera or video the host knows as [source]: a name, such as an entity's id, whose meaning is
 * the host's. It plays while [play] is true and it is shown ([RemoteMediaPicture], [drawMedia]).
 *
 * To let someone pause it, make [play] a state of the document's and change it with an ordinary
 * `valueChangeAction`.
 */
@ExperimentalRcLiveMedia
@Composable
public fun rememberRemoteMedia(source: RemoteString, play: RemoteBoolean = true.rb): RemoteMedia =
  remember(source, play) { RemoteMedia(source, play) }

/**
 * Shows [media]'s picture over [still], which is what is seen until there is one, when it is lost,
 * and in a player that can't play it. [still] is any content, laid out in a box of the same size.
 */
@ExperimentalRcLiveMedia
@Composable
@RemoteComposable
public fun RemoteMediaPicture(
  media: RemoteMedia,
  modifier: RemoteModifier = RemoteModifier,
  scale: RcMediaScale = RcMediaScale.Crop,
  still: @Composable @RemoteComposable () -> Unit = {},
) {
  RemoteBox(modifier) {
    still()
    RemoteCanvas(RemoteModifier.fillMaxSize()) { drawMedia(media, scale) }
  }
}

/**
 * Draws [media]'s latest picture over the whole canvas, with the opacity of [paint], and nothing
 * when it has none.
 */
@ExperimentalRcLiveMedia
public fun RemoteDrawScope.drawMedia(
  media: RemoteMedia,
  scale: RcMediaScale = RcMediaScale.Crop,
  paint: RemotePaint? = null,
) {
  drawExtension(paint) { RcDrawMedia(id(media.status), scale) }
}
