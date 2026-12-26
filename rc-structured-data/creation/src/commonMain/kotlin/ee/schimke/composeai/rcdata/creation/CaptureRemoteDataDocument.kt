package ee.schimke.composeai.rcdata.creation

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.MaxExplicitComponentId
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataBinder
import ee.schimke.composeai.rcdata.RcDataFormat
import ee.schimke.composeai.rcdata.RcDataRecorder

/** What the content of a [captureRemoteDataDocument] can ask for. */
@ExperimentalRcStructuredData
public class RemoteDataScope internal constructor(private val session: RemoteDataSession) {
  /**
   * The structured value the host supplies under [name], in [format], as the `T` it holds. [names]
   * says where `T` and the types in it keep their properties. [initial] is what the document shows
   * until the host supplies a value.
   */
  public fun <T : Any> dataSource(
    name: String,
    format: RcDataFormat,
    names: RcDataNames = RcDataNames.PropertyNames,
    initial: ByteArray = byteArrayOf(),
  ): RemoteData<T> = RemoteData(session, session.recorder.source(name, format, initial), names)
}

/**
 * Captures [content], which reads the host's structured data, into a document.
 *
 * The document uses `RcStructuredData`'s operations, so only a player that opts in plays it
 * (`rc-structured-data-compose`'s `RcDataPlayer`); any other refuses it. Content that declares no
 * source captures as `captureCommonRemoteDocument` captures it.
 */
@ExperimentalRcStructuredData
public suspend fun captureRemoteDataDocument(
  creationDisplayInfo: RemoteCreationDisplayInfo,
  profile: Profile = RcPlatformProfiles.ANDROIDX,
  content: @Composable @RemoteComposable RemoteDataScope.() -> Unit,
): ByteArray {
  val recorder = RcDataRecorder()
  val scope = RemoteDataScope(RemoteDataSession(recorder, MaxExplicitComponentId))
  val bytes =
    captureCommonRemoteDocument(creationDisplayInfo, profile = profile) { scope.content() }
  return RcDataBinder.encode(recorder.finish(RcDataBinder.decode(bytes)))
}
