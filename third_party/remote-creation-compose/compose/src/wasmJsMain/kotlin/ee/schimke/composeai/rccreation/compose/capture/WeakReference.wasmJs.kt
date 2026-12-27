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

@file:Suppress("OPT_IN_USAGE") // Can't opt-in: https://youtrack.jetbrains.com/issue/KT-79716

package ee.schimke.composeai.rccreation.compose.capture

import kotlin.js.JsAny
import kotlin.js.JsReference
import kotlin.js.get
import kotlin.js.toJsReference
import kotlin.js.unsafeCast

// Ported from the Compose runtime, where it is internal: androidx 4cd983e99fe1,
// compose/runtime/runtime/src/wasmJsMain/.../internal/WeakReference.wasmJs.kt
// https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/WeakRef
private external class WeakRef {
    constructor(target: JsAny)

    fun deref(): JsAny?
}

internal actual class WeakReference<T : Any> actual constructor(reference: T) {
    private val weakRef = WeakRef(reference.toJsReference())

    actual fun get(): T? = weakRef.deref()?.unsafeCast<JsReference<T>>()?.get()
}
