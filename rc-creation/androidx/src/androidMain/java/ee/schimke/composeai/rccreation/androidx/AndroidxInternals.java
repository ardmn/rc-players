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

package ee.schimke.composeai.rccreation.androidx;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.annotation.RestrictTo;
import androidx.collection.ObjectIntMap;
import androidx.compose.remote.creation.compose.capture.CanvasOp;
import androidx.compose.remote.creation.compose.capture.CanvasOperationBuffer;
import androidx.compose.remote.creation.compose.capture.RemoteComposeCaptureState;
import androidx.compose.remote.creation.compose.capture.RemoteComposeCreationState;
import androidx.compose.remote.creation.compose.layout.RemoteCanvas;
import androidx.compose.remote.creation.compose.layout.RemoteCanvasDrawScope;
import androidx.compose.remote.creation.compose.shaders.RemoteShaderBrush;
import androidx.compose.remote.creation.compose.state.BooleanOperationKey;
import androidx.compose.remote.creation.compose.state.RemoteFloat;
import androidx.compose.remote.creation.compose.state.RemoteFloatKt;
import androidx.compose.remote.creation.compose.state.RemoteFloatOperationKey;
import androidx.compose.remote.creation.compose.state.RemotePaint;
import androidx.compose.remote.creation.compose.state.RemoteStateCacheKey;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Predicate;
import kotlin.Unit;
import kotlin.jvm.functions.Function0;
import kotlin.jvm.functions.Function1;

/**
 * What this binding needs of AndroidX's creation library that is {@code internal} there, which
 * Kotlin can't name from another module and Java can. All of it is here: a release that renames one
 * of these fails to compile this file, and nothing is looked up at run time.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY)
public final class AndroidxInternals {
  private AndroidxInternals() {}

  public static final Enum<?> SELECT_FLOAT = BooleanOperationKey.SelectFloat;
  public static final Enum<?> AND = BooleanOperationKey.And;
  public static final Enum<?> OR = BooleanOperationKey.Or;
  public static final Enum<?> XOR = BooleanOperationKey.Xor;
  public static final Enum<?> EQUAL = BooleanOperationKey.Equal;
  public static final Enum<?> NOT_EQUAL = BooleanOperationKey.NotEqual;
  public static final Enum<?> NOT = BooleanOperationKey.Not;
  public static final Enum<?> COMPARE_EQ = RemoteFloatOperationKey.CompareEQ;
  public static final Enum<?> COMPARE_NE = RemoteFloatOperationKey.CompareNE;
  public static final Enum<?> RAND = RemoteFloatOperationKey.Rand;
  public static final Enum<?> RAND_IN_RANGE = RemoteFloatOperationKey.RandInRange;

  public static @NonNull RemoteComposeCaptureState creationState(@NonNull RemoteCanvas canvas) {
    return canvas.getCreationState$androidx_compose_remote_remote_creation_compose();
  }

  private static CanvasOperationBuffer buffer(RemoteCanvas canvas) {
    return canvas.getBuffer$androidx_compose_remote_remote_creation_compose();
  }

  /** Records what {@code body} draws apart; the result is for {@link #writeBody}. */
  public static @NonNull Object recordBody(
      @NonNull RemoteCanvas canvas, @NonNull Function0<Unit> body) {
    return buffer(canvas).recordInChildSpan(body);
  }

  public static void writeBody(@NonNull RemoteCanvas canvas, @NonNull Object body) {
    RemoteComposeCaptureState state = creationState(canvas);
    ((CanvasOperationBuffer.Span) body).record(state.getDocument(), state);
  }

  public static void recordOperation(
      @NonNull RemoteCanvas canvas,
      boolean conditional,
      @NonNull Object[] reads,
      @NonNull Function0<Unit> write) {
    CanvasOperationBuffer buffer = buffer(canvas);
    buffer.addRoots(
        buffer.recordRenderingOp(new CanvasOp.Draw(conditional, writer -> write.invoke())), reads);
  }

  public static void recordDrawing(
      @NonNull RemoteCanvas canvas,
      @Nullable RemotePaint paint,
      @NonNull Object[] reads,
      @NonNull Function0<Unit> write) {
    buffer(canvas)
        .addRoots(
            canvas.recordRenderingOp$androidx_compose_remote_remote_creation_compose(paint, write),
            reads);
  }

  /** A float whose words {@code array} writes. */
  public static @NonNull RemoteFloat remoteFloat(
      @NonNull RemoteStateCacheKey key,
      @NonNull Function1<? super RemoteComposeCreationState, float[]> array) {
    return RemoteFloatKt.RemoteFloat((Float) null, key, array);
  }

  /** What {@code state} has written so far, for {@link #forgetSince}. */
  public static @NonNull Object written(@NonNull RemoteComposeCreationState state) {
    return new Written(state);
  }

  /**
   * Forgets what was written since {@code written} was made: the arrays, and the ids of the values
   * whose key {@code forget} accepts, so that the next to read one writes it again.
   */
  public static void forgetSince(
      @NonNull RemoteComposeCreationState state,
      @NonNull Object written,
      @NonNull Predicate<RemoteStateCacheKey> forgetId,
      @NonNull Predicate<RemoteStateCacheKey> forgetArray) {
    Written before = (Written) written;
    for (RemoteStateCacheKey key : keys(state.getRemoteVariableToId())) {
      if (!before.ids.contains(key) && forgetId.test(key)) {
        state.getRemoteVariableToId().remove(key);
      }
    }
    state.getFloatArrayCache().keySet()
        .removeIf(key -> !before.floats.contains(key) && forgetArray.test(key));
    state.getLongArrayCache().keySet()
        .removeIf(key -> !before.longs.contains(key) && forgetArray.test(key));
    // These are of the words of an expression, not of a value: one is only ever an expression.
    for (Object key : keys(floatExpressions(state))) {
      if (!before.floatExpressions.contains(key)) remove(floatExpressions(state), key);
    }
    for (Object key : keys(intExpressions(state))) {
      if (!before.intExpressions.contains(key)) remove(intExpressions(state), key);
    }
  }

  private static ObjectIntMap<?> floatExpressions(RemoteComposeCreationState state) {
    return state.getFloatExpressionIds$androidx_compose_remote_remote_creation_expression();
  }

  private static ObjectIntMap<?> intExpressions(RemoteComposeCreationState state) {
    return state.getIntExpressionIds$androidx_compose_remote_remote_creation_expression();
  }

  @SuppressWarnings("unchecked")
  private static void remove(ObjectIntMap<?> map, Object key) {
    ((androidx.collection.MutableObjectIntMap<Object>) map).remove(key);
  }

  private static <K> List<K> keys(ObjectIntMap<K> map) {
    List<K> keys = new ArrayList<>(map.getSize());
    map.forEachKey(
        key -> {
          keys.add(key);
          return Unit.INSTANCE;
        });
    return keys;
  }

  private static final class Written {
    final Set<RemoteStateCacheKey> ids;
    final Set<RemoteStateCacheKey> floats;
    final Set<RemoteStateCacheKey> longs;
    final Set<Object> floatExpressions;
    final Set<Object> intExpressions;

    Written(RemoteComposeCreationState state) {
      ids = new HashSet<>(keys(state.getRemoteVariableToId()));
      floats = new HashSet<>(state.getFloatArrayCache().keySet());
      longs = new HashSet<>(state.getLongArrayCache().keySet());
      floatExpressions = new HashSet<>(keys(floatExpressions(state)));
      intExpressions = new HashSet<>(keys(intExpressions(state)));
    }
  }

  /** AndroidX's shader brush, which this binding's runtime shader is one of. */
  @RestrictTo(RestrictTo.Scope.LIBRARY)
  public abstract static class ShaderBrush extends RemoteShaderBrush {}

  /** AndroidX's draw scope, which this binding's sprites draw in. */
  @RestrictTo(RestrictTo.Scope.LIBRARY)
  public static class DrawScope extends RemoteCanvasDrawScope {
    protected DrawScope(@NonNull RemoteCanvas canvas) {
      super(canvas);
    }
  }
}
