// KMP (rc-players): a vendor's operation as a component's modifier; see
// `layout/RemoteExtension.kt`.

package ee.schimke.composeai.rccreation.compose.modifier

import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteModifierOperation
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.creationState
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation

/**
 * Puts a vendor's operation on the component this modifies, where the player's extension finds it
 * and is told where the component is (`RcExtensionSession.placed`). It is for what is said of a
 * component, so it declares no values and opens no container; what a component draws is
 * `drawExtension`'s. Pass the same [operation] lambda (`remember` it if it captures anything) for
 * the modifier to stay equal.
 */
@ExperimentalRcWireExtension
@Stable
public fun RemoteModifier.extension(
    operation: RemoteExtensionScope.() -> RcExtensionOperation,
): RemoteModifier = then(ExtensionModifier(operation))

private data class ExtensionModifier(
    val operation: RemoteExtensionScope.() -> RcExtensionOperation,
) : RemoteModifier.Element {
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation {
        val scope = RemoteExtensionScope(creationState)
        val built = scope.(this@ExtensionModifier.operation)()
        require(built.declaredIds.isEmpty() && !built.opensContainer) {
            "$built declares values or opens a container, which a modifier can't"
        }
        return RemoteModifierOperation.Extension(built, scope.reads)
    }
}
