@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import androidx.compose.remote.core.operations.layout.ClickModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import kotlin.test.Test
import kotlin.test.assertFailsWith
import kotlin.test.assertSame

class SnapshotActionTest {
  @Test
  fun overlappingModifiersAreRejectedBeforeBindingAnIntent() {
    val open = HostActionOperation(1)
    val first = ClickModifierOperation().apply { list.add(open) }
    val second = ClickModifierOperation().apply { list.add(HostActionOperation(2)) }
    assertSame(open, snapshotAction(listOf(first)))
    assertFailsWith<IllegalArgumentException> { snapshotAction(listOf(first, second)) }
  }
}
