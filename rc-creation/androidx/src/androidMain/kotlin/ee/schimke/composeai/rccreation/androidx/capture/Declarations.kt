/*
 * Copyright 2026 Yuri Schimke
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package ee.schimke.composeai.rccreation.androidx.capture

import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.Operations
import androidx.compose.remote.core.WireBuffer
import androidx.compose.remote.creation.compose.capture.RemoteComposeCaptureState
import androidx.compose.remote.creation.compose.capture.writer

/** The operations that give an id a value, or a name, that doesn't depend on where they are. */
private val Constants =
  setOf(
    Operations.DATA_BITMAP,
    Operations.DATA_TEXT,
    Operations.DATA_FLOAT,
    Operations.DATA_INT,
    Operations.DATA_BOOLEAN,
    Operations.DATA_LONG,
    Operations.COLOR_CONSTANT,
    Operations.NAMED_VARIABLE,
  )

/**
 * Runs [write], and moves the constants it declared inside an operation's body ahead of the
 * operation.
 *
 * AndroidX's library declares a value where it is first read, and later readers refer to that. In a
 * body a player hasn't run, such as a burst's that hasn't been tapped, the value is not set, and
 * another burst that reads it draws nothing. rc-players' own writer declares them ahead of
 * everything.
 */
internal fun RemoteComposeCaptureState.withConstantsAhead(write: () -> Unit) {
  val buffer = writer.buffer.buffer
  val start = buffer.size
  write()
  val end = buffer.size
  val known =
    Operations.getOperations(profile.apiLevel, profile.operationsProfiles) ?: return
  // Over the same bytes, with an index of its own.
  val bytes = buffer.buffer
  val reader = WireBuffer(bytes, end)
  val constants = mutableListOf<ByteArray>()
  val others = mutableListOf<ByteArray>()
  val ignored = ArrayList<Operation>()
  reader.index = start
  while (reader.available()) {
    val from = reader.index
    val code = reader.readByte() and 0xff
    // One this library doesn't know the length of: leave all as it was written.
    val operation = known.get(code) ?: return
    operation.read(reader, ignored)
    (if (code in Constants) constants else others) += bytes.copyOfRange(from, reader.index)
  }
  var at = start
  for (operation in constants + others) {
    operation.copyInto(bytes, at)
    at += operation.size
  }
}
