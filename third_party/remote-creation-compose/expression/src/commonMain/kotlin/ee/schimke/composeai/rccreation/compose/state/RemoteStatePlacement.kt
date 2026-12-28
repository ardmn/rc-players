@file:OptIn(ExperimentalAtomicApi::class)

package ee.schimke.composeai.rccreation.compose.state

import androidx.annotation.RestrictTo
import kotlin.concurrent.atomics.AtomicLong
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.concurrent.atomics.incrementAndFetch

// LOCAL PATCH (rc-players): how a state made in the content of a vendor's container is told from
// one made outside it, which is what decides whether each copy of the content has one of its own
// (docs/design/RC_OEM_EXTENSIONS.md). Nothing about a `MutableRemoteFloat` says where it was
// remembered, but it was made while that content was composed, so the order things are made in
// does.

/** Counts what is made, in order: a mutable state, or a container's content. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public object RemoteStateClock {
    private val last = AtomicLong(0L)

    /** A moment after every one before it; never 0. */
    public fun next(): Long = last.incrementAndFetch()
}

/** Says where in a document a mutable state is declared. */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public interface RemoteStatePlacement {
    /** Has [declare] write the declaration of [state], made at [madeAt], and returns its id. */
    public fun declare(state: Any, madeAt: Long, declare: () -> Int): Int

    /**
     * Runs [content] within a [declare], for what the state's initial value reads: that is declared
     * as anything else is, and not where the state is.
     */
    public fun outside(content: () -> Unit)
}
