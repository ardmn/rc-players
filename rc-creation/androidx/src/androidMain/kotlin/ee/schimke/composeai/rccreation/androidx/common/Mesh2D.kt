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

package ee.schimke.composeai.rccreation.androidx.common

import androidx.compose.remote.core.operations.DrawMesh2D
import androidx.compose.remote.core.operations.utilities.Mesh2DGenerator

/** The constants of the mesh operations, by the names the shared source has for them. */
internal object Mesh2D {
  const val LAYOUT_GRID: Int = Mesh2DGenerator.LAYOUT_GRID
  const val LAYOUT_POLAR: Int = Mesh2DGenerator.LAYOUT_POLAR
  const val LAYOUT_RING: Int = Mesh2DGenerator.LAYOUT_RING
  const val LAYOUT_STRIP: Int = Mesh2DGenerator.LAYOUT_STRIP
  const val LAYOUT_FAN: Int = Mesh2DGenerator.LAYOUT_FAN

  const val BLEND_MODULATE: Int = DrawMesh2D.BLEND_MODULATE

  /** `Limits.MAX_EXPRESSION_SIZE`. */
  const val MAX_EXPRESSION_SIZE: Int = 32

  /** `Limits.MAX_MESH_2D_GRID`. */
  const val MAX_GRID: Int = 16_384
}
