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

package androidx.compose.remote.creation;

import androidx.annotation.NonNull;
import androidx.annotation.RestrictTo;

/**
 * Tells AndroidX's writer that the player may no longer have the paint last written, so that the
 * next one is written whole. The writer does so itself where a component's content starts, through a
 * field only its own package and subclasses can set, which is why this is in that package.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY)
public final class RcPlayersPaintReset {
  private RcPlayersPaintReset() {}

  public static void sendNextPaintWhole(@NonNull RemoteComposeWriter writer) {
    writer.mHasForceSendingNewPaint = true;
  }
}
