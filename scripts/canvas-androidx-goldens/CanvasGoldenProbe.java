/*
 * Copyright (C) 2026 The rc-players authors
 *
 * Portions (AndroidLikeContext's method bodies) are copied from AndroidX
 * compose/remote/remote-player-view/.../AndroidRemoteContext.java at eea249910d72:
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
import androidx.compose.remote.core.events.Event;
import androidx.compose.remote.core.events.EventHandler;
import androidx.compose.remote.core.events.EventRouter;
import androidx.compose.remote.core.operations.FloatExpression;
import androidx.compose.remote.core.operations.Theme;
import androidx.compose.remote.core.operations.layout.Component;
import androidx.compose.remote.core.operations.matrix.MatrixExpression;
import androidx.compose.remote.core.operations.paint.PaintBundle;
import androidx.compose.remote.core.operations.paint.PaintChangeAdapter;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;

/** Plays documents as the View player does; prints per paint box widths and draws as JSON lines. */
// Usage: CanvasGoldenProbe <documents directory> <output .jsonl>; <name>.events lines are
// "<frame> write <value>" (USER:t), "<frame> click" or "<frame> event <type> <metadata> <data>...".
public class CanvasGoldenProbe {
    /** The component whose width the documents read and the host resizes. */
    static final int BOX_ID = 5;
    static final String HOST_NAME = "USER:t";
    static final float CLICK_X = 5f, CLICK_Y = 5f;
    /** Five paints at rest at the first width (a chain of two forward writes settles by the third),
     * then the view widens and the box animates; the last paints are at rest again. */
    static final int PAINTS = 28, RESIZE_FRAME = 6, FIRST_WIDTH = 100, SECOND_WIDTH = 200;
    static final String JSON_NULL = "null";
    static final int VIEW_HEIGHT = 40, FRAME_MS = 16, START_MS = 1000;
    /** RemoteComposeView.mLastAnimationTime's initial value (:1293). */
    static final float FIRST_LAST_ANIMATION_TIME = 0.1f;

    /** HeadlessRemoteContext with AndroidRemoteContext's bodies for floats, listeners and names. */
    static class AndroidLikeContext extends HeadlessRemoteContext {
        final HashMap<String, List<Integer>> varNames = new HashMap<>();

        /** MatrixExpression.apply stamps its id with System.nanoTime() * 1E9f (MatrixExpression.java:212),
         * a float that changes only when wall time crosses its ulp (~70 ms at a week's uptime); the
         * probe keeps the formula over the frame's clock, so the goldens don't depend on timing. */
        @Override public void loadFloat(int id, float value) {
            float loaded =
                    getObject(id) instanceof MatrixExpression ? getClock().nanoTime() * 1E9f : value;
            mRemoteComposeState.updateFloat(id, loaded);
        }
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

        @Override public void runNamedAction(int id, Object value) {
            String text = getText(id);
            if (text != null) mDocument.runNamedAction(text, value);
        }
    }

    /** A host's router for an event type: every handler registered for it sees each event, and
     * the statuses of those that handle it are OR-ed, as RemoteComposeView would report them. */
    static class BroadcastRouter implements EventRouter {
        final List<EventHandler> handlers = new ArrayList<>();
        @Override public void registerHandler(EventHandler handler) { handlers.add(handler); }
        @Override public int routeEvent(RemoteContext context, CoreDocument document, Event event) {
            int status = 0;
            for (EventHandler handler : handlers) status |= handler.onEvent(context, document, event);
            return status;
        }
    }

    static Event event(int type, int metadata, float[] data) {
        return new Event() {
            @Override public int getType() { return type; }
            @Override public int getMetadata() { return metadata; }
            @Override public float[] getData() { return data; }
        };
    }

    /** millis() follows the probe's frames, so a click ripple ends as on a device. */
    static class FrameClock implements RemoteClock {
        long now = START_MS;
        @Override public long millis() { return now; }
        @Override public long nanoTime() { return now * 1_000_000L; }
        @Override public String getZoneId() { return SYSTEM.getZoneId(); }
        @Override public TimeSnapshot snapshot(Long millis) { return SYSTEM.snapshot(millis == null ? now : millis); }
    }

    /** Records each rect with the stroke width the last PaintData set (NaN before any), each
     * drawn text and each drawn path's id. */
    static class RecordingPaint extends SoftwareRasterPaintContext {
        final List<String> rects = new ArrayList<>();
        final List<String> texts = new ArrayList<>();
        final List<String> paths = new ArrayList<>();
        float strokeWidth = Float.NaN;
        final PaintChangeAdapter strokeTracker = new PaintChangeAdapter() {
            @Override public void setStrokeWidth(float width) { strokeWidth = width; }
        };

        RecordingPaint(RemoteContext context, int width, int height) { super(context, width, height); }

        @Override public void applyPaint(PaintBundle paintBundle) {
            paintBundle.applyPaintChange(this, strokeTracker);
            super.applyPaint(paintBundle);
        }

        @Override public void drawRect(float left, float top, float right, float bottom) {
            rects.add("[" + json(left) + "," + json(top) + "," + json(right) + "," + json(bottom)
                    + "," + json(strokeWidth) + "]");
            super.drawRect(left, top, right, bottom);
        }

        @Override public void drawTextRun(int textId, int start, int end, int contextStart,
                int contextEnd, float x, float y, boolean rtl) {
            texts.add(jsonString(getText(textId)));
            super.drawTextRun(textId, start, end, contextStart, contextEnd, x, y, rtl);
        }

        @Override public void drawPath(int id, float start, float end) {
            paths.add(Integer.toString(id));
            super.drawPath(id, start, end);
        }

        /** SoftwareRasterPaintContext.reset is empty; AndroidPaintContext.reset (:1581-1590) resets
         * the paint, so the next draw before any PaintData has the default stroke again. */
        @Override public void reset() {
            strokeWidth = Float.NaN;
            super.reset();
        }

        void clear() {
            rects.clear();
            texts.clear();
            paths.clear();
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

    /** The name of the document in `file`, a .rc file. */
    static String documentName(File file) {
        return file.getName().replaceFirst("\\.rc$", "");
    }

    /** One document's output line: its name, the error remote-core refused it with, its paints. */
    static String documentResult(String name, String error, CharSequence paints) {
        return "{\"name\":\"" + name + "\",\"error\":"
                + (error == null ? JSON_NULL : jsonString(error.replace("\"", "'")))
                + ",\"paints\":[" + paints + "]}";
    }

    /** One paint's fields without its closing brace: the box's layout and shown widths (null
     * without a box) and the rects drawn. */
    static String paintFields(long frame, long timeMs, Component box, List<String> rects) {
        String layoutWidth = JSON_NULL, shownWidth = JSON_NULL;
        if (box != null) {
            shownWidth = json(box.getWidth());
            layoutWidth = box.mAnimateMeasure != null
                    ? json(box.mAnimateMeasure.getTarget().getW()) : shownWidth;
        }
        return "{\"frame\":" + frame + ",\"timeMs\":" + timeMs + ",\"layoutWidth\":" + layoutWidth
                + ",\"shownWidth\":" + shownWidth + ",\"rects\":[" + String.join(",", rects) + "]";
    }

    static String play(File file) throws Exception {
        String name = documentName(file);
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
        return documentResult(name, error, paints);
    }

    /** RemoteComposeView.setDocument, then onDraw once per frame. */
    static void play(byte[] bytes, HashMap<Integer, List<String>> events, StringBuilder paints) {
        FrameClock clock = new FrameClock();
        // CoreDocument() takes RemoteClock.SYSTEM for its time variables (CoreDocument.java:272).
        CoreDocument doc = new CoreDocument(clock);
        doc.initFromBuffer(RemoteComposeBuffer.fromInputStream(new ByteArrayInputStream(bytes)));
        AndroidLikeContext ctx = new AndroidLikeContext();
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
        RecordingPaint paint = new RecordingPaint(ctx, SECOND_WIDTH * 2, VIEW_HEIGHT);
        ctx.setPaintContext(paint);
        int measuredRequests = 0;
        float lastAnimationTime = FIRST_LAST_ANIMATION_TIME;
        // What the host sees between paints: named actions, id actions and event statuses.
        List<String> actions = new ArrayList<>();
        doc.addActionCallback((actionName, value) -> actions.add(
                "[\"named\"," + jsonString(actionName) + "," + jsonString(String.valueOf(value)) + "]"));
        doc.addIdActionListener((id, metadata) -> actions.add(
                "[\"id\",\"" + id + "\"," + jsonString(metadata) + "]"));
        HashMap<Integer, BroadcastRouter> routers = new HashMap<>();
        for (int frame = 1; frame <= PAINTS; frame++) {
            long now = START_MS + (long) (frame - 1) * FRAME_MS;
            clock.now = now;
            for (String event : events.getOrDefault(frame, List.of())) {
                if (event.equals("click")) {
                    doc.onClick(ctx, CLICK_X, CLICK_Y);
                } else if (event.startsWith("event ")) {
                    String[] words = event.split(" ");
                    int type = Integer.parseInt(words[1]);
                    float[] data = new float[words.length - 3];
                    for (int i = 0; i < data.length; i++) data[i] = Float.parseFloat(words[i + 3]);
                    routers.computeIfAbsent(type, t -> {
                        BroadcastRouter router = new BroadcastRouter();
                        ctx.getEventManager().registerRouter(t, router);
                        return router;
                    });
                    int status = ctx.getEventManager().dispatchEvent(
                            ctx, doc, event(type, Integer.parseInt(words[2]), data));
                    actions.add("[\"event\",\"" + status + "\"]");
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
            doc.needsRepaint();
            Component box = hasLayout ? doc.getComponent(BOX_ID) : null;
            if (paints.length() > 0) paints.append(',');
            paints.append(paintFields(frame, now - START_MS, box, paint.rects));
            // Only documents that draw texts or paths carry these, so the rect goldens stay as they are.
            if (!paint.texts.isEmpty()) paints.append(",\"texts\":[").append(String.join(",", paint.texts)).append("]");
            if (!paint.paths.isEmpty()) paints.append(",\"paths\":[").append(String.join(",", paint.paths)).append("]");
            if (!actions.isEmpty()) paints.append(",\"actions\":[").append(String.join(",", actions)).append("]");
            actions.clear();
            paints.append("}");
        }
    }
}
