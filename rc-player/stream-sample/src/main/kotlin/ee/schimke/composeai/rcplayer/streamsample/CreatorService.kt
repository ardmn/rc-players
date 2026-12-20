package ee.schimke.composeai.rcplayer.streamsample

import android.app.Application
import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.os.Process
import android.util.Log
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import ee.schimke.composeai.rccreation.bridge.LocalRcHostBridge
import ee.schimke.composeai.rccreation.bridge.RcDocumentHost
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.grpc.RcStreamBinderServer
import ee.schimke.composeai.rcplayer.editstream.grpc.RcStreamGrpcService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

/** The creator's state: a task list the player's taps change. */
private class Tasks {
  class Task(val id: Int, name: String) {
    var name by mutableStateOf(name)
    var done by mutableStateOf(false)
  }

  val tasks = mutableStateListOf(Task(0, "Write the stream"), Task(1, "Play it over the binder"))
  var taps by mutableIntStateOf(0)
  var nextId = 2
}

@Composable
private fun TasksScreen(model: Tasks, where: String) {
  val bridge = LocalRcHostBridge.current
  val add =
    bridge.action("add") {
      model.tasks += Tasks.Task(model.nextId, "Task ${model.nextId}")
      model.nextId++
      model.taps++
      Log.i(TAG, "add: ${model.tasks.size} tasks")
    }
  RemoteColumn(RemoteModifier.padding(16.rdp)) {
    RemoteText("Composed in $where".rs)
    RemoteText("Taps handled: ${model.taps}".rs)
    RemoteBox(RemoteModifier.clickable(add).padding(8.rdp)) { RemoteText("[ Add a task ]".rs) }
    for (task in model.tasks) {
      key(task.id) {
        val toggle =
          bridge.action("toggle-${task.id}") {
            task.done = !task.done
            model.taps++
            Log.i(TAG, "toggle ${task.id}: done=${task.done}")
          }
        RemoteBox(RemoteModifier.clickable(toggle).padding(8.rdp)) {
          RemoteText(((if (task.done) "[x] " else "[ ] ") + task.name).rs)
        }
      }
    }
  }
}

/**
 * The creator: composes [TasksScreen] as a live document and serves it, as "tasks", to players that
 * bind to it. It runs in `:creator`, a process of its own.
 */
class CreatorService : Service() {
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
  private lateinit var host: RcDocumentHost
  private lateinit var server: RcStreamBinderServer

  override fun onCreate() {
    super.onCreate()
    val where = "${Application.getProcessName()}, pid ${Process.myPid()}"
    val model = Tasks()
    host =
      scope.rcDocumentHost(RemoteCreationDisplayInfo(1080, 1920, 420)) { TasksScreen(model, where) }
    server =
      RcStreamBinderServer(
        this,
        RcStreamGrpcService { document, upstream ->
          Log.i(TAG, "a player follows \"$document\"")
          if (document == "tasks") host.connect(upstream) else null
        },
      )
    Log.i(TAG, "creator serving in $where")
  }

  override fun onBind(intent: Intent): IBinder? = server.onBind()

  override fun onDestroy() {
    server.shutdown()
    scope.cancel()
    super.onDestroy()
  }
}

internal const val TAG = "RcStreamSample"
