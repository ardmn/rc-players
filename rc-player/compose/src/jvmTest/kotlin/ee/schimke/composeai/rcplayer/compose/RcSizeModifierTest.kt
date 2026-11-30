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
// https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt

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

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L89 (testPreferredSize_withWidthSizeModifiers).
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
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp)
                .rcWidthIn(min = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp * 2)
                .rcWidthIn(max = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[4], position[4]),
            )
            Container(Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size[5], position[5]))
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].recorded)
      assertEquals(Offset.Zero, position[0].recorded)

      assertEquals(IntSize(0, sizeIpx), size[1].recorded)
      assertEquals(Offset(0f, sizeIpx.toFloat()), position[1].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].recorded)
      assertEquals(Offset(0f, (sizeIpx * 2).toFloat()), position[2].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].recorded)
      assertEquals(Offset(0f, (sizeIpx * 3).toFloat()), position[3].recorded)

      assertEquals(IntSize((sizeDp * 2).roundToPx(), sizeIpx), size[4].recorded)
      assertEquals(Offset(0f, (sizeIpx * 4).toFloat()), position[4].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[5].recorded)
      assertEquals(Offset(0f, (sizeIpx * 5).toFloat()), position[5].recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L156 (testPreferredSize_withHeightSizeModifiers).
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
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp)
                .rcHeightIn(min = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp * 2)
                .rcHeightIn(max = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[4], position[4]),
            )
            Container(
              Modifier.rcExactHeight(sizeDp)
                .then(Modifier.rcExactWidth(sizeDp))
                .then(Modifier.saveLayoutInfo(size[5], position[5])),
            )
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].recorded)
      assertEquals(Offset.Zero, position[0].recorded)

      assertEquals(IntSize(sizeIpx, 0), size[1].recorded)
      assertEquals(Offset(sizeIpx.toFloat(), 0f), position[1].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].recorded)
      assertEquals(Offset((sizeIpx * 2).toFloat(), 0f), position[2].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].recorded)
      assertEquals(Offset((sizeIpx * 3).toFloat(), 0f), position[3].recorded)

      assertEquals(IntSize(sizeIpx, (sizeDp * 2).roundToPx()), size[4].recorded)
      assertEquals(Offset((sizeIpx * 4).toFloat(), 0f), position[4].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[5].recorded)
      assertEquals(Offset((sizeIpx * 5).toFloat(), 0f), position[5].recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L226 (testPreferredSize_withSizeModifiers).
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
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .rcSize(minWidth = sizeDp * 2, minHeight = sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            val maxSize1 = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = sizeDp, minHeight = sizeDp)
                .rcSize(maxWidth = maxSize1, maxHeight = maxSize1)
                .saveLayoutInfo(size[2], position[2]),
            )
            val minSize = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = minSize, minHeight = minSize)
                .rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size[4], position[4]))
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].recorded)
      assertEquals(Offset.Zero, position[0].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[1].recorded)
      assertEquals(Offset(sizeIpx.toFloat(), 0f), position[1].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].recorded)
      assertEquals(Offset((sizeIpx * 2).toFloat(), 0f), position[2].recorded)

      assertEquals(IntSize(sizeIpx * 2, sizeIpx * 2), size[3].recorded)
      assertEquals(Offset((sizeIpx * 3).toFloat(), 0f), position[3].recorded)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[4].recorded)
      assertEquals(Offset((sizeIpx * 5).toFloat(), 0f), position[4].recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L286 (testPreferredSizeModifiers_respectMaxConstraint).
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
                modifier = Modifier.saveLayoutInfo(childSize, childPosition),
              )
            }
          }
        }
      }

      assertEquals(IntSize(size, size), constrainedBoxSize.recorded)
      assertEquals(IntSize(size, size), childSize.recorded)
      assertEquals(Offset.Zero, childPosition.recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L326 (testMaxModifiers_withInfiniteValue).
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
                modifier = Modifier.saveLayoutInfo(size[0], position[0]),
              )
            }
            Container(Modifier.rcHeightIn(max = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size[1], position[1]),
              )
            }
            Container(
              Modifier.rcExactWidth(sizeDp)
                .rcExactHeight(sizeDp)
                .rcWidthIn(max = Dp.Infinity)
                .rcHeightIn(max = Dp.Infinity)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(Modifier.rcSize(maxWidth = Dp.Infinity, maxHeight = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size[3], position[3]),
              )
            }
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].recorded)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[1].recorded)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].recorded)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L382 (testSize_smallerInLarger).
  @Test
  fun testSize_smallerInLarger() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart)
            .rcRequiredSize(sizeDp * 2)
            .rcRequiredSize(sizeDp)
            .saveLayoutInfo(boxSize, boxPosition),
        )
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), boxSize.recorded)
      assertEquals(Offset((sizeIpx / 2).toFloat(), (sizeIpx / 2).toFloat()), boxPosition.recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L408 (testSize_smallerBoxInLargerBox).
  @Test
  fun testSize_smallerBoxInLargerBox() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart).rcRequiredSize(sizeDp * 2),
          propagateMinConstraints = true,
        ) {
          Box(Modifier.rcRequiredSize(sizeDp).saveLayoutInfo(boxSize, boxPosition))
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), boxSize.recorded)
      assertEquals(Offset((sizeIpx / 2).toFloat(), (sizeIpx / 2).toFloat()), boxPosition.recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L440 (testSize_largerInSmaller).
  @Test
  fun testSize_largerInSmaller() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Recorded<IntSize>()
      val boxPosition = Recorded<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart)
            .rcRequiredSize(sizeDp)
            .rcRequiredSize(sizeDp * 2)
            .saveLayoutInfo(boxSize, boxPosition),
        )
      }

      assertEquals(IntSize(sizeIpx * 2, sizeIpx * 2), boxSize.recorded)
      assertEquals(Offset((-sizeIpx / 2).toFloat(), (-sizeIpx / 2).toFloat()), boxPosition.recorded)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L466 (testMeasurementConstraints_preferredSatisfiable).
  @Test
  fun testMeasurementConstraints_preferredSatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactWidth(20.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactHeight(20.toDp()),
        Constraints(10, 30, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeOf(20.toDp()),
        Constraints(20, 20, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcWidthIn(20.toDp(), 25.toDp()),
        Constraints(20, 25, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcHeightIn(20.toDp(), 25.toDp()),
        Constraints(10, 30, 20, 25),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeIn(20.toDp(), 20.toDp(), 25.toDp(), 25.toDp()),
        Constraints(20, 25, 20, 25),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L501 (testMeasurementConstraints_preferredUnsatisfiable).
  @Test
  fun testMeasurementConstraints_preferredUnsatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(20, 40, 15, 35),
        Modifier.rcExactWidth(15.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactHeight(10.toDp()),
        Constraints(10, 30, 15, 15),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeOf(40.toDp()),
        Constraints(30, 30, 35, 35),
      )
      assertConstraints(
        Constraints(20, 30, 15, 35),
        Modifier.rcWidthIn(10.toDp(), 15.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcHeightIn(5.toDp(), 10.toDp()),
        Constraints(10, 30, 15, 15),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeIn(40.toDp(), 50.toDp(), 45.toDp(), 55.toDp()),
        Constraints(30, 30, 35, 35),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L536 (testMeasurementConstraints_compulsorySatisfiable).
  @Test
  fun testMeasurementConstraints_compulsorySatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredWidth(20.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeight(20.toDp()),
        Constraints(10, 30, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSize(20.toDp()),
        Constraints(20, 20, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredWidthIn(20.toDp(), 25.toDp()),
        Constraints(20, 25, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeightIn(20.toDp(), 25.toDp()),
        Constraints(10, 30, 20, 25),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSizeIn(20.toDp(), 20.toDp(), 25.toDp(), 25.toDp()),
        Constraints(20, 25, 20, 25),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L571 (testMeasurementConstraints_compulsoryUnsatisfiable).
  @Test
  fun testMeasurementConstraints_compulsoryUnsatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(20, 40, 15, 35),
        Modifier.rcRequiredWidth(15.toDp()),
        Constraints(15, 15, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeight(10.toDp()),
        Constraints(10, 30, 10, 10),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSize(40.toDp()),
        Constraints(40, 40, 40, 40),
      )
      assertConstraints(
        Constraints(20, 30, 15, 35),
        Modifier.rcRequiredWidthIn(10.toDp(), 15.toDp()),
        Constraints(10, 15, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeightIn(5.toDp(), 10.toDp()),
        Constraints(10, 30, 5, 10),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSizeIn(40.toDp(), 50.toDp(), 45.toDp(), 55.toDp()),
        Constraints(40, 45, 50, 55),
      )
      // When one dimension is unspecified and the other contradicts the incoming constraint.
      assertConstraints(
        Constraints(10, 10, 10, 10),
        Modifier.rcRequiredSizeIn(20.toDp(), 30.toDp(), Dp.Unspecified, Dp.Unspecified),
        Constraints(20, 20, 30, 30),
      )
      assertConstraints(
        Constraints(40, 40, 40, 40),
        Modifier.rcRequiredSizeIn(Dp.Unspecified, Dp.Unspecified, 20.toDp(), 30.toDp()),
        Constraints(20, 20, 30, 30),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1864 (testModifiers_doNotCauseUnnecessaryRemeasure),
  // for the `size` and `requiredSize` forms.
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
              layout(0, 0) {}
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
      scene.render(0L)
      assertEquals(2, totalMeasures)
      first = false
      scene.render(oneFrameNanos)
      assertTrue(secondBranchComposed, "the state change recomposed the box")
      assertEquals(2, totalMeasures)
    } finally {
      scene.close()
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1910 (testModifiers_equals),
  // for the `size` and `requiredSize` forms.
  @Test
  fun testModifiers_equals() {
    assertEquals(Modifier.rcSizeOf(10.dp, 20.dp), Modifier.rcSizeOf(10.dp, 20.dp))
    assertEquals(Modifier.rcRequiredSize(10.dp, 20.dp), Modifier.rcRequiredSize(10.dp, 20.dp))

    assertNotEquals(Modifier.rcSizeOf(10.dp, 20.dp), Modifier.rcSizeOf(20.dp, 10.dp))
    assertNotEquals(Modifier.rcRequiredSize(10.dp, 20.dp), Modifier.rcRequiredSize(20.dp, 10.dp))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2011 (sizeModifiers_doNotCauseCrashesWhenCreatingConstraints),
  // less its `defaultMinSize(-1.dp, -1.dp)` box: `rcSize` has no `defaultMinSize` form. An infinite
  // min fills here where Compose drops it (RcSizeBounds), so this asserts only that nothing
  // crashes.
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

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L617 (testDefaultMinSize):
  // the required forms bound Compose's `defaultMinSize`, or pass its constraints through.
  @Test
  fun testDefaultMinSize() =
    with(density) {
      var laidOut = 0
      show {
        // Constraints are applied.
        Layout(
          {},
          Modifier.wrapContentSize()
            .rcRequiredSizeIn(
              minWidth = Dp.Unspecified,
              minHeight = Dp.Unspecified,
              maxWidth = 30.toDp(),
              maxHeight = 40.toDp(),
            )
            .defaultMinSize(minWidth = 10.toDp(), minHeight = 20.toDp()),
        ) { _, constraints ->
          assertEquals(10, constraints.minWidth)
          assertEquals(20, constraints.minHeight)
          assertEquals(30, constraints.maxWidth)
          assertEquals(40, constraints.maxHeight)
          laidOut++
          layout(0, 0) {}
        }
        // Constraints are not applied.
        Layout(
          {},
          Modifier.rcRequiredSizeIn(
              minWidth = 10.toDp(),
              minHeight = 20.toDp(),
              maxWidth = 100.toDp(),
              maxHeight = 110.toDp(),
            )
            .defaultMinSize(minWidth = 50.toDp(), minHeight = 50.toDp()),
        ) { _, constraints ->
          assertEquals(10, constraints.minWidth)
          assertEquals(20, constraints.minHeight)
          assertEquals(100, constraints.maxWidth)
          assertEquals(110, constraints.maxHeight)
          laidOut++
          layout(0, 0) {}
        }
        // Defaults values are not changing.
        Layout(
          {},
          Modifier.rcRequiredSizeIn(
              minWidth = 10.toDp(),
              minHeight = 20.toDp(),
              maxWidth = 100.toDp(),
              maxHeight = 110.toDp(),
            )
            .defaultMinSize(),
        ) { _, constraints ->
          assertEquals(10, constraints.minWidth)
          assertEquals(20, constraints.minHeight)
          assertEquals(100, constraints.maxWidth)
          assertEquals(110, constraints.maxHeight)
          laidOut++
          layout(0, 0) {}
        }
      }

      assertEquals(3, laidOut)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L676 (testDefaultMinSize_withCoercingMaxConstraints).
  @Test
  fun testDefaultMinSize_withCoercingMaxConstraints() =
    with(density) {
      var laidOut = false
      show {
        Layout(
          {},
          Modifier.wrapContentSize()
            .rcRequiredSizeIn(
              minWidth = Dp.Unspecified,
              minHeight = Dp.Unspecified,
              maxWidth = 30.toDp(),
              maxHeight = 40.toDp(),
            )
            .defaultMinSize(minWidth = 70.toDp(), minHeight = 80.toDp()),
        ) { _, constraints ->
          assertEquals(30, constraints.minWidth)
          assertEquals(40, constraints.minHeight)
          assertEquals(30, constraints.maxWidth)
          assertEquals(40, constraints.maxHeight)
          laidOut = true
          layout(0, 0) {}
        }
      }

      assertTrue(laidOut)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1031 (testFillModifier_correctSize).
  @Test
  fun testFillModifier_correctSize() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier = Modifier.rcRequiredSize(parentWidth.toDp(), parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(childWidth.toDp(), childHeight.toDp())

      assertEquals(
        IntSize(childWidth, childHeight),
        calculateSizeFor(parentModifier, childModifier),
      )
      assertEquals(
        IntSize(parentWidth, childHeight),
        calculateSizeFor(parentModifier, Modifier.fillMaxWidth().then(childModifier)),
      )
      assertEquals(
        IntSize(childWidth, parentHeight),
        calculateSizeFor(parentModifier, Modifier.fillMaxHeight().then(childModifier)),
      )
      assertEquals(
        IntSize(parentWidth, parentHeight),
        calculateSizeFor(parentModifier, Modifier.fillMaxSize().then(childModifier)),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1088 (testFractionalFillModifier_correctSize_whenSmallerChild).
  @Test
  fun testFractionalFillModifier_correctSize_whenSmallerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier = Modifier.rcRequiredSize(parentWidth.toDp(), parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(childWidth.toDp(), childHeight.toDp())

      assertEquals(
        IntSize(childWidth, childHeight),
        calculateSizeFor(parentModifier, childModifier),
      )
      assertEquals(
        IntSize(parentWidth / 2, childHeight),
        calculateSizeFor(parentModifier, Modifier.fillMaxWidth(0.5f).then(childModifier)),
      )
      assertEquals(
        IntSize(childWidth, parentHeight / 2),
        calculateSizeFor(parentModifier, Modifier.fillMaxHeight(0.5f).then(childModifier)),
      )
      assertEquals(
        IntSize(parentWidth / 2, parentHeight / 2),
        calculateSizeFor(parentModifier, Modifier.fillMaxSize(0.5f).then(childModifier)),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1116 (testFractionalFillModifier_correctSize_whenLargerChild).
  @Test
  fun testFractionalFillModifier_correctSize_whenLargerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier = Modifier.rcRequiredSize(parentWidth.toDp(), parentHeight.toDp())
      val childWidth = 70
      val childHeight = 50
      val childModifier = Modifier.rcSizeOf(childWidth.toDp(), childHeight.toDp())

      assertEquals(
        IntSize(childWidth, childHeight),
        calculateSizeFor(parentModifier, childModifier),
      )
      assertEquals(
        IntSize(parentWidth / 2, childHeight),
        calculateSizeFor(parentModifier, Modifier.fillMaxWidth(0.5f).then(childModifier)),
      )
      assertEquals(
        IntSize(childWidth, parentHeight / 2),
        calculateSizeFor(parentModifier, Modifier.fillMaxHeight(0.5f).then(childModifier)),
      )
      assertEquals(
        IntSize(parentWidth / 2, parentHeight / 2),
        calculateSizeFor(parentModifier, Modifier.fillMaxSize(0.5f).then(childModifier)),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1144 (testFractionalFillModifier_coerced).
  @Test
  fun testFractionalFillModifier_coerced() =
    with(density) {
      val childMinWidth = 40
      val childMinHeight = 30
      val childMaxWidth = 60
      val childMaxHeight = 50
      val childModifier =
        Modifier.rcRequiredSizeIn(
          childMinWidth.toDp(),
          childMinHeight.toDp(),
          childMaxWidth.toDp(),
          childMaxHeight.toDp(),
        )

      assertEquals(
        IntSize(childMinWidth, childMinHeight),
        calculateSizeFor(Modifier, childModifier.then(Modifier.fillMaxSize(-0.1f))),
      )
      assertEquals(
        IntSize(childMinWidth, childMinHeight),
        calculateSizeFor(Modifier, childModifier.then(Modifier.fillMaxSize(0.1f))),
      )
      assertEquals(
        IntSize(childMaxWidth, childMaxHeight),
        calculateSizeFor(Modifier, childModifier.then(Modifier.fillMaxSize(1.2f))),
      )
    }
}
