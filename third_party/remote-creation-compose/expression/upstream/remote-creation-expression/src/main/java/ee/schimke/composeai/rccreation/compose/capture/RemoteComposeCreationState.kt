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

package ee.schimke.composeai.rccreation.compose.capture

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.common.RcJournaledMap
import ee.schimke.composeai.rccreation.common.RcJournaledSet
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import ee.schimke.composeai.rccreation.common.Utils
import ee.schimke.composeai.rccreation.compose.layout.RemoteComponentToken
import ee.schimke.composeai.rccreation.compose.state.BaseRemoteStateCacheKey
import ee.schimke.composeai.rccreation.compose.state.MeshExpressionLowering
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteValue
import ee.schimke.composeai.rccreation.compose.state.RemoteColorConstantCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteConstantCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteNamedCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteOperationCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteStateCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteStateIdKey
import ee.schimke.composeai.rccreation.compose.state.RemoteStateInstanceKey
import ee.schimke.composeai.rccreation.compose.state.RemoteStatePlacement
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.nanIdContentEquals
import ee.schimke.composeai.rccreation.compose.state.nanIdContentHashCode
import ee.schimke.composeai.rccreation.compose.state.requireRemoteValueAccess
import ee.schimke.composeai.rccreation.document.MaybeVariableFloat
import ee.schimke.composeai.rccreation.document.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.document.RemoteFloatId
import ee.schimke.composeai.rccreation.document.RemoteIntId
import ee.schimke.composeai.rccreation.document.isRetired
import kotlin.jvm.JvmName

/** Provider for resolving a layout component's [RemoteComponentToken] during rendering. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun interface RemoteComponentTokenProvider {
    /** Returns the [RemoteComponentToken] for the active layout component, or `null` if none. */
    public fun getOrCreateComponentToken(): RemoteComponentToken?
}

/** Scope providing access to a [RemoteDocumentWriter] document. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public interface RemoteDocumentScope {
    @get:RestrictTo(RestrictTo.Scope.LIBRARY_GROUP) public val document: RemoteDocumentWriter

    /** Resolves the active [RemoteComponentToken] for this scope, or `null` if none is bound. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun resolveComponentToken(): RemoteComponentToken? = null
}

/** Base state for remote creation, holding expression caches and variable ID mappings. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public open class RemoteComposeCreationState : RemoteDocumentScope {
    public override lateinit var document: RemoteDocumentWriter
    public open lateinit var remoteDensity: RemoteDensity

    /**
     * Ids of float expressions already written to [document], keyed by their lowered RPN array and
     * optional animation. Used to write each distinct expression only once.
     */
    internal val floatExpressionIds: RcJournaledMap<LoweredFloatExpressionKey, Int> =
        RcJournaledMap(RcRenderJournal.STATE_FLOAT_EXPRESSION_IDS, ::recording)

    /**
     * Ids of integer expressions already written to [document], keyed by their lowered RPN array.
     * Used to write each distinct expression only once.
     */
    internal val intExpressionIds: RcJournaledMap<LoweredIntExpressionKey, Int> =
        RcJournaledMap(RcRenderJournal.STATE_INT_EXPRESSION_IDS, ::recording)
    public var ready: Boolean = true
    public val remoteVariableToId: RcJournaledMap<RemoteStateCacheKey, Int> =
        RcJournaledMap(RcRenderJournal.STATE_VARIABLE_IDS, ::recording)

    /**
     * LOCAL PATCH (rc-players): what records the parts of a render (`RcRenderJournal`), or null:
     * what this state shares from one component to the next is reported to it.
     */
    public var journal: RcRenderJournal? = null
        set(value) {
            field = value
            value?.register(floatExpressionIds, RcRenderJournal.STATE_FLOAT_EXPRESSION_IDS)
            value?.register(intExpressionIds, RcRenderJournal.STATE_INT_EXPRESSION_IDS)
            value?.register(remoteVariableToId, RcRenderJournal.STATE_VARIABLE_IDS)
            value?.register(floatArrayCache, RcRenderJournal.STATE_FLOAT_ARRAYS)
            value?.register(longArrayCache, RcRenderJournal.STATE_LONG_ARRAYS)
            value?.register(emittedNamedVariables, RcRenderJournal.STATE_NAMED_VARIABLES)
            value?.register(claimedComponentIds, RcRenderJournal.STATE_CLAIMED_COMPONENT_IDS)
            value?.register(
                tokenStates,
                RcRenderJournal.STATE_TOKENS,
                RcRenderJournal.STATE_LATE_COMPONENT_VALUES,
            )
            value?.register(
                registers,
                RcRenderJournal.STATE_NEXT_COMPONENT_ID,
                RcRenderJournal.STATE_LAST_COMPONENT_ID,
                RcRenderJournal.STATE_DATA_ID_SCOPE,
            )
        }

    /** The journal, while a part is recorded. */
    @PublishedApi internal fun recording(): RcRenderJournal? = journal?.takeIf { it.recording }

    /**
     * LOCAL PATCH (rc-players): keys the data ids allocated from here on by [key] (0 for none), in
     * this state's caches and in the writer; see [dataIdScopeKey].
     */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun setDataIdScope(key: Long) {
        dataIdScopeKey = key
        document.dataIdScope(key)
    }

    /** LOCAL PATCH (rc-players): the data id scope of a named variable: its name, hashed. */
    @PublishedApi
    internal fun namedDataIdScope(key: RemoteNamedCacheKey): Long {
        var h = -0x340d631b7bdddcdbL
        for (c in key.domain.prefixed(key.name)) {
            h = (h xor c.code.toLong()) * 0x100000001b3L
        }
        return if (h == 0L) 1L else h
    }

    /**
     * LOCAL PATCH (rc-players): whether a recorded part can start or end here: no canvas drawing is
     * open, whose scope would evict what the part caches without the part knowing.
     */
    @get:RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public val atPartBoundary: Boolean
        get() = canvasOperationsScopes.isEmpty()

    /** LOCAL PATCH (rc-players): something a recorded part cannot be copied for. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun notRecordable(reason: String) {
        recording()?.uncacheable(reason)
    }

    private fun readRegister(table: Int, value: Any?) {
        recording()?.read(table, RcRenderJournal.REGISTER, value)
    }

    private fun writeRegister(table: Int, value: Any?) {
        recording()?.write(table, RcRenderJournal.REGISTER, value)
    }

    private val registers =
        object : RcRenderJournal.Owner {
            override fun current(table: Int, key: Any?): Any? =
                when (table) {
                    RcRenderJournal.STATE_NEXT_COMPONENT_ID -> nextComponentIdValue
                    RcRenderJournal.STATE_LAST_COMPONENT_ID -> lastComponentIdValue
                    RcRenderJournal.STATE_DATA_ID_SCOPE -> dataIdScopeKeyValue
                    else -> error("Not a creation state register: $table")
                }

            override fun apply(table: Int, key: Any?, value: Any?) {
                when (table) {
                    RcRenderJournal.STATE_NEXT_COMPONENT_ID -> nextComponentIdValue = value as Int
                    RcRenderJournal.STATE_LAST_COMPONENT_ID -> lastComponentIdValue = value as Int
                    RcRenderJournal.STATE_DATA_ID_SCOPE -> dataIdScopeKeyValue = value as Long
                    else -> error("Not a creation state register: $table")
                }
            }
        }

    /**
     * LOCAL PATCH (rc-players): the data id scope being written (a component's composition key, 0
     * for none), set with the writer's `dataIdScope`. Under one, a constant is shared only within
     * it: shared between components, it would be declared by whichever wrote it first, and a
     * component that did not change would write different bytes when another one before it began to
     * use the same constant. A document that changes by changesets needs a component that did not
     * change to write what it wrote before (rc-players' RC_CHANGESETS.md). Variables and
     * expressions stay shared: they are state, which every component that reads it must share.
     */
    public var dataIdScopeKey: Long
        get() = dataIdScopeKeyValue.also { readRegister(RcRenderJournal.STATE_DATA_ID_SCOPE, it) }
        set(value) {
            writeRegister(RcRenderJournal.STATE_DATA_ID_SCOPE, value)
            dataIdScopeKeyValue = value
        }

    private var dataIdScopeKeyValue: Long = 0L

    @PublishedApi
    internal fun scopedCacheKey(key: RemoteStateCacheKey): RemoteStateCacheKey =
        if (
            dataIdScopeKey != 0L &&
                (key is RemoteConstantCacheKey || key is RemoteColorConstantCacheKey)
        ) {
            ScopedConstantCacheKey(dataIdScopeKey, key)
        } else {
            key
        }

    /** LOCAL PATCH (rc-players): [key] within [scope]; see [dataIdScopeKey]. */
    private class ScopedConstantCacheKey(val scope: Long, val key: RemoteStateCacheKey) :
        RemoteStateCacheKey by key {
        override fun equals(other: Any?): Boolean =
            other is ScopedConstantCacheKey && other.scope == scope && other.key == key

        override fun hashCode(): Int = 31 * scope.hashCode() + key.hashCode()
    }

    public val floatArrayCache: RcJournaledMap<RemoteStateCacheKey, FloatArray> =
        RcJournaledMap(RcRenderJournal.STATE_FLOAT_ARRAYS, ::recording)
    public val longArrayCache: RcJournaledMap<RemoteStateCacheKey, LongArray> =
        RcJournaledMap(RcRenderJournal.STATE_LONG_ARRAYS, ::recording)
    private val emittedNamedVariables: RcJournaledMap<String, RemoteStateCacheKey> =
        RcJournaledMap(RcRenderJournal.STATE_NAMED_VARIABLES, ::recording)

    /**
     * Per-document emission state for a [RemoteComponentToken] during a single render pass.
     *
     * Cleared by [clearDocumentCaches] when starting a new document capture.
     */
    private class TokenComponentState {
        /**
         * Allocated variable IDs indexed by `RemoteComponentToken.PROP_*`.
         *
         * [NO_VARIABLE_ID] (`-1`) means no variable has been allocated for that property in the
         * current [document] yet; otherwise holds the integer variable ID reserved or emitted for
         * that component property.
         */
        val variableIds: IntArray = IntArray(RemoteComponentToken.PROP_COUNT) { NO_VARIABLE_ID }

        /**
         * Bitmask indexed by `RemoteComponentToken.PROP_*` (`1 shl propIndex`) tracking which
         * `ComponentValue` operations have already been written into the owning component's body in
         * [document].
         */
        var emittedMask: Int = 0

        /**
         * `true` while the [document] writer cursor is directly inside the owning component's body
         * (before any child components are emitted), when `document.addComponent*Value()` binds to
         * the owning component's `lastComponentId`. Set back to `false` by
         * [disableDirectComponentEmission] before child nodes render and by [endComponentContent].
         */
        var canEmitDirectly: Boolean = false

        /**
         * Explicit wire component ID to target if `document.buffer.lastComponentId` has moved away
         * from the owning component when [endComponentContent] flushes deferred values, or `-1`
         * when `LayoutComponent.inflate()` rewrites `ComponentValue` IDs from the container body.
         */
        var componentId: Int = -1

        // LOCAL PATCH (rc-players): whether the writer is in the owning component, between a
        // [beginComponentContent] and its [endComponentContent]; see [getComponentValue].
        var inside: Boolean = false

        companion object {
            const val NO_VARIABLE_ID: Int = -1
        }
    }

    private val tokenComponentStates: HashMap<RemoteComponentToken, TokenComponentState> = HashMap()

    /**
     * LOCAL PATCH (rc-players): a token's state in this render and what was asked of it, as one
     * cell of a recorded part (`RcRenderJournal`): a component that asks for its own size writes
     * the value in its own bytes and is copied with it; one that asks for another's depends on that
     * one's state and leaves it changed.
     */
    private data class TokenSnapshot(
        val requestedMask: Int,
        val componentId: Int?,
        val variableIds: List<Int>?,
        val emittedMask: Int,
        val canEmitDirectly: Boolean,
        val inside: Boolean,
    )

    private fun tokenSnapshot(token: RemoteComponentToken): TokenSnapshot {
        val state = tokenComponentStates[token]
        return TokenSnapshot(
            token.saveRequested(),
            state?.componentId,
            state?.variableIds?.toList(),
            state?.emittedMask ?: 0,
            state?.canEmitDirectly ?: false,
            state?.inside ?: false,
        )
    }

    private inline fun <T> tracking(token: RemoteComponentToken, block: () -> T): T {
        val journal = recording() ?: return block()
        journal.read(RcRenderJournal.STATE_TOKENS, token, tokenSnapshot(token))
        try {
            return block()
        } finally {
            journal.write(RcRenderJournal.STATE_TOKENS, token, tokenSnapshot(token))
        }
    }

    /** LOCAL PATCH (rc-players): see [RemoteComponentToken.observer]. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public val tokenObserver: RemoteComponentToken.Observer =
        RemoteComponentToken.Observer { token, before ->
            recording()?.let {
                it.read(
                    RcRenderJournal.STATE_TOKENS,
                    token,
                    tokenSnapshot(token).copy(requestedMask = before),
                )
                it.write(RcRenderJournal.STATE_TOKENS, token, tokenSnapshot(token))
            }
        }

    private val tokenStates =
        object : RcRenderJournal.Owner {
            override fun current(table: Int, key: Any?): Any? =
                if (table == RcRenderJournal.STATE_TOKENS) {
                    tokenSnapshot(key as RemoteComponentToken)
                } else {
                    lateComponentValues.toList()
                }

            override fun apply(table: Int, key: Any?, value: Any?) {
                if (table == RcRenderJournal.STATE_LATE_COMPONENT_VALUES) {
                    lateComponentValues.clear()
                    @Suppress("UNCHECKED_CAST")
                    lateComponentValues.addAll(value as List<LateComponentValue>)
                    return
                }
                val token = key as RemoteComponentToken
                val saved = value as TokenSnapshot
                token.restoreRequested(saved.requestedMask)
                if (saved.componentId == null) {
                    tokenComponentStates.remove(token)
                    return
                }
                val state = tokenComponentStates.getOrPut(token) { TokenComponentState() }
                state.componentId = saved.componentId
                saved.variableIds!!.forEachIndexed { i, id -> state.variableIds[i] = id }
                state.emittedMask = saved.emittedMask
                state.canEmitDirectly = saved.canEmitDirectly
                state.inside = saved.inside
            }
        }

    /**
     * The [RemoteComponentTokenProvider] currently rendering its content or canvas commands, used
     * to resolve component tokens from scopes that are not tied to a specific modifier node.
     */
    public var currentRenderingNode: RemoteComponentTokenProvider? = null

    public override fun resolveComponentToken(): RemoteComponentToken? =
        currentRenderingNode?.getOrCreateComponentToken()?.also { it.observer = tokenObserver }

    /**
     * Marks the start of [token]'s component body in [document] and emits `ComponentValue`
     * operations for any properties already requested on [token] (either from an earlier expression
     * evaluation in this render pass or recorded on [token] during a prior pass).
     */
    public fun beginComponentContent(token: RemoteComponentToken, componentId: Int = -1): Unit =
        tracking(token) { beginComponentContentTracked(token, componentId) }

    private fun beginComponentContentTracked(token: RemoteComponentToken, componentId: Int) {
        val state = tokenComponentStates.getOrPut(token) { TokenComponentState() }
        if (componentId != -1) {
            state.componentId = componentId
        }
        state.canEmitDirectly = true
        state.inside = true
        for (propIndex in 0 until RemoteComponentToken.PROP_COUNT) {
            val bit = 1 shl propIndex
            if ((state.emittedMask and bit) != 0) continue
            val existingId = state.variableIds[propIndex]
            if (existingId != TokenComponentState.NO_VARIABLE_ID) {
                // KMP (rc-players): the component's id, as `endComponentContent` passes it: the
                // fork's writer has no `lastComponentId` of its own to bind to.
                document.bindComponentValue(
                    RemoteFloatId(existingId),
                    RemoteComponentToken.toComponentValueType(propIndex),
                    state.componentId,
                )
                state.emittedMask = state.emittedMask or bit
            } else if (token.isRequested(propIndex)) {
                state.variableIds[propIndex] = emitDirectComponentValueId(state, propIndex)
                state.emittedMask = state.emittedMask or bit
            }
        }
    }

    /**
     * Disables direct `ComponentValue` emission for [token] before child components are rendered.
     *
     * Rendering child components updates `document.lastComponentId` to each child's ID, so any
     * [getComponentValue] call for [token] triggered lazily while rendering descendants must
     * reserve a float variable ID instead of emitting directly, leaving the `ComponentValue`
     * operation to be emitted in [endComponentContent] inside [token]'s own container body.
     */
    public fun disableDirectComponentEmission(token: RemoteComponentToken): Unit =
        tracking(token) { tokenComponentStates[token]?.canEmitDirectly = false }

    /**
     * Flushes any deferred `ComponentValue` operations reserved for [token] while rendering its
     * children, writing them into [token]'s component body before the container closes.
     */
    public fun endComponentContent(token: RemoteComponentToken): Unit =
        tracking(token) { endComponentContentTracked(token) }

    private fun endComponentContentTracked(token: RemoteComponentToken) {
        val state = tokenComponentStates[token] ?: return
        state.canEmitDirectly = false
        state.inside = false
        for (propIndex in 0 until RemoteComponentToken.PROP_COUNT) {
            val bit = 1 shl propIndex
            if ((state.emittedMask and bit) != 0) continue
            val reservedId = state.variableIds[propIndex]
            if (reservedId != TokenComponentState.NO_VARIABLE_ID) {
                val type = RemoteComponentToken.toComponentValueType(propIndex)
                document.bindComponentValue(RemoteFloatId(reservedId), type, state.componentId)
                state.emittedMask = state.emittedMask or bit
            }
        }
    }

    /**
     * Returns the NaN-encoded float variable value representing [propIndex] (`PROP_WIDTH`,
     * `PROP_HEIGHT`, etc.) for the layout component identified by [token].
     *
     * Reuses the existing variable ID if already allocated in this [document]. Otherwise, if the
     * writer is currently directly inside [token]'s body ([TokenComponentState.canEmitDirectly]),
     * emits the `ComponentValue` operation immediately; if called before [beginComponentContent] or
     * while rendering descendants, reserves a float variable via
     * [RemoteDocumentWriter.allocateFloatId] so [beginComponentContent] or [endComponentContent]
     * binds it to [token]'s component body.
     */
    internal fun getComponentValue(token: RemoteComponentToken, propIndex: Int): Float =
        tracking(token) { getComponentValueTracked(token, propIndex) }

    private fun getComponentValueTracked(token: RemoteComponentToken, propIndex: Int): Float {
        token.markRequested(propIndex)
        val state = tokenComponentStates.getOrPut(token) { TokenComponentState() }
        val existingId = state.variableIds[propIndex]
        if (existingId != TokenComponentState.NO_VARIABLE_ID) {
            return Utils.asNan(existingId)
        }
        val allocatedId =
            if (state.canEmitDirectly) {
                state.emittedMask = state.emittedMask or (1 shl propIndex)
                emitDirectComponentValueId(state, propIndex)
            } else if (state.componentId != -1 && !state.inside) {
                // LOCAL PATCH (rc-players): asked for after the component has been written (a later
                // sibling sized from it). Nothing more can be written in it, and written where it
                // is asked for it would be another component's. It is written after the root
                // ([writeLateComponentValues]), where a player finds its component by the id it
                // names. Upstream reserves a variable no `ComponentValue` ever binds.
                state.emittedMask = state.emittedMask or (1 shl propIndex)
                val reserved = document.allocateFloatId().id
                recording()
                    ?.read(
                        RcRenderJournal.STATE_LATE_COMPONENT_VALUES,
                        RcRenderJournal.REGISTER,
                        lateComponentValues.toList(),
                    )
                lateComponentValues.add(LateComponentValue(state.componentId, propIndex, reserved))
                recording()
                    ?.write(
                        RcRenderJournal.STATE_LATE_COMPONENT_VALUES,
                        RcRenderJournal.REGISTER,
                        lateComponentValues.toList(),
                    )
                reserved
            } else {
                document.allocateFloatId().id
            }
        state.variableIds[propIndex] = allocatedId
        return Utils.asNan(allocatedId)
    }

    /**
     * Emits the `ComponentValue` operation for [propIndex] onto [document]'s current component via
     * [RemoteDocumentWriter.addComponentValue] and returns its integer variable ID.
     */
    // KMP (rc-players): bound to the owning component by its id, where upstream's
    // `addComponentValue` binds to the Java buffer's `lastComponentId`.
    private fun emitDirectComponentValueId(state: TokenComponentState, propIndex: Int): Int =
        Utils.idFromNan(componentValue(state.componentId, propIndex))

    // KMP (rc-players): writes the `ComponentValue` [propIndex] of [componentId] and returns its
    // variable, for `RemoteFloatContext`, which names the component by its id; see there.
    internal fun componentValue(componentId: Int, propIndex: Int): Float {
        val id = document.allocateFloatId()
        document.bindComponentValue(
            id,
            RemoteComponentToken.toComponentValueType(propIndex),
            componentId,
        )
        return Utils.asNan(id.id)
    }

    // LOCAL PATCH (rc-players): see [getComponentValue].
    private data class LateComponentValue(
        val componentId: Int,
        val propIndex: Int,
        val variableId: Int,
    )

    private val lateComponentValues = ArrayList<LateComponentValue>()

    /**
     * LOCAL PATCH (rc-players): writes the `ComponentValue`s asked for after their components were
     * written. Called once the root has ended: AndroidX's `CoreDocument.registerVariables` binds a
     * value outside every component to the component it names, if that component comes before it in
     * the document; one ahead of the root finds no component.
     */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun writeLateComponentValues() {
        for (value in lateComponentValues) {
            document.bindComponentValue(
                RemoteFloatId(value.variableId),
                RemoteComponentToken.toComponentValueType(value.propIndex),
                value.componentId,
            )
        }
        lateComponentValues.clear()
    }

    // KMP (rc-players): the Kotlin writer takes a component's id from its caller and has no
    // `buffer.lastComponentId` to read while a render is being recorded, so the ids are allocated
    // and the last one recorded is tracked here.
    private var nextComponentId: Int
        get() = nextComponentIdValue.also {
            readRegister(RcRenderJournal.STATE_NEXT_COMPONENT_ID, it)
        }
        set(value) {
            writeRegister(RcRenderJournal.STATE_NEXT_COMPONENT_ID, value)
            nextComponentIdValue = value
        }

    private var nextComponentIdValue = -1_000_000

    /**
     * The last component (a layout's content section) recorded so far, in document order: the
     * component a size expression bound to no component token refers to, as
     * `RemoteComposeBuffer.lastComponentId` is upstream. The fork's [RemoteDocumentWriter] answers
     * its `lastComponentId` from this.
     */
    @get:RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    @set:RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public var lastComponentId: Int
        get() = lastComponentIdValue.also {
            readRegister(RcRenderJournal.STATE_LAST_COMPONENT_ID, it)
        }
        set(value) {
            writeRegister(RcRenderJournal.STATE_LAST_COMPONENT_ID, value)
            lastComponentIdValue = value
        }

    private var lastComponentIdValue = -1

    /** Allocates the id of the next component recorded in this render. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun allocateComponentId(): Int = nextComponentId--

    // LOCAL PATCH (rc-players): explicit ids already used in this render; see ComponentIdModifier.
    private val claimedComponentIds =
        RcJournaledSet<Int>(
            RcRenderJournal.STATE_CLAIMED_COMPONENT_IDS,
            ::recording,
            addReads = true,
        )

    /** Claims [id] for one component of this render; false if another already has it. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun claimComponentId(id: Int): Boolean = claimedComponentIds.add(id)

    /**
     * LOCAL PATCH (rc-players): restarts component ids, so re-rendering the same retained tree
     * gives the same ids. Without it every render of a live composition shifts all of them, and
     * nothing keyed on a component id (editor bounds, player state) survives an edit.
     */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun resetComponentIds() {
        nextComponentId = -1_000_000
        lastComponentId = -1
        claimedComponentIds.clear()
        tokenComponentStates.clear()
        lateComponentValues.clear()
        currentRenderingNode = null
    }

    // LOCAL PATCH (rc-players): set while a 2D mesh channel is lowered, which keeps what reads
    // `u`/`v` inline and bypasses the array cache; see `MeshExpressionLowering.kt`.
    @PublishedApi internal var meshExpressionLowering: MeshExpressionLowering? = null

    @PublishedApi
    internal fun recordNamedVariable(key: RemoteStateCacheKey) {
        if (key is RemoteNamedCacheKey) {
            val prefixedName = key.domain.prefixed(key.name)
            val existing = emittedNamedVariables[prefixedName]
            check(existing == null || existing === key) {
                "Duplicate named variable: $prefixedName"
            }
            emittedNamedVariables[prefixedName] = key
        }
    }

    /**
     * Returns the cached [FloatArray] for [key], or computes and caches it using [compute].
     *
     * @param key cache key identifying the float expression
     * @param compute provider invoked on cache miss
     */
    public inline fun getOrPutFloatArray(
        key: RemoteStateCacheKey,
        crossinline compute: () -> FloatArray,
    ): FloatArray {
        // LOCAL PATCH (rc-players): a 2D mesh channel's arrays are never cached.
        if (meshExpressionLowering != null) return compute()
        // LOCAL PATCH (rc-players): an array that reads an id of a body that has ended is lowered
        // again; see [readsRetiredId].
        floatArrayCache[key]?.let { if (!readsRetiredId(it)) return it }
        recordNamedVariable(key)
        val computed = compute()
        floatArrayCache[key] = computed
        recordScopedFloatArrayKey(key)
        return computed
    }

    /**
     * Returns the cached [LongArray] for [key], or computes and caches it using [compute].
     *
     * @param key cache key identifying the integer expression
     * @param compute provider invoked on cache miss
     */
    public inline fun getOrPutLongArray(
        key: RemoteStateCacheKey,
        crossinline compute: () -> LongArray,
    ): LongArray {
        // LOCAL PATCH (rc-players): as for a float array; see [readsRetiredId].
        longArrayCache[key]?.let { if (!readsRetiredId(it)) return it }
        recordNamedVariable(key)
        val computed = compute()
        longArrayCache[key] = computed
        recordScopedLongArrayKey(key)
        return computed
    }

    /**
     * Returns the id of a float expression with the same lowered [array] and [animation] that was
     * already written to [document], or calls [write] to write it and caches the resulting id.
     */
    internal inline fun getOrPutFloatExpressionId(
        array: FloatArray,
        animation: FloatArray?,
        crossinline write: () -> RemoteFloatId,
    ): Int {
        val key = LoweredFloatExpressionKey(array, animation)
        val existing = floatExpressionIds[key] ?: -1
        // LOCAL PATCH (rc-players): not an id of a body that has ended; see [readsRetiredId].
        if (existing != -1 && !document.isRetired(existing)) return existing
        val id = write().id
        floatExpressionIds.put(key, id)
        recordScopedFloatExpressionKey(key)
        return id
    }

    /**
     * Returns the id of an integer expression with the same lowered [array] that was already
     * written to [document], or calls [write] to write it and caches the resulting id.
     */
    internal inline fun getOrPutIntExpressionId(
        array: LongArray,
        crossinline write: () -> RemoteIntId,
    ): Int {
        val key = LoweredIntExpressionKey(array)
        val existing = intExpressionIds[key] ?: -1
        // LOCAL PATCH (rc-players): not an id of a body that has ended; see [readsRetiredId].
        if (existing != -1 && !document.isRetired(existing)) return existing
        val id = write().id
        intExpressionIds.put(key, id)
        recordScopedIntExpressionKey(key)
        return id
    }

    /**
     * LOCAL PATCH (rc-players): whether a lowered expression reads an id the writer has retired.
     *
     * What a loop, pattern or for-each body computes from its own ids (its index, parameters or
     * item) is declared in that body, and the writer retires those ids when the body ends: a player
     * computes them in the body only, or gives them new ids each time it expands it. These caches
     * are not scoped to a body, so an entry made in one is checked before it is answered outside
     * it, and made again there. Upstream's caches have no such check, and its writer declares in
     * place, so an id a nested body declared is answered for the body around it.
     */
    @PublishedApi
    internal fun readsRetiredId(array: FloatArray): Boolean {
        for (value in array) {
            if (value.isNaN() && document.isRetired(Utils.idFromNan(value))) return true
        }
        return false
    }

    @PublishedApi
    internal fun readsRetiredId(array: LongArray): Boolean {
        for (value in array) {
            if (
                value >= INTEGER_ID_OFFSET &&
                    document.isRetired((value - INTEGER_ID_OFFSET).toInt())
            ) {
                return true
            }
        }
        return false
    }

    // LOCAL PATCH (rc-players): alpha25 dropped upstream's canvas scope frames; the fork keeps
    // them. Its writer declares an expression where it is first asked for, so one first asked for
    // in a canvas's drawing is evaluated only when that canvas paints. Evicting what a canvas
    // cached
    // when it ends keeps a later layout, modifier or canvas from reading that paint-only id: it
    // declares the expression again where it is. Named variables are not evicted; they stay
    // document-wide, declared once.
    private class CanvasOperationsScopeFrame {
        val floatExpressionKeys: ArrayList<LoweredFloatExpressionKey> = ArrayList()
        val intExpressionKeys: ArrayList<LoweredIntExpressionKey> = ArrayList()
        val variableKeys: ArrayList<RemoteStateCacheKey> = ArrayList()
        val floatArrayKeys: ArrayList<RemoteStateCacheKey> = ArrayList()
        val longArrayKeys: ArrayList<RemoteStateCacheKey> = ArrayList()
    }

    private val canvasOperationsScopes: ArrayList<CanvasOperationsScopeFrame> = ArrayList()

    // LOCAL PATCH (rc-players): for what has to know whether it is written as drawing or among a
    // layout's operations (`RemoteTextMeasurer`).
    /** Whether a canvas's drawing (`CanvasOperations` or `CanvasContent`) is being written. */
    @get:RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public val isInCanvasOperationsScope: Boolean
        get() = canvasOperationsScopes.isNotEmpty()

    /**
     * Enters a paint-scoped canvas block (`CanvasOperations` or `CanvasContent`).
     *
     * Expressions emitted into [document] while a canvas block is active live inside that canvas
     * container's operation list and are only re-evaluated during `paint()`, not during
     * `measure()`. Tracking and evicting newly cached computed expressions when the block exits
     * preserves common subexpression elimination within the canvas block while preventing
     * subsequent sibling or child layout/modifier expressions from referencing paint-only
     * expression IDs.
     */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun enterCanvasOperationsScope() {
        canvasOperationsScopes.add(CanvasOperationsScopeFrame())
    }

    /** Exits the current paint-scoped canvas block and evicts computed expressions added in it. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun exitCanvasOperationsScope() {
        val frame = canvasOperationsScopes.removeAt(canvasOperationsScopes.lastIndex)
        for (i in 0 until frame.floatExpressionKeys.size) {
            floatExpressionIds.remove(frame.floatExpressionKeys[i])
        }
        for (i in 0 until frame.intExpressionKeys.size) {
            intExpressionIds.remove(frame.intExpressionKeys[i])
        }
        for (i in 0 until frame.variableKeys.size) {
            remoteVariableToId.remove(frame.variableKeys[i])
        }
        for (i in 0 until frame.floatArrayKeys.size) {
            floatArrayCache.remove(frame.floatArrayKeys[i])
        }
        for (i in 0 until frame.longArrayKeys.size) {
            longArrayCache.remove(frame.longArrayKeys[i])
        }
    }

    /**
     * Runs [block] inside a paint-scoped canvas expression cache frame.
     *
     * @see enterCanvasOperationsScope
     */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public inline fun <T> withCanvasOperationsScope(block: () -> T): T {
        enterCanvasOperationsScope()
        try {
            return block()
        } finally {
            exitCanvasOperationsScope()
        }
    }

    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun recordScopedFloatArrayKey(key: RemoteStateCacheKey) {
        if (canvasOperationsScopes.isNotEmpty() && key !is RemoteNamedCacheKey) {
            canvasOperationsScopes[canvasOperationsScopes.lastIndex].floatArrayKeys.add(key)
        }
    }

    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun recordScopedLongArrayKey(key: RemoteStateCacheKey) {
        if (canvasOperationsScopes.isNotEmpty() && key !is RemoteNamedCacheKey) {
            canvasOperationsScopes[canvasOperationsScopes.lastIndex].longArrayKeys.add(key)
        }
    }

    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun recordScopedVariableKey(key: RemoteStateCacheKey) {
        if (canvasOperationsScopes.isNotEmpty() && key.isCanvasScopedExpressionKey()) {
            canvasOperationsScopes[canvasOperationsScopes.lastIndex].variableKeys.add(key)
        }
    }

    internal fun recordScopedFloatExpressionKey(key: LoweredFloatExpressionKey) {
        if (canvasOperationsScopes.isNotEmpty()) {
            canvasOperationsScopes[canvasOperationsScopes.lastIndex].floatExpressionKeys.add(key)
        }
    }

    internal fun recordScopedIntExpressionKey(key: LoweredIntExpressionKey) {
        if (canvasOperationsScopes.isNotEmpty()) {
            canvasOperationsScopes[canvasOperationsScopes.lastIndex].intExpressionKeys.add(key)
        }
    }

    /** Clears all caches tied to the current [document]. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public fun clearDocumentCaches() {
        floatExpressionIds.clear()
        intExpressionIds.clear()
        remoteVariableToId.clear()
        dataIdScopeKey = 0L
        floatArrayCache.clear()
        longArrayCache.clear()
        emittedNamedVariables.clear()
        tokenComponentStates.clear()
        canvasOperationsScopes.clear()
        currentRenderingNode = null
    }

    /** LOCAL PATCH (rc-players): says where mutable states are declared; null for as they come. */
    @RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
    public var statePlacement: RemoteStatePlacement? = null

    /**
     * LOCAL PATCH (rc-players): [initial], declaring what it reads as if no state were declared.
     */
    internal fun initialValue(initial: () -> FloatArray): FloatArray {
        val placement = statePlacement ?: return initial()
        lateinit var value: FloatArray
        placement.outside { value = initial() }
        return value
    }

    @PublishedApi
    internal inline fun declareState(
        variable: RemoteStateCacheKey,
        crossinline declare: () -> Int,
    ): Int {
        val placement = statePlacement ?: return declare()
        val state = variable as? RemoteStateInstanceKey
        if (state == null || state.madeAt == 0L) return declare()
        return placement.declare(state, state.madeAt) { declare() }
    }

    /**
     * Returns the variable ID cached for [key], or allocates and caches one using [compute].
     *
     * @param key cache key identifying the remote state
     * @param compute allocator invoked on cache miss
     */
    public inline fun getOrPutVariableId(
        variable: RemoteStateCacheKey,
        crossinline compute: () -> Int,
    ): Int {
        val key = scopedCacheKey(variable)
        val id = remoteVariableToId[key] ?: -1
        // LOCAL PATCH (rc-players): not an id of a body that has ended; see [readsRetiredId].
        if (id == -1 || document.isRetired(id)) {
            // LOCAL PATCH (rc-players): a named variable's ids are keyed by its name, not by the
            // component that happens to declare it first: every component that reads it then
            // writes the same id whichever one declares it.
            val named = variable as? RemoteNamedCacheKey
            val outer = dataIdScopeKey
            val nextId =
                if (named != null && outer != 0L) {
                    setDataIdScope(namedDataIdScope(named))
                    try {
                        compute()
                    } finally {
                        setDataIdScope(outer)
                    }
                } else {
                    declareState(variable) { compute() }
                }
            if (variable !in floatArrayCache && variable !in longArrayCache) {
                recordNamedVariable(variable)
            }
            remoteVariableToId.put(key, nextId)
            recordScopedVariableKey(key)
            return nextId
        }
        return id
    }

    /**
     * Returns a new or cached id for [value] within this [RemoteComposeCreationState].
     *
     * @param value The [RemoteValue] for which the ID will be generated.
     * @return The ID of [value] for this [RemoteComposeCreationState].
     */
    // Avoid JVM signature clash with InternalRemoteStateScope's RemoteValue.id extension getter.
    @JvmName("getCreationStateId")
    public fun getId(value: RemoteValue<*>): Int = value.requireRemoteValueAccess().getId(this)

    /**
     * Returns a new or cached long id for [value] within this [RemoteComposeCreationState].
     *
     * @param value The [RemoteValue] for which the ID will be generated.
     * @return The ID of [value] for this [RemoteComposeCreationState] as a long.
     */
    // Avoid JVM signature clash with InternalRemoteStateScope's RemoteValue.longId extension
    // getter.
    @JvmName("getCreationStateLongId")
    public fun getLongId(value: RemoteValue<*>): Long =
        value.requireRemoteValueAccess().getLongId(this)

    /**
     * Returns a new or cached NaN-encoded float id for [value] within this
     * [RemoteComposeCreationState].
     *
     * @param value The [RemoteValue] for which the ID will be generated.
     * @return The ID of [value] encoded in a Float NaN for this [RemoteComposeCreationState].
     */
    // Avoid JVM signature clash with InternalRemoteStateScope's RemoteValue.floatId extension
    // getter.
    @JvmName("getCreationStateFloatId")
    public fun getFloatId(value: RemoteValue<*>): Float =
        value.requireRemoteValueAccess().getFloatId(this)

    /**
     * Returns [value] as a [MaybeVariableFloat] (either a literal float or a variable reference)
     * for this [RemoteComposeCreationState].
     */
    @JvmName("getCreationStateMaybeVariableFloat")
    public fun getMaybeVariableFloat(value: RemoteValue<*>): MaybeVariableFloat =
        value.requireRemoteValueAccess().getMaybeVariableFloat(this)

    /** Returns the underlying encoded [RemoteValue] representation for [value]. */
    public fun asEncoded(value: RemoteValue<*>): RemoteValue<*> =
        value.requireRemoteValueAccess().asEncoded

    /** Returns the underlying encoded [MutableRemoteValue] representation for [value]. */
    public fun asEncodedMutable(value: MutableRemoteValue<*>): MutableRemoteValue<*> =
        value.requireRemoteValueAccess().asEncodedMutable
}

/**
 * Key for a lowered float expression: its RPN [array] plus optional [animation].
 *
 * The arrays contain NaN-encoded variable ids and operators, so equality uses [nanIdContentEquals];
 * [FloatArray.contentEquals] would treat e.g. `[a, b, ADD]` and `[c, d, MUL]` as equal.
 */
internal class LoweredFloatExpressionKey(
    private val array: FloatArray,
    private val animation: FloatArray?,
) {
    private val hashCode = 31 * array.nanIdContentHashCode() + animation.nanIdContentHashCode()

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is LoweredFloatExpressionKey) return false
        return hashCode == other.hashCode &&
            array.nanIdContentEquals(other.array) &&
            animation.nanIdContentEquals(other.animation)
    }

    override fun hashCode(): Int = hashCode
}

/** Key for a lowered integer expression, identified by its RPN [array]. */
internal class LoweredIntExpressionKey(private val array: LongArray) {
    private val hashCode = array.contentHashCode()

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is LoweredIntExpressionKey) return false
        return hashCode == other.hashCode && array.contentEquals(other.array)
    }

    override fun hashCode(): Int = hashCode
}

// LOCAL PATCH (rc-players): where an integer expression's ids start; see `readsRetiredId`.
@PublishedApi internal const val INTEGER_ID_OFFSET: Long = 0x100000000L

// LOCAL PATCH (rc-players): what a canvas scope evicts; see [CanvasOperationsScopeFrame]. A named
// variable stays document-wide.
private fun RemoteStateCacheKey.isCanvasScopedExpressionKey(): Boolean {
    if (this is RemoteOperationCacheKey) return true
    if (this is RemoteConstantCacheKey || this is RemoteStateIdKey || this is RemoteNamedCacheKey) {
        return false
    }
    val state = (this as? BaseRemoteStateCacheKey)?.getState() ?: return false
    return (state is RemoteFloat && state !is MutableRemoteFloat) ||
        (state is RemoteInt && state !is MutableRemoteInt)
}
