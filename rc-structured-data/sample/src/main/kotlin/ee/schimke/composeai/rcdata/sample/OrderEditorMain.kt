package ee.schimke.composeai.rcdata.sample

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.compose.RcDataPlayer
import kotlinx.coroutines.runBlocking

/**
 * `./gradlew :rc-structured-data-sample:run` — the order card beside its data. An edit to the data
 * shows in the card, and a tap on the card shows in the data.
 */
fun main() {
  val editor = runBlocking { OrderEditor.of(SampleOrder) }
  application {
    Window(
      onCloseRequest = ::exitApplication,
      title = "Remote Compose structured data",
      state = rememberWindowState(size = DpSize(1000.dp, 720.dp)),
    ) {
      OrderEditorScreen(editor)
    }
  }
}

val SampleOrder: Order =
  Order(
    "1",
    Customer("Ada Lovelace"),
    listOf(
      Item("a", "Apples", quantity = 2, price = 1.5),
      Item("b", "Bread", quantity = 1, price = 2.25),
      Item("c", "Cheese", quantity = 3, price = 4.0, packed = true),
    ),
    note = "Ring twice",
  )

@Composable
fun OrderEditorScreen(editor: OrderEditor) {
  val page = editor.page
  Row(
    Modifier.fillMaxSize().background(Color(0xFFF3EFF7)).padding(16.dp),
    horizontalArrangement = Arrangement.spacedBy(16.dp),
  ) {
    Column(
      Modifier.width(360.dp).fillMaxHeight(),
      verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      Heading("The card. Tap a box, a quantity or a title.")
      // Each format has a document of its own, so a player of its own.
      key(page) {
        RcDataPlayer(page.card, Modifier.fillMaxWidth().weight(1f).panel()) { editor.onEvent(it) }
      }
      Heading("What the card did")
      BasicText(
        editor.events.joinToString("\n").ifEmpty { "Nothing yet" },
        Modifier.fillMaxWidth()
          .height(140.dp)
          .panel()
          .verticalScroll(rememberScrollState())
          .padding(12.dp),
        style = Code,
      )
    }
    Column(
      Modifier.weight(1f).fillMaxHeight(),
      verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        editor.pages.forEach { FormatTab(it.title, it == page) { editor.open(it) } }
      }
      val protobuf = page.format.format == RcProtobuf
      Heading(if (protobuf) "The order, edited as protobuf's JSON" else "The order, to edit")
      key(page) {
        BasicTextField(
          page.text,
          editor::edit,
          Modifier.fillMaxWidth()
            .weight(1f)
            .panel(if (page.error != null) Red else Line)
            .padding(12.dp)
            .semantics { contentDescription = "${page.title} data" },
          textStyle = Code,
        )
      }
      Status(page)
      if (protobuf) {
        BasicText(
          hex(page.bytes),
          Modifier.fillMaxWidth()
            .height(140.dp)
            .panel()
            .verticalScroll(rememberScrollState())
            .padding(12.dp),
          style = Code,
        )
      }
    }
  }
}

@Composable
private fun FormatTab(title: String, selected: Boolean, onClick: () -> Unit) {
  BasicText(
    title,
    Modifier.clip(RoundedCornerShape(50))
      .background(if (selected) Purple else Color.White)
      .selectable(selected, role = Role.Tab, onClick = onClick)
      .padding(horizontal = 16.dp, vertical = 8.dp),
    style = Body.copy(color = if (selected) Color.White else Color.Black),
  )
}

@Composable
private fun Status(page: OrderPage) {
  val error = page.error
  val warning = page.warning
  val (text, color) =
    when {
      error != null -> "$error\nThe card shows the last ${page.title} that could be read." to Red
      warning != null ->
        "$warning\nThe card shows what it finds, but the app can't read a whole order, so the " +
          "other formats keep the last one." to Amber
      else -> "The card reads ${page.bytes.size} bytes of ${page.title}." to Color.DarkGray
    }
  Box(Modifier.fillMaxWidth()) { BasicText(text, style = Body.copy(color = color)) }
}

@Composable
private fun Heading(text: String) {
  BasicText(text, style = Body.copy(fontWeight = FontWeight.Medium))
}

private fun Modifier.panel(line: Color = Line): Modifier {
  val shape = RoundedCornerShape(12.dp)
  return clip(shape).background(Color.White).border(1.dp, line, shape)
}

/** [bytes] as a hex dump: sixteen to a line, then those that are ASCII. */
private fun hex(bytes: ByteArray): String =
  bytes.toList().chunked(16).joinToString("\n") { line ->
    val codes = line.joinToString(" ") { "%02x".format(it) }
    val ascii =
      line.joinToString("") { if (it in 0x20..0x7E) it.toInt().toChar().toString() else "." }
    codes.padEnd(16 * 3 + 1) + ascii
  }

private val Purple = Color(0xFF6750A4)
private val Line = Color(0xFFCAC4D0)
private val Red = Color(0xFFB3261E)
private val Amber = Color(0xFF8A5000)
private val Body = TextStyle(fontSize = 14.sp)
private val Code = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp)
