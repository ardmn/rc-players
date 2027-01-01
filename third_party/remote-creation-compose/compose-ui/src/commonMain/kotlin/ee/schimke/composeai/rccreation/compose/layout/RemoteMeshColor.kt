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

package ee.schimke.composeai.rccreation.compose.layout

import androidx.annotation.RestrictTo
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rccreation.compose.state.rf

/** Sets every vertex to the constant [color]. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteMesh2DScope.color(color: Color) {
    rgba(color.red.rf, color.green.rf, color.blue.rf, color.alpha.rf)
}
