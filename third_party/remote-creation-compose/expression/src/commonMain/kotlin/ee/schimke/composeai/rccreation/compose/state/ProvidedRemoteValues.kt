package ee.schimke.composeai.rccreation.compose.state

import androidx.annotation.RestrictTo
import androidx.compose.runtime.annotation.RememberInComposition
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState
import ee.schimke.composeai.rccreation.document.NanEncoding
import ee.schimke.composeai.rccreation.document.RemoteFloatId

// Values whose id is declared by something this module does not know: a vendor's operation, which
// `:rc-creation-compose` writes. Each has its id declared once per document, by the first thing
// that reads it, as any other value's is; two made by two calls are two values.

/** A float whose id [declare] writes the declaration of, and returns. */
@RememberInComposition
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun ProvidedRemoteFloat(declare: (RemoteComposeCreationState) -> Int): RemoteFloat =
    MutableRemoteFloatImpl(
        cacheKey = RemoteStateInstanceKey(),
        idProvider = { creationState -> RemoteFloatId(declare(creationState)) },
    )

/** An integer whose id [declare] writes the declaration of, and returns. */
@RememberInComposition
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun ProvidedRemoteInt(declare: (RemoteComposeCreationState) -> Int): RemoteInt =
    MutableRemoteIntImpl(
        cacheKey = RemoteStateInstanceKey(),
        idProvider = { creationState -> NanEncoding.encodeLongId(declare(creationState)) },
    )

/** A boolean, an integer that is 0 or 1, whose id [declare] writes the declaration of. */
@RememberInComposition
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun ProvidedRemoteBoolean(declare: (RemoteComposeCreationState) -> Int): RemoteBoolean =
    RemoteBoolean(intValue = ProvidedRemoteInt(declare))

/** A text whose id [declare] writes the declaration of, and returns. */
@RememberInComposition
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun ProvidedRemoteString(declare: (RemoteComposeCreationState) -> Int): RemoteString =
    RemoteString(
        constantValueOrNull = null,
        cacheKey = RemoteStateInstanceKey(),
        lazyRemoteString =
            object : LazyRemoteString {
                override fun reserveTextId(creationState: RemoteComposeCreationState) =
                    declare(creationState)

                override fun computeRequiredCodePointSet(
                    creationState: RemoteComposeCreationState,
                ) = null
            },
    )

/** A colour whose id [declare] writes the declaration of, and returns. */
@RememberInComposition
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun ProvidedRemoteColor(declare: (RemoteComposeCreationState) -> Int): RemoteColor =
    RemoteColor(cacheKey = RemoteStateInstanceKey(), idProvider = declare)
