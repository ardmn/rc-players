package ee.schimke.composeai.rccreation.compose.capture

import ee.schimke.composeai.rccreation.common.RemoteComposeWriter
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation

/** Opens a vendor's container, whose operation is built as it is written. */
internal data class StartExtensionWriterOp(
    val operation: RemoteExtensionScope.() -> RcExtensionOperation,
) : WriterOp {
    override fun write(writer: RemoteComposeWriter, creationState: RemoteComposeCaptureState) {
        val scope = RemoteExtensionScope(creationState)
        writer.startExtension(scope.operation(), scope.reads)
    }
}

internal data object EndExtensionWriterOp : WriterOp {
    override fun write(writer: RemoteComposeWriter, creationState: RemoteComposeCaptureState) =
        writer.endExtension()
}
