/*
 * Copyright (C) 2024 The Android Open Source Project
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

package ee.schimke.composeai.rccreation.compose.action

import androidx.annotation.RestrictTo
import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteActionData
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope

/** A RemoteCompose frontend model of Actions that can be converted to RemoteCompose operations. */
@Stable
public interface RemoteAction {
    // The fork writes through the common `RemoteWriter`, so an action encodes to
    // `RemoteActionData` rather than upstream's `toRemoteAction(): CreationAction`.
    // KMP (rc-players): `RemoteWriter` takes `RemoteActionData`, where upstream builds
    // `remote-creation-core`'s `Action`.
    @Suppress("HiddenAbstractMethodInInterface")
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> =
        error(
            "Common action encoding is not implemented for ${this@RemoteAction::class.simpleName}",
        )

    public companion object {
        /** A `RemoteAction` that performs no operation when invoked. */
        public val None: RemoteAction = combinedAction()
    }
}

internal fun RemoteStateScope.resolveAction(action: RemoteAction): List<RemoteActionData> =
    with(action) { toRemoteActionData() }

@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP) public interface InternalRemoteAction : RemoteAction
