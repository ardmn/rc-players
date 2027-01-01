@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import androidx.compose.remote.core.operations.TextData
import androidx.compose.remote.core.operations.layout.ClickModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionMetadataOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import androidx.compose.remote.core.operations.layout.modifiers.RunActionOperation
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertSame

val SnapshotActionTest by testSuite {
  test("what an action reads is not another action") {
    val open = HostActionMetadataOperation(1, 42)
    val click = ClickModifierOperation().apply { list.addAll(listOf(TextData(42, "yes"), open)) }
    val problems = mutableListOf<String>()
    assertSame(open, snapshotAction(listOf(click), problems))
    assertEquals(emptyList(), problems)
  }

  test("only the first of two host actions is kept and the loss is reported") {
    val open = HostActionOperation(1)
    val first = ClickModifierOperation().apply { list.add(open) }
    val second = ClickModifierOperation().apply { list.add(HostActionOperation(2)) }
    val problems = mutableListOf<String>()
    assertSame(open, snapshotAction(listOf(first, second), problems))
    assertEquals(1, problems.size)
  }

  test("an action that changes the document is reported and its host action kept") {
    val open = HostActionOperation(1)
    val click = ClickModifierOperation().apply { list.addAll(listOf(RunActionOperation(), open)) }
    val problems = mutableListOf<String>()
    assertSame(open, snapshotAction(listOf(click), problems))
    assertEquals(listOf("A tap's RunActionOperation can't run in a picture"), problems)
  }
}
