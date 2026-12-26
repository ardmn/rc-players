@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import androidx.compose.remote.core.operations.TextData
import androidx.compose.remote.core.operations.layout.ClickModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionMetadataOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertFailsWith
import kotlin.test.assertSame

val SnapshotActionTest by testSuite {
  test("what an action reads is not another action") {
    val open = HostActionMetadataOperation(1, 42)
    val click = ClickModifierOperation().apply { list.addAll(listOf(TextData(42, "yes"), open)) }
    assertSame(open, snapshotAction(listOf(click)))
    click.list.add(HostActionOperation(2))
    assertFailsWith<IllegalArgumentException> { snapshotAction(listOf(click)) }
  }

  test("overlapping modifiers are rejected before binding an intent") {
    val open = HostActionOperation(1)
    val first = ClickModifierOperation().apply { list.add(open) }
    val second = ClickModifierOperation().apply { list.add(HostActionOperation(2)) }
    assertSame(open, snapshotAction(listOf(first)))
    assertFailsWith<IllegalArgumentException> { snapshotAction(listOf(first, second)) }
  }
}
