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

// KMP (rc-players): a facade of its own, where upstream's is one part of `RemoteImageVectorKt`: the
// other part is
// in `:rc-creation-compose`, and two modules cannot share a class.
@file:kotlin.jvm.JvmName("RemoteImageVectorComposeKt")

package ee.schimke.composeai.rccreation.compose.capture

import androidx.compose.runtime.Stable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.unit.isSpecified
import ee.schimke.composeai.rccreation.compose.layout.toRemoteBlendMode
import ee.schimke.composeai.rccreation.compose.layout.toRemotePathFillType
import ee.schimke.composeai.rccreation.compose.layout.toRemoteStrokeCap
import ee.schimke.composeai.rccreation.compose.layout.toRemoteStrokeJoin
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.vector.toRemoteBrush
import ee.schimke.composeai.rccreation.compose.vector.toRemotePathNodes

// KMP (rc-players): `RemoteImageVector.vectorResource(@DrawableRes …)` is not carried: it reads
// an Android resource.

/**
 * Converts a Compose UI [ImageVector] to a [RemoteImageVector].
 *
 * Note: [androidx.compose.ui.graphics.ShaderBrush] fills and strokes are not currently supported
 * and are omitted (`null`).
 *
 * @return a [RemoteImageVector] with the paths and groups of this [ImageVector]
 */
@Stable
public fun ImageVector.toRemoteImageVector(): RemoteImageVector {
    val defWidth = if (defaultWidth.isSpecified) defaultWidth.rdp else DefaultIconSize.rdp
    val defHeight = if (defaultHeight.isSpecified) defaultHeight.rdp else DefaultIconSize.rdp
    val vWidth = if (viewportWidth.isNaN()) defWidth.value else viewportWidth.rf
    val vHeight = if (viewportHeight.isNaN()) defHeight.value else viewportHeight.rf

    val builder =
        RemoteImageVector.Builder(
            defaultWidth = defWidth,
            defaultHeight = defHeight,
            viewportWidth = vWidth,
            viewportHeight = vHeight,
            tintColor = if (tintColor == Color.Unspecified) null else RemoteColor(tintColor),
            name = name,
            tintBlendMode = tintBlendMode.toRemoteBlendMode(),
            autoMirror = autoMirror,
        )

    fun addGroupToBuilder(group: VectorGroup) {
        for (i in 0 until group.size) {
            val node = group[i]
            if (node is VectorPath) {
                builder.addPath(
                    pathData = node.pathData.toRemotePathNodes(),
                    pathFillType = node.pathFillType.toRemotePathFillType(),
                    name = node.name,
                    fill = node.fill?.toRemoteBrush(),
                    fillAlpha = node.fillAlpha.rf,
                    stroke = node.stroke?.toRemoteBrush(),
                    strokeAlpha = node.strokeAlpha.rf,
                    strokeLineWidth = node.strokeLineWidth.rf,
                    strokeLineCap = node.strokeLineCap.toRemoteStrokeCap(),
                    strokeLineJoin = node.strokeLineJoin.toRemoteStrokeJoin(),
                    strokeLineMiter = node.strokeLineMiter.rf,
                    trimPathStart = node.trimPathStart.rf,
                    trimPathEnd = node.trimPathEnd.rf,
                    trimPathOffset = node.trimPathOffset.rf,
                )
            } else if (node is VectorGroup) {
                builder.addGroup(
                    name = node.name,
                    rotate = node.rotation.rf,
                    pivotX = node.pivotX.rf,
                    pivotY = node.pivotY.rf,
                    scaleX = node.scaleX.rf,
                    scaleY = node.scaleY.rf,
                    translationX = node.translationX.rf,
                    translationY = node.translationY.rf,
                    clipPathData = node.clipPathData.toRemotePathNodes(),
                )
                addGroupToBuilder(node)
                builder.clearGroup()
            }
        }
    }

    addGroupToBuilder(root)
    return builder.build()
}
