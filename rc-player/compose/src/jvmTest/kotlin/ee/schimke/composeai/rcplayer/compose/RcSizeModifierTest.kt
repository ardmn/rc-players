/*
 * Copyright 2019 The Android Open Source Project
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

// Ported from Compose's SizeTest (androidx-main 66ea9cc404a4); expected values are Compose's.
// https://cs.android.com/androidx/platform/frameworks/support/+/androidx-main:compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

// Not ported, no `rcSize` form or no `SizeNode`: DpSize (:1059), inspector (:1214), wrapContent,
// aligned, and the fill/defaultMinSize-only intrinsics (:1173, :1181).
/** Compose's `SizeTest` size and constraint cases, run against [rcSize]. */
class RcSizeModifierTest : RcSizeLayoutTest() {

  /** SizeTest.kt:89 `testPreferredSize_withWidthSizeModifiers`. */
  @Test
  fun testPreferredSize_withWidthSizeModifiers() =
    with(density) {
      val sizeDp = 50.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(6) { Recorded<IntSize>() }
      val position = MutableList(6) { Recorded<Offset>() }
      show {
        Box {
          Column {
            Container(
              Modifier.rcWidthIn(min = sizeDp, max = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size = size[0], position = position[0]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size = size[1], position = position[1]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size = size[2], position = position[2]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp)
                .rcWidthIn(min = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size = size[3], position = position[3]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp * 2)
                .rcWidthIn(max = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size = size[4], position = position[4]),
            )
            Container(
              Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size = size[5], position = position[5]),
            )
          }
        }
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[0].recorded)
      assertEquals(expected = Offset.Zero, actual = position[0].recorded)

      assertEquals(expected = IntSize(width = 0, height = sizeIpx), actual = size[1].recorded)
      assertEquals(expected = Offset(x = 0f, y = sizeIpx.toFloat()), actual = position[1].recorded)

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[2].recorded)
      assertEquals(
        expected = Offset(x = 0f, y = (sizeIpx * 2).toFloat()),
        actual = position[2].recorded,
      )

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[3].recorded)
      assertEquals(
        expected = Offset(x = 0f, y = (sizeIpx * 3).toFloat()),
        actual = position[3].recorded,
      )

      assertEquals(
        expected = IntSize(width = (sizeDp * 2).roundToPx(), height = sizeIpx),
        actual = size[4].recorded,
      )
      assertEquals(
        expected = Offset(x = 0f, y = (sizeIpx * 4).toFloat()),
        actual = position[4].recorded,
      )

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[5].recorded)
      assertEquals(
        expected = Offset(x = 0f, y = (sizeIpx * 5).toFloat()),
        actual = position[5].recorded,
      )
    }

  /** SizeTest.kt:156 `testPreferredSize_withHeightSizeModifiers`. */
  @Test
  fun testPreferredSize_withHeightSizeModifiers() =
    with(density) {
      val sizeDp = 10.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(6) { Recorded<IntSize>() }
      val position = MutableList(6) { Recorded<Offset>() }
      show {
        Box {
          Row {
            Container(
              Modifier.rcHeightIn(min = sizeDp, max = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size = size[0], position = position[0]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size = size[1], position = position[1]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size = size[2], position = position[2]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp)
                .rcHeightIn(min = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size = size[3], position = position[3]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp * 2)
                .rcHeightIn(max = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size = size[4], position = position[4]),
            )
            Container(
              Modifier.rcExactHeight(sizeDp)
                .then(Modifier.rcExactWidth(sizeDp))
                .then(Modifier.saveLayoutInfo(size = size[5], position = position[5])),
            )
          }
        }
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[0].recorded)
      assertEquals(expected = Offset.Zero, actual = position[0].recorded)

      assertEquals(expected = IntSize(width = sizeIpx, height = 0), actual = size[1].recorded)
      assertEquals(expected = Offset(x = sizeIpx.toFloat(), y = 0f), actual = position[1].recorded)

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[2].recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx * 2).toFloat(), y = 0f),
        actual = position[2].recorded,
      )

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[3].recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx * 3).toFloat(), y = 0f),
        actual = position[3].recorded,
      )

      assertEquals(
        expected = IntSize(width = sizeIpx, height = (sizeDp * 2).roundToPx()),
        actual = size[4].recorded,
      )
      assertEquals(
        expected = Offset(x = (sizeIpx * 4).toFloat(), y = 0f),
        actual = position[4].recorded,
      )

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[5].recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx * 5).toFloat(), y = 0f),
        actual = position[5].recorded,
      )
    }

  /** SizeTest.kt:226 `testPreferredSize_withSizeModifiers`. */
  @Test
  fun testPreferredSize_withSizeModifiers() =
    with(density) {
      val sizeDp = 50.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(5) { Recorded<IntSize>() }
      val position = MutableList(5) { Recorded<Offset>() }
      show {
        Box {
          Row {
            val maxSize = sizeDp * 2
            Container(
              Modifier.rcSize(maxWidth = maxSize, maxHeight = maxSize)
                .rcSize(minWidth = sizeDp, minHeight = sizeDp)
                .saveLayoutInfo(size = size[0], position = position[0]),
            )
            Container(
              Modifier.rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .rcSize(minWidth = sizeDp * 2, minHeight = sizeDp)
                .saveLayoutInfo(size = size[1], position = position[1]),
            )
            val maxSize1 = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = sizeDp, minHeight = sizeDp)
                .rcSize(maxWidth = maxSize1, maxHeight = maxSize1)
                .saveLayoutInfo(size = size[2], position = position[2]),
            )
            val minSize = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = minSize, minHeight = minSize)
                .rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .saveLayoutInfo(size = size[3], position = position[3]),
            )
            Container(
              Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size = size[4], position = position[4]),
            )
          }
        }
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[0].recorded)
      assertEquals(expected = Offset.Zero, actual = position[0].recorded)

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[1].recorded)
      assertEquals(expected = Offset(x = sizeIpx.toFloat(), y = 0f), actual = position[1].recorded)

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[2].recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx * 2).toFloat(), y = 0f),
        actual = position[2].recorded,
      )

      assertEquals(
        expected = IntSize(width = sizeIpx * 2, height = sizeIpx * 2),
        actual = size[3].recorded,
      )
      assertEquals(
        expected = Offset(x = (sizeIpx * 3).toFloat(), y = 0f),
        actual = position[3].recorded,
      )

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[4].recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx * 5).toFloat(), y = 0f),
        actual = position[4].recorded,
      )
    }

  /** SizeTest.kt:286 `testPreferredSizeModifiers_respectMaxConstraint`. */
  @Test
  fun testPreferredSizeModifiers_respectMaxConstraint() =
    with(density) {
      val sizeDp = 100.toDp()
      val size = sizeDp.roundToPx()
      val constrainedBoxSize = Recorded<IntSize>()
      val childSize = Recorded<IntSize>()
      val childPosition = Recorded<Offset>()
      show {
        Box {
          Container(width = sizeDp, height = sizeDp) {
            Container(
              Modifier.rcExactWidth(sizeDp * 2).rcExactHeight(sizeDp * 3).onGloballyPositioned {
                coordinates: LayoutCoordinates ->
                constrainedBoxSize.recorded = coordinates.size
              },
            ) {
              Container(
                expanded = true,
                modifier = Modifier.saveLayoutInfo(size = childSize, position = childPosition),
              )
            }
          }
        }
      }

      assertEquals(
        expected = IntSize(width = size, height = size),
        actual = constrainedBoxSize.recorded,
      )
      assertEquals(expected = IntSize(width = size, height = size), actual = childSize.recorded)
      assertEquals(expected = Offset.Zero, actual = childPosition.recorded)
    }

  /** SizeTest.kt:326 `testMaxModifiers_withInfiniteValue`. */
  @Test
  fun testMaxModifiers_withInfiniteValue() =
    with(density) {
      val sizeDp = 20.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(4) { Recorded<IntSize>() }
      val position = MutableList(4) { Recorded<Offset>() }
      show {
        Box {
          Row {
            Container(Modifier.rcWidthIn(max = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size = size[0], position = position[0]),
              )
            }
            Container(Modifier.rcHeightIn(max = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size = size[1], position = position[1]),
              )
            }
            Container(
              Modifier.rcExactWidth(sizeDp)
                .rcExactHeight(sizeDp)
                .rcWidthIn(max = Dp.Infinity)
                .rcHeightIn(max = Dp.Infinity)
                .saveLayoutInfo(size = size[2], position = position[2]),
            )
            Container(Modifier.rcSize(maxWidth = Dp.Infinity, maxHeight = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size = size[3], position = position[3]),
              )
            }
          }
        }
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[0].recorded)
      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[1].recorded)
      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[2].recorded)
      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = size[3].recorded)
    }

  /** SizeTest.kt:382 `testSize_smallerInLarger`. */
  @Test
  fun testSize_smallerInLarger() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(align = Alignment.TopStart)
            .rcRequiredSize(sizeDp * 2)
            .rcRequiredSize(sizeDp)
            .saveLayoutInfo(size = boxSize, position = boxPosition),
        )
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = boxSize.recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx / 2).toFloat(), y = (sizeIpx / 2).toFloat()),
        actual = boxPosition.recorded,
      )
    }

  /** SizeTest.kt:408 `testSize_smallerBoxInLargerBox`. */
  @Test
  fun testSize_smallerBoxInLargerBox() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          modifier =
            Modifier.wrapContentSize(align = Alignment.TopStart).rcRequiredSize(sizeDp * 2),
          propagateMinConstraints = true,
        ) {
          Box(
            Modifier.rcRequiredSize(sizeDp).saveLayoutInfo(size = boxSize, position = boxPosition),
          )
        }
      }

      assertEquals(expected = IntSize(width = sizeIpx, height = sizeIpx), actual = boxSize.recorded)
      assertEquals(
        expected = Offset(x = (sizeIpx / 2).toFloat(), y = (sizeIpx / 2).toFloat()),
        actual = boxPosition.recorded,
      )
    }

  /** SizeTest.kt:440 `testSize_largerInSmaller`. */
  @Test
  fun testSize_largerInSmaller() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(align = Alignment.TopStart)
            .rcRequiredSize(sizeDp)
            .rcRequiredSize(sizeDp * 2)
            .saveLayoutInfo(size = boxSize, position = boxPosition),
        )
      }

      assertEquals(
        expected = IntSize(width = sizeIpx * 2, height = sizeIpx * 2),
        actual = boxSize.recorded,
      )
      assertEquals(
        expected = Offset(x = (-sizeIpx / 2).toFloat(), y = (-sizeIpx / 2).toFloat()),
        actual = boxPosition.recorded,
      )
    }

  /** SizeTest.kt:466 `testMeasurementConstraints_preferredSatisfiable`. */
  @Test
  fun testMeasurementConstraints_preferredSatisfiable() =
    with(density) {
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcExactWidth(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcExactHeight(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 20, maxHeight = 20),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcSizeOf(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 20, maxHeight = 20),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcWidthIn(min = 20.toDp(), max = 25.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 25, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcHeightIn(min = 20.toDp(), max = 25.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 20, maxHeight = 25),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier =
          Modifier.rcSizeIn(
            minWidth = 20.toDp(),
            minHeight = 20.toDp(),
            maxWidth = 25.toDp(),
            maxHeight = 25.toDp(),
          ),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 25, minHeight = 20, maxHeight = 25),
      )
    }

  /** SizeTest.kt:501 `testMeasurementConstraints_preferredUnsatisfiable`. */
  @Test
  fun testMeasurementConstraints_preferredUnsatisfiable() =
    with(density) {
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 20, maxWidth = 40, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcExactWidth(15.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcExactHeight(10.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 15),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcSizeOf(40.toDp()),
        expectedConstraints =
          Constraints(minWidth = 30, maxWidth = 30, minHeight = 35, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 20, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcWidthIn(min = 10.toDp(), max = 15.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcHeightIn(min = 5.toDp(), max = 10.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 15),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier =
          Modifier.rcSizeIn(
            minWidth = 40.toDp(),
            minHeight = 50.toDp(),
            maxWidth = 45.toDp(),
            maxHeight = 55.toDp(),
          ),
        expectedConstraints =
          Constraints(minWidth = 30, maxWidth = 30, minHeight = 35, maxHeight = 35),
      )
    }

  /** SizeTest.kt:536 `testMeasurementConstraints_compulsorySatisfiable`. */
  @Test
  fun testMeasurementConstraints_compulsorySatisfiable() =
    with(density) {
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredWidth(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredHeight(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 20, maxHeight = 20),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredSize(20.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 20, maxHeight = 20),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredWidthIn(min = 20.toDp(), max = 25.toDp()),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 25, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredHeightIn(min = 20.toDp(), max = 25.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 20, maxHeight = 25),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier =
          Modifier.rcRequiredSizeIn(
            minWidth = 20.toDp(),
            minHeight = 20.toDp(),
            maxWidth = 25.toDp(),
            maxHeight = 25.toDp(),
          ),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 25, minHeight = 20, maxHeight = 25),
      )
    }

  /** SizeTest.kt:571 `testMeasurementConstraints_compulsoryUnsatisfiable`. */
  @Test
  fun testMeasurementConstraints_compulsoryUnsatisfiable() =
    with(density) {
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 20, maxWidth = 40, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredWidth(15.toDp()),
        expectedConstraints =
          Constraints(minWidth = 15, maxWidth = 15, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredHeight(10.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 10, maxHeight = 10),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredSize(40.toDp()),
        expectedConstraints =
          Constraints(minWidth = 40, maxWidth = 40, minHeight = 40, maxHeight = 40),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 20, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredWidthIn(min = 10.toDp(), max = 15.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 15, minHeight = 15, maxHeight = 35),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier = Modifier.rcRequiredHeightIn(min = 5.toDp(), max = 10.toDp()),
        expectedConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 5, maxHeight = 10),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 30, minHeight = 15, maxHeight = 35),
        modifier =
          Modifier.rcRequiredSizeIn(
            minWidth = 40.toDp(),
            minHeight = 50.toDp(),
            maxWidth = 45.toDp(),
            maxHeight = 55.toDp(),
          ),
        expectedConstraints =
          Constraints(minWidth = 40, maxWidth = 45, minHeight = 50, maxHeight = 55),
      )
      // When one dimension is unspecified and the other contradicts the incoming constraint.
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 10, maxWidth = 10, minHeight = 10, maxHeight = 10),
        modifier =
          Modifier.rcRequiredSizeIn(
            minWidth = 20.toDp(),
            minHeight = 30.toDp(),
            maxWidth = Dp.Unspecified,
            maxHeight = Dp.Unspecified,
          ),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 30, maxHeight = 30),
      )
      assertConstraints(
        incomingConstraints =
          Constraints(minWidth = 40, maxWidth = 40, minHeight = 40, maxHeight = 40),
        modifier =
          Modifier.rcRequiredSizeIn(
            minWidth = Dp.Unspecified,
            minHeight = Dp.Unspecified,
            maxWidth = 20.toDp(),
            maxHeight = 30.toDp(),
          ),
        expectedConstraints =
          Constraints(minWidth = 20, maxWidth = 20, minHeight = 30, maxHeight = 30),
      )
    }

  /**
   * SizeTest.kt:1864 `testModifiers_doNotCauseUnnecessaryRemeasure`, for the `size` and
   * `requiredSize` forms.
   */
  @Test
  fun testModifiers_doNotCauseUnnecessaryRemeasure() {
    var first by mutableStateOf(true)
    var totalMeasures = 0
    var secondBranchComposed = false
    val oneFrameNanos = 16_000_000L
    @Composable
    fun CountMeasures(modifier: Modifier) {
      Layout(
        content = {},
        modifier = modifier,
        // remember the measurePolicy so it doesn't change and cause a relayout when recomposed
        measurePolicy =
          remember {
            { _, _ ->
              ++totalMeasures
              layout(width = 0, height = 0) {}
            }
          },
      )
    }
    val scene =
      ImageComposeScene(width = SCENE_SIZE, height = SCENE_SIZE, density = density) {
        Box {
          if (first) Box {} else Row { secondBranchComposed = true }
          CountMeasures(Modifier.rcSizeOf(10.dp))
          CountMeasures(Modifier.rcRequiredSize(10.dp))
        }
      }
    try {
      scene.render(nanoTime = 0L)
      assertEquals(expected = 2, actual = totalMeasures)
      first = false
      scene.render(nanoTime = oneFrameNanos)
      assertTrue(actual = secondBranchComposed, message = "the state change recomposed the box")
      assertEquals(expected = 2, actual = totalMeasures)
    } finally {
      scene.close()
    }
  }

  /** SizeTest.kt:1910 `testModifiers_equals`, for the `size` and `requiredSize` forms. */
  @Test
  fun testModifiers_equals() {
    assertEquals(
      expected = Modifier.rcSizeOf(width = 10.dp, height = 20.dp),
      actual = Modifier.rcSizeOf(width = 10.dp, height = 20.dp),
    )
    assertEquals(
      expected = Modifier.rcRequiredSize(width = 10.dp, height = 20.dp),
      actual = Modifier.rcRequiredSize(width = 10.dp, height = 20.dp),
    )

    assertNotEquals(
      illegal = Modifier.rcSizeOf(width = 10.dp, height = 20.dp),
      actual = Modifier.rcSizeOf(width = 20.dp, height = 10.dp),
    )
    assertNotEquals(
      illegal = Modifier.rcRequiredSize(width = 10.dp, height = 20.dp),
      actual = Modifier.rcRequiredSize(width = 20.dp, height = 10.dp),
    )
  }

  /**
   * SizeTest.kt:2011 `sizeModifiers_doNotCauseCrashesWhenCreatingConstraints`. Unlike Compose, an
   * infinite min fills rather than being dropped (RcSizeBounds); this case only asserts no crash.
   */
  @Test
  fun sizeModifiers_doNotCauseCrashesWhenCreatingConstraints() {
    show {
      Box(Modifier.rcSize(minWidth = (-1).dp))
      Box(Modifier.rcSize(minWidth = 10.dp, maxWidth = 5.dp))
      Box(Modifier.rcSize(minHeight = (-1).dp))
      Box(Modifier.rcSize(minHeight = 10.dp, maxHeight = 5.dp))
      Box(
        Modifier.rcSize(
          minWidth = Dp.Infinity,
          maxWidth = Dp.Infinity,
          minHeight = Dp.Infinity,
          maxHeight = Dp.Infinity,
        ),
      )
    }
  }

  /**
   * SizeTest.kt:616 `testDefaultMinSize`: the required forms bound Compose's `defaultMinSize`, or
   * pass its constraints through.
   */
  @Test
  fun testDefaultMinSize() =
    with(density) {
      var laidOut = 0
      show {
        // Constraints are applied.
        Layout(
          content = {},
          modifier =
            Modifier.wrapContentSize()
              .rcRequiredSizeIn(
                minWidth = Dp.Unspecified,
                minHeight = Dp.Unspecified,
                maxWidth = 30.toDp(),
                maxHeight = 40.toDp(),
              )
              .defaultMinSize(minWidth = 10.toDp(), minHeight = 20.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 30, actual = constraints.maxWidth)
          assertEquals(expected = 40, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
        // Constraints are not applied.
        Layout(
          content = {},
          modifier =
            Modifier.rcRequiredSizeIn(
                minWidth = 10.toDp(),
                minHeight = 20.toDp(),
                maxWidth = 100.toDp(),
                maxHeight = 110.toDp(),
              )
              .defaultMinSize(minWidth = 50.toDp(), minHeight = 50.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 100, actual = constraints.maxWidth)
          assertEquals(expected = 110, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
        // Defaults values are not changing.
        Layout(
          content = {},
          modifier =
            Modifier.rcRequiredSizeIn(
                minWidth = 10.toDp(),
                minHeight = 20.toDp(),
                maxWidth = 100.toDp(),
                maxHeight = 110.toDp(),
              )
              .defaultMinSize(),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 100, actual = constraints.maxWidth)
          assertEquals(expected = 110, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
      }

      assertEquals(expected = 3, actual = laidOut)
    }

  /** SizeTest.kt:676 `testDefaultMinSize_withCoercingMaxConstraints`. */
  @Test
  fun testDefaultMinSize_withCoercingMaxConstraints() =
    with(density) {
      var laidOut = false
      show {
        Layout(
          content = {},
          modifier =
            Modifier.wrapContentSize()
              .rcRequiredSizeIn(
                minWidth = Dp.Unspecified,
                minHeight = Dp.Unspecified,
                maxWidth = 30.toDp(),
                maxHeight = 40.toDp(),
              )
              .defaultMinSize(minWidth = 70.toDp(), minHeight = 80.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 30, actual = constraints.minWidth)
          assertEquals(expected = 40, actual = constraints.minHeight)
          assertEquals(expected = 30, actual = constraints.maxWidth)
          assertEquals(expected = 40, actual = constraints.maxHeight)
          laidOut = true
          layout(width = 0, height = 0) {}
        }
      }

      assertTrue(laidOut)
    }

  /** SizeTest.kt:1031 `testFillModifier_correctSize`. */
  @Test
  fun testFillModifier_correctSize() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth().then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight().then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth, height = parentHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize().then(childModifier),
          ),
      )
    }

  /** SizeTest.kt:1088 `testFractionalFillModifier_correctSize_whenSmallerChild`. */
  @Test
  fun testFractionalFillModifier_correctSize_whenSmallerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize(fraction = 0.5f).then(childModifier),
          ),
      )
    }

  /** SizeTest.kt:1116 `testFractionalFillModifier_correctSize_whenLargerChild`. */
  @Test
  fun testFractionalFillModifier_correctSize_whenLargerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 70
      val childHeight = 50
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize(fraction = 0.5f).then(childModifier),
          ),
      )
    }

  /** SizeTest.kt:1144 `testFractionalFillModifier_coerced`. */
  @Test
  fun testFractionalFillModifier_coerced() =
    with(density) {
      val childMinWidth = 40
      val childMinHeight = 30
      val childMaxWidth = 60
      val childMaxHeight = 50
      val childModifier =
        Modifier.rcRequiredSizeIn(
          minWidth = childMinWidth.toDp(),
          minHeight = childMinHeight.toDp(),
          maxWidth = childMaxWidth.toDp(),
          maxHeight = childMaxHeight.toDp(),
        )

      assertEquals(
        expected = IntSize(width = childMinWidth, height = childMinHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = -0.1f)),
          ),
      )
      assertEquals(
        expected = IntSize(width = childMinWidth, height = childMinHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = 0.1f)),
          ),
      )
      assertEquals(
        expected = IntSize(width = childMaxWidth, height = childMaxHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = 1.2f)),
          ),
      )
    }
}
