/*
 * Copyright 2024 The Android Open Source Project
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

package ee.schimke.composeai.rccreation.compose.capture

// Ported from the Compose runtime, where it is internal: androidx 4cd983e99fe1,
// compose/runtime/runtime/src/commonMain/.../internal/WeakReference.kt
/** A reference to an object that does not stop garbage collection from taking it. */
internal expect class WeakReference<T : Any>(reference: T) {
    /** The object, or null once it is collected. */
    fun get(): T?
}
