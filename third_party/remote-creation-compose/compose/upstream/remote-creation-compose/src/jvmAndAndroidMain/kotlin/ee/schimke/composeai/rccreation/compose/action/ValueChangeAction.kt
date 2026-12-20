/*
 * Copyright 2025 The Android Open Source Project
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

import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteActionData
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteEnum
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteString
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteValue
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteEnum
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.arrayForCreationState
import ee.schimke.composeai.rccreation.compose.state.creationState
import ee.schimke.composeai.rccreation.compose.state.isLiteral

/** Update a value on click. */
internal data class ValueChangeAction<T>(
    public val remoteValue: MutableRemoteValue<T>,
    public val updatedValue: RemoteValue<T>,
) : RemoteAction {
    // KMP (rc-players): `RemoteWriter` takes `RemoteActionData`, where upstream builds
    // `remote-creation-core`'s `Action`.
    override fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> =
        with(this as InternalRemoteStateScope) {
            val actualMutable = creationState.asEncodedMutable(remoteValue)
            val actualValue = creationState.asEncoded(updatedValue)
            val action =
                when (actualMutable) {
                    is MutableRemoteInt -> {
                        actualValue as RemoteInt
                        val array = actualValue.arrayForCreationState(creationState)
                        if (array.isLiteral()) {
                            RemoteActionData.IntegerChange(actualMutable.id, array[0].toInt())
                        } else {
                            RemoteActionData.IntegerExpressionChange(
                                actualMutable.longId,
                                actualValue.longId,
                            )
                        }
                    }
                    is MutableRemoteFloat -> {
                        actualValue as RemoteFloat
                        RemoteActionData.FloatExpressionChange(actualMutable.id, actualValue.id)
                    }
                    is RemoteString -> {
                        actualValue as RemoteString
                        // KMP (rc-players): a value that is not constant is named by its id, where
                        // upstream takes `constantValue` and fails without one.
                        val constantValue = actualValue.constantValueOrNull
                        if (constantValue != null) {
                            RemoteActionData.StringChangeText(actualMutable.id, constantValue)
                        } else {
                            RemoteActionData.StringChange(actualMutable.id, actualValue.id)
                        }
                    }
                    else -> error("Unsupported value change type $actualMutable")
                }
            listOf(action)
        }
}

internal data class ValueFloatChangeAction(
    public val value: MutableRemoteFloat,
    public val updatedValue: Float,
) : RemoteAction {
    // KMP (rc-players): `RemoteWriter` takes `RemoteActionData`, where upstream builds
    // `remote-creation-core`'s `Action`.
    override fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> =
        with(this as InternalRemoteStateScope) {
            listOf(RemoteActionData.FloatChange(value.id, updatedValue))
        }
}

/**
 * Creates a [RemoteAction] that updates the value of a [MutableRemoteInt] to [updatedValue].
 *
 * @param remoteValue The mutable remote integer to be updated.
 * @param updatedValue The new remote integer value to apply.
 * @return A [RemoteAction] representing the value change.
 */
@Stable
public fun valueChangeAction(
    remoteValue: MutableRemoteInt,
    updatedValue: RemoteInt,
): RemoteAction = ValueChangeAction(remoteValue, updatedValue)

/**
 * Creates a [RemoteAction] that updates the value of a [MutableRemoteFloat] to [updatedValue].
 *
 * @param remoteValue The mutable remote float to be updated.
 * @param updatedValue The new remote float value to apply.
 * @return A [RemoteAction] representing the value change.
 */
@Stable
public fun valueChangeAction(
    remoteValue: MutableRemoteFloat,
    updatedValue: RemoteFloat,
): RemoteAction = ValueChangeAction(remoteValue, updatedValue)

/**
 * Creates a [RemoteAction] that updates the value of a [MutableRemoteString] to [updatedValue].
 *
 * @param remoteValue The mutable remote string to be updated.
 * @param updatedValue The new remote string value to apply.
 * @return A [RemoteAction] representing the value change.
 */
@Stable
public fun valueChangeAction(
    remoteValue: MutableRemoteString,
    updatedValue: RemoteString,
): RemoteAction = ValueChangeAction(remoteValue, updatedValue)

/**
 * Creates a [RemoteAction] that updates the value of a [MutableRemoteBoolean] to [updatedValue].
 *
 * Example of toggling a [MutableRemoteBoolean] value on click:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.ClickableValueChangeSample
 * @param remoteValue The mutable remote boolean to be updated.
 * @param updatedValue The new remote boolean value to apply.
 * @return A [RemoteAction] representing the value change.
 */
@Stable
public fun valueChangeAction(
    remoteValue: MutableRemoteBoolean,
    updatedValue: RemoteBoolean,
): RemoteAction = ValueChangeAction(remoteValue, updatedValue)

/**
 * Creates a [RemoteAction] that updates the value of a [MutableRemoteEnum] to [updatedValue].
 *
 * @param T The enum type.
 * @param remoteValue The mutable remote enum to be updated.
 * @param updatedValue The new remote enum value to apply.
 * @return A [RemoteAction] representing the value change.
 */
@Stable
public fun <T : Enum<T>> valueChangeAction(
    remoteValue: MutableRemoteEnum<T>,
    updatedValue: RemoteEnum<T>,
): RemoteAction = ValueChangeAction(remoteValue, updatedValue)
