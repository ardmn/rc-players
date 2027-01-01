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

package ee.schimke.composeai.rccreation.compose.vector

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.rf

/**
 * KMP (rc-players): the nodes of an SVG path string, as Compose UI's `PathParser` reads it, which
 * this module does without. As lenient: any number of commas or none between numbers, anything
 * before a command skipped, and the numbers left over after a command's last full set dropped.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun parseRemotePathNodes(pathData: String): List<RemotePathNode> {
    val nodes = ArrayList<RemotePathNode>()
    val args = ArrayList<Float>()
    var index = 0
    while (index < pathData.length) {
        val command = pathData[index++]
        // Not `e`: that is a float's exponent.
        if (command !in 'a'..'z' && command !in 'A'..'Z' || command == 'e' || command == 'E') {
            continue
        }
        args.clear()
        if (command != 'z' && command != 'Z') {
            val isArc = command == 'a' || command == 'A'
            index = pathData.skipSeparators(index, commas = false)
            while (index < pathData.length) {
                // An arc's two flags are one digit each, and may run into the number after them.
                val isFlag = isArc && args.size in 3..4
                val end =
                    if (isFlag) minOf(index + 1, pathData.length) else pathData.floatEnd(index)
                val value = pathData.substring(index, end).toFloatOrNull() ?: break
                args += value
                index = pathData.skipSeparators(end, commas = true)
            }
        }
        nodes.addCommand(command, args)
    }
    return nodes
}

private fun String.skipSeparators(from: Int, commas: Boolean): Int {
    var index = from
    while (index < length && (this[index] <= ' ' || commas && this[index] == ',')) index++
    return index
}

/** Where the float starting at [from] ends; [from] itself when none starts there. */
private fun String.floatEnd(from: Int): Int {
    fun digits(start: Int): Int {
        var index = start
        while (index < length && this[index] in '0'..'9') index++
        return index
    }

    // A leading `+` ends the numbers, as it does in Compose UI's parser.
    val start = if (this[from] == '-') from + 1 else from
    var index = digits(start)
    var digitCount = index - start
    if (index < length && this[index] == '.') {
        val fraction = digits(index + 1)
        digitCount += fraction - index - 1
        index = fraction
    }
    if (digitCount == 0) return from
    if (index < length && (this[index] == 'e' || this[index] == 'E')) {
        val signed = index + 1 < length && (this[index + 1] == '-' || this[index + 1] == '+')
        val exponent = if (signed) index + 2 else index + 1
        val end = digits(exponent)
        if (end > exponent) return end
    }
    return index
}

private fun MutableList<RemotePathNode>.addCommand(command: Char, args: List<Float>) {
    fun each(size: Int, node: (Int) -> RemotePathNode) {
        for (start in 0..args.size - size step size) add(node(start))
    }
    fun arg(index: Int) = args[index].rf
    fun flag(index: Int) = (args[index] != 0f).rb
    when (command) {
        'z',
        'Z' -> add(RemotePathNode.Close)
        // The pairs after a move's first are lines.
        'm' ->
            each(2) {
                if (it == 0) RemotePathNode.RelativeMoveTo(arg(0), arg(1))
                else RemotePathNode.RelativeLineTo(arg(it), arg(it + 1))
            }
        'M' ->
            each(2) {
                if (it == 0) RemotePathNode.MoveTo(arg(0), arg(1))
                else RemotePathNode.LineTo(arg(it), arg(it + 1))
            }
        'l' -> each(2) { RemotePathNode.RelativeLineTo(arg(it), arg(it + 1)) }
        'L' -> each(2) { RemotePathNode.LineTo(arg(it), arg(it + 1)) }
        'h' -> each(1) { RemotePathNode.RelativeHorizontalTo(arg(it)) }
        'H' -> each(1) { RemotePathNode.HorizontalTo(arg(it)) }
        'v' -> each(1) { RemotePathNode.RelativeVerticalTo(arg(it)) }
        'V' -> each(1) { RemotePathNode.VerticalTo(arg(it)) }
        'c' ->
            each(6) {
                RemotePathNode.RelativeCurveTo(
                    arg(it),
                    arg(it + 1),
                    arg(it + 2),
                    arg(it + 3),
                    arg(it + 4),
                    arg(it + 5),
                )
            }
        'C' ->
            each(6) {
                RemotePathNode.CurveTo(
                    arg(it),
                    arg(it + 1),
                    arg(it + 2),
                    arg(it + 3),
                    arg(it + 4),
                    arg(it + 5),
                )
            }
        's' ->
            each(4) {
                RemotePathNode.RelativeReflectiveCurveTo(
                    arg(it),
                    arg(it + 1),
                    arg(it + 2),
                    arg(it + 3),
                )
            }
        'S' ->
            each(4) {
                RemotePathNode.ReflectiveCurveTo(arg(it), arg(it + 1), arg(it + 2), arg(it + 3))
            }
        'q' ->
            each(4) {
                RemotePathNode.RelativeQuadTo(arg(it), arg(it + 1), arg(it + 2), arg(it + 3))
            }
        'Q' -> each(4) { RemotePathNode.QuadTo(arg(it), arg(it + 1), arg(it + 2), arg(it + 3)) }
        't' -> each(2) { RemotePathNode.RelativeReflectiveQuadTo(arg(it), arg(it + 1)) }
        'T' -> each(2) { RemotePathNode.ReflectiveQuadTo(arg(it), arg(it + 1)) }
        'a' ->
            each(7) {
                RemotePathNode.RelativeArcTo(
                    arg(it),
                    arg(it + 1),
                    arg(it + 2),
                    flag(it + 3),
                    flag(it + 4),
                    arg(it + 5),
                    arg(it + 6),
                )
            }
        'A' ->
            each(7) {
                RemotePathNode.ArcTo(
                    arg(it),
                    arg(it + 1),
                    arg(it + 2),
                    flag(it + 3),
                    flag(it + 4),
                    arg(it + 5),
                    arg(it + 6),
                )
            }
        else -> throw IllegalArgumentException("Unknown command for: $command")
    }
}
