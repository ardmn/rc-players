/*
 * Copyright (C) 2026 The rc-players authors
 *
 * Portions (AndroidLikeContext's method bodies) are copied from AndroidX
 * compose/remote/remote-player-core/src/main/java/androidx/compose/remote/player/core/platform/
 * AndroidRemoteContext.java at eea249910d72:
 * Copyright (C) 2023 The Android Open Source Project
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
package androidx.compose.remote.core.testing;

import androidx.compose.remote.core.CoreDocument;
import androidx.compose.remote.core.PaintContext;
import androidx.compose.remote.core.RemoteClock;
import androidx.compose.remote.core.RemoteComposeBuffer;
import androidx.compose.remote.core.RemoteContext;
import androidx.compose.remote.core.VariableSupport;
import androidx.compose.remote.core.operations.FloatExpression;
import androidx.compose.remote.core.operations.Theme;
import androidx.compose.remote.core.operations.layout.Component;
import androidx.compose.remote.core.operations.paint.PaintBundle;
import androidx.compose.remote.core.operations.paint.PaintChangeAdapter;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;

/** Plays documents as the View player does; prints per paint box widths and draws as JSON lines. */
// Usage: CanvasGoldenProbe <documents directory> <output .jsonl>; <name>.events lines are
// "<frame> write <value>" (USER:t) or "<frame> click".
public class CanvasGoldenProbe {
    /** The component whose width the documents read and the host resizes; CanvasWireOrderMatrix's
     * boxID, hostVariableName and a point inside its click box (a test holds them equal). */
    static final int BOX_ID = 5;
    static final String HOST_NAME = "USER:t";
    static final float CLICK_X = 5f, CLICK_Y = 5f;
    /** Five paints at rest at the first width (a chain of two forward writes settles by the third),
     * then the view widens and the box animates; the last paints are at rest again. */
    static final int PAINTS = 28, RESIZE_FRAME = 6, FIRST_WIDTH = 100, SECOND_WIDTH = 200;
    static final String JSON_NULL = "null";
    static final int VIEW_HEIGHT = 40, FRAME_MS = 16, START_MS = 1000;
    static final long NANOS_PER_MILLI = 1_000_000L, NANOS_PER_SECOND = 1_000_000_000L;
    static final int STAMP_FRAMES_PER_SECOND = 60;
    /** A device draws its first frame after setDocument (RemoteComposeView.java:330), not with it. */
    static final int LOAD_FRAME = 0;
    /** generate_goldens.py's stamp sweep: a device's uptime at frame 1, its load-to-first-draw gap
     * and the time between stamp calls; unset for the goldens. */
    static final Long DEVICE_UPTIME_NANOS = Long.getLong("stampUptimeNanos");
    static final long DEVICE_LOAD_GAP_NANOS = Long.getLong("loadGapNanos", 0L);
    static final long DEVICE_CALL_SPREAD_NANOS = Long.getLong("callSpreadNanos", 0L);
    /** RemoteComposeView.mLastAnimationTime's initial value (:1293). */
    static final float FIRST_LAST_ANIMATION_TIME = 0.1f;

    /** HeadlessRemoteContext with AndroidRemoteContext's bodies for floats, listeners and names. */
    static class AndroidLikeContext extends HeadlessRemoteContext {
        final HashMap<String, List<Integer>> varNames = new HashMap<>();

        @Override public void loadFloat(int id, float value) { mRemoteComposeState.updateFloat(id, value); }
        @Override public void overrideFloat(int id, float value) { mRemoteComposeState.overrideFloat(id, value); }
        @Override public float getFloat(int id) { return (float) mRemoteComposeState.getFloat(id); }
        @Override public void loadAnimatedFloat(int id, FloatExpression f) { mRemoteComposeState.cacheData(id, f); }
        @Override public void listensTo(int id, VariableSupport v) { mRemoteComposeState.listenToVar(id, v); }
        @Override public int updateOps() { return mRemoteComposeState.getOpsToUpdate(this, currentTime); }

        @Override public void loadVariableName(String name, int id, int type) {
            List<Integer> ids = varNames.computeIfAbsent(name, k -> new ArrayList<>());
            if (!ids.contains(id)) ids.add(id);
        }

        @Override public void setNamedFloatOverride(String name, float value) {
            List<Integer> ids = varNames.get(name);
            if (ids != null) for (int id : ids) overrideFloat(id, value);
        }
    }

    /** millis() follows the probe's frames, so a click ripple ends as on a device. Its rate is
     * FRAME_MS, whole milliseconds as timeMs records; nanoTime()'s is exactly 60 fps. */
    static class FrameClock implements RemoteClock {
        long now = START_MS;
        /** LOAD_FRAME while the document loads, so the load's stamp is a frame before frame 1's. */
        int frame = LOAD_FRAME;
        @Override public long millis() { return now; }
        /** Only matrix-expression-frame-clock.patch's stamp reads it, and needs one value per frame,
         * so its rate never meets millis()'s. */
        @Override public long nanoTime() {
            long frameStamp = (frame - 1) * NANOS_PER_SECOND / STAMP_FRAMES_PER_SECOND;
            if (DEVICE_UPTIME_NANOS == null) return START_MS * NANOS_PER_MILLI + frameStamp;
            long loadOrFrame = frame == LOAD_FRAME ? -DEVICE_LOAD_GAP_NANOS : frameStamp;
            return DEVICE_UPTIME_NANOS + loadOrFrame + ++stampCalls * DEVICE_CALL_SPREAD_NANOS;
        }
        /** The stamps read so far, for generate_goldens.py's device-clock sweep. */
        long stampCalls;
        @Override public String getZoneId() { return SYSTEM.getZoneId(); }
        @Override public TimeSnapshot snapshot(Long millis) { return SYSTEM.snapshot(millis == null ? now : millis); }
    }

    /** Records each rect with the stroke width a device's paint holds: android.graphics.Paint's
     * default 0 (a hairline) until a PaintData sets one, saved and restored as AndroidPaintContext
     * does (AndroidPaintContext.java:111, 521-535, 1580-1590@eea249910d72). */
    static class RecordingPaint extends SoftwareRasterPaintContext {
        static final float PAINT_DEFAULT_STROKE_WIDTH = 0f;
        final List<String> rects = new ArrayList<>();
        final ArrayDeque<Float> savedStrokeWidths = new ArrayDeque<>();
        float strokeWidth = PAINT_DEFAULT_STROKE_WIDTH;
        final PaintChangeAdapter strokeTracker = new PaintChangeAdapter() {
            @Override public void setStrokeWidth(float width) { strokeWidth = width; }
        };

        RecordingPaint(RemoteContext context, int width, int height) { super(context, width, height); }

        @Override public void applyPaint(PaintBundle paintBundle) {
            paintBundle.applyPaintChange(this, strokeTracker);
            super.applyPaint(paintBundle);
        }

        /** AndroidPaintContext.replacePaint resets the paint before applying the bundle. */
        @Override public void replacePaint(PaintBundle paintBundle) {
            strokeWidth = PAINT_DEFAULT_STROKE_WIDTH;
            paintBundle.applyPaintChange(this, strokeTracker);
            super.replacePaint(paintBundle);
        }

        @Override public void savePaint() {
            savedStrokeWidths.push(strokeWidth);
            super.savePaint();
        }

        @Override public void restorePaint() {
            strokeWidth = savedStrokeWidths.pop();
            super.restorePaint();
        }

        @Override public void drawRect(float left, float top, float right, float bottom) {
            rects.add("[" + json(left) + "," + json(top) + "," + json(right) + "," + json(bottom)
                    + "," + json(strokeWidth) + "]");
            super.drawRect(left, top, right, bottom);
        }

        /** SoftwareRasterPaintContext.reset is empty; AndroidPaintContext.reset resets the paint, so
         * the next draw before any PaintData has the default stroke again. */
        @Override public void reset() {
            strokeWidth = PAINT_DEFAULT_STROKE_WIDTH;
            super.reset();
        }

        void clear() {
            rects.clear();
        }
    }

    static String json(float value) {
        return Float.isNaN(value) ? JSON_NULL : Float.toString(value);
    }

    static String jsonString(String text) {
        return text == null ? JSON_NULL
                : "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
    }

    public static void main(String[] args) throws Exception {
        File[] documents = new File(args[0]).listFiles((dir, name) -> name.endsWith(".rc"));
        Arrays.sort(documents); // lint-ok: R15 a stable output order; a few hundred files
        try (PrintStream out = new PrintStream(new File(args[1]), StandardCharsets.UTF_8)) {
            for (File document : documents) {
                out.println(play(document));
            }
        }
    }

    static String play(File file) throws Exception {
        String name = file.getName().replaceFirst("\\.rc$", "");
        HashMap<Integer, List<String>> events = new HashMap<>();
        File eventFile = new File(file.getParentFile(), name + ".events");
        if (eventFile.exists()) {
            for (String line : Files.readAllLines(eventFile.toPath())) {
                if (line.isBlank()) continue;
                String[] words = line.trim().split(" ", 2);
                events.computeIfAbsent(Integer.parseInt(words[0]), k -> new ArrayList<>()).add(words[1]);
            }
        }
        StringBuilder paints = new StringBuilder();
        String error = null;
        try {
            play(Files.readAllBytes(file.toPath()), events, paints);
        } catch (Throwable thrown) {
            error = thrown.toString();
        }
        return "{\"name\":\"" + name + "\",\"error\":"
                + (error == null ? JSON_NULL : jsonString(error.replace("\"", "'")))
                + ",\"paints\":[" + paints + "]}";
    }

    /** RemoteComposeView.setDocument, then onDraw once per frame. */
    static void play(byte[] bytes, HashMap<Integer, List<String>> events, StringBuilder paints) {
        CoreDocument doc = new CoreDocument();
        doc.initFromBuffer(RemoteComposeBuffer.fromInputStream(new ByteArrayInputStream(bytes)));
        AndroidLikeContext ctx = new AndroidLikeContext();
        FrameClock clock = new FrameClock();
        ctx.setClock(clock);
        doc.initializeContext(ctx, null);
        ctx.setAnimationEnabled(true);
        ctx.setDensity(1f);
        final int[] layoutRequests = {0};
        doc.setLayoutCallback(() -> layoutRequests[0]++);
        ctx.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, -Float.MAX_VALUE);
        ctx.loadFloat(RemoteContext.ID_FONT_SIZE, 14f);
        doc.applyDataOperations(ctx);

        boolean hasLayout = doc.getRootLayoutComponent() != null;
        int viewWidth = FIRST_WIDTH;
        // A raster wider than the widest view, so no rect a document draws is clipped.
        RecordingPaint paint = new RecordingPaint(ctx, SECOND_WIDTH * 2, VIEW_HEIGHT);
        ctx.setPaintContext(paint);
        int measuredRequests = 0;
        float lastAnimationTime = FIRST_LAST_ANIMATION_TIME;
        for (int frame = 1; frame <= PAINTS; frame++) {
            long now = START_MS + (long) (frame - 1) * FRAME_MS;
            clock.now = now;
            clock.frame = frame;
            for (String event : events.getOrDefault(frame, List.of())) {
                if (event.equals("click")) {
                    doc.onClick(ctx, CLICK_X, CLICK_Y);
                } else if (event.startsWith("write ")) {
                    ctx.setNamedFloatOverride(HOST_NAME, Float.parseFloat(event.substring(6)));
                    doc.invalidateMeasure();
                } else {
                    throw new IllegalArgumentException(event);
                }
            }
            // RemoteComposeView.onMeasure (:1198-1280): no measure before the first draw sets the
            // paint context; a size change invalidates the measure after measuring.
            if (frame == 1) {
                doc.invalidateMeasure();
            } else if (hasLayout && frame == RESIZE_FRAME) {
                viewWidth = SECOND_WIDTH;
                measuredRequests = layoutRequests[0];
                doc.measure(ctx, 0, viewWidth, 0, VIEW_HEIGHT);
                doc.invalidateMeasure();
            } else if (hasLayout && layoutRequests[0] > measuredRequests) {
                measuredRequests = layoutRequests[0];
                doc.measure(ctx, 0, viewWidth, 0, VIEW_HEIGHT);
            }
            paint.clear();
            // RemoteComposeView.onDraw (:1344-1362): times, then useCanvas, which resets the paint
            // context it already holds (AndroidRemoteContext.useCanvas :148), then paint.
            float animationTime = (now - START_MS) / 1000f;
            ctx.setAnimationTime(animationTime);
            ctx.loadFloat(RemoteContext.ID_ANIMATION_TIME, animationTime);
            ctx.loadFloat(RemoteContext.ID_ANIMATION_DELTA_TIME, animationTime - lastAnimationTime);
            lastAnimationTime = animationTime;
            ctx.currentTime = now;
            if (frame > 1) paint.reset();
            ctx.mWidth = viewWidth;
            ctx.mHeight = VIEW_HEIGHT;
            doc.paint(ctx, Theme.LIGHT);
            String layoutWidth = JSON_NULL, shownWidth = JSON_NULL;
            Component box = hasLayout ? doc.getComponent(BOX_ID) : null;
            if (box != null) {
                shownWidth = json(box.getWidth());
                layoutWidth = box.mAnimateMeasure != null
                        ? json(box.mAnimateMeasure.getTarget().getW()) : shownWidth;
            }
            if (paints.length() > 0) paints.append(',');
            paints.append("{\"frame\":").append(frame).append(",\"timeMs\":").append(now - START_MS)
                    .append(",\"layoutWidth\":").append(layoutWidth)
                    .append(",\"shownWidth\":").append(shownWidth)
                    .append(",\"rects\":[").append(String.join(",", paint.rects)).append("]}");
        }
    }
}
