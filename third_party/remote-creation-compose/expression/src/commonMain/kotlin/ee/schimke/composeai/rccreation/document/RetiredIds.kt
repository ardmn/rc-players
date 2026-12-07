/*
 * Copyright 2026 The Android Open Source Project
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

package ee.schimke.composeai.rccreation.document

import androidx.annotation.RestrictTo

// LOCAL PATCH (rc-players): the fork's writer retires the ids a loop, pattern or for-each body
// declared when the body ends, and the creation state's caches do not answer one outside it
// (`RemoteComposeCreationState.readsRetiredId`). Upstream's writer declares in place and has no
// such ids. A [RemoteDocumentWriter] that can retire ids says so by implementing this; one that
// does not (upstream's tests' writers) retires none.

/** A document that can say whether an id it declared has gone out of scope. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public interface RetiredIds {
    /** Whether [id] was declared in a loop, pattern or for-each body that has ended. */
    public fun isRetired(id: Int): Boolean
}

/** Whether [id] is retired in this document; never, for one that is not [RetiredIds]. */
@PublishedApi
internal fun RemoteDocumentWriter.isRetired(id: Int): Boolean =
    (this as? RetiredIds)?.isRetired(id) == true
