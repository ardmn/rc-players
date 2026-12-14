/*
 * Copyright (C) 2026 The rc-players authors
 *
 * Portions (setNamedStringOverride's body) are copied from AndroidX
 * compose/remote/remote-player-core/.../AndroidRemoteContext.java:263-270 at eea249910d72:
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
import androidx.compose.remote.core.RemoteClock;
import androidx.compose.remote.core.RemoteComposeBuffer;
import androidx.compose.remote.core.RemoteContext;
import androidx.compose.remote.core.SystemClock;
import androidx.compose.remote.core.operations.Theme;
import androidx.compose.remote.core.operations.layout.Component;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.function.Function;

/**
 * Plays a document and its host call script as the View player does and prints, per request,
 * what AndroidX paints for it, as one JSON line per document.
 *
 * <p>Usage: CallScriptProbe &lt;directory of .rc and .calls files&gt; &lt;output .jsonl&gt;. A
 * .calls file is "readsWallClock 0|1", then one call a line: "request &lt;ms&gt; &lt;width&gt;
 * &lt;epoch ms&gt;", "float &lt;name&gt; &lt;value&gt;", "text &lt;name&gt; &lt;value&gt;" or
 * "firstPaint &lt;seconds&gt;".
 *
 * <p>A request paints, as AndroidX would, unless it changes nothing since the last paint: the
 * same instant, the same width, the same wall clock when the document reads it, no first host
 * write to a name, and every id the host wrote since reads as it did (the frame-model rule
 * "change = content over touched ids").
 * Such a request repeats the last paint's output. Each paint that is not only a new width at the
 * last paint's instant is a new frame; "frame" counts them, for a counter that steps once per
 * frame.
 */
public class CallScriptProbe {
    static final int VIEW_HEIGHT = 40;
    static final long START_MS = 1000;
    static final String JSON_NULL = CanvasGoldenProbe.JSON_NULL;

    /** Texts as AndroidRemoteContext keeps them (:263-270, :439-456, :518-520): a document's write
     * skips an overridden text; HeadlessRemoteContext's loadText replaces it. */
    static class StringOverridingContext extends CanvasGoldenProbe.AndroidLikeContext {
        @Override public void setNamedStringOverride(String name, String value) {
            List<Integer> ids = varNames.get(name);
            if (ids != null) for (int id : ids) overrideText(id, value);
        }

        @Override public void loadText(int id, String text) {
            if (!mRemoteComposeState.containsId(id)) {
                mRemoteComposeState.cacheData(id, text);
            } else {
                mRemoteComposeState.updateData(id, text);
            }
        }

        @Override public void overrideText(int id, String text) {
            mRemoteComposeState.overrideData(id, text);
        }

        @Override public String getText(int id) {
            return (String) mRemoteComposeState.getFromId(id);
        }
    }

    /** A wall clock in UTC the script sets, apart from the animation time. */
    static class WallClock implements RemoteClock {
        long epochMillis;
        @Override public long millis() { return epochMillis; }
        @Override public long nanoTime() { return epochMillis * 1_000_000L; }
        @Override public String getZoneId() { return ZoneOffset.UTC.getId(); }
        @Override public TimeSnapshot snapshot(Long millis) {
            long at = millis == null ? epochMillis : millis;
            return new SystemClock(Clock.fixed(Instant.ofEpochMilli(at), ZoneOffset.UTC)).snapshot(at);
        }
    }

    public static void main(String[] args) throws Exception {
        File[] documents = new File(args[0]).listFiles((dir, name) -> name.endsWith(".rc"));
        Arrays.sort(documents); // lint-ok: R15 a stable output order; a few hundred files
        try (PrintStream out = new PrintStream(new File(args[1]), StandardCharsets.UTF_8)) {
            for (File document : documents) out.println(play(document));
        }
    }

    static String play(File file) throws Exception {
        String name = file.getName().replaceFirst("\\.rc$", "");
        List<String> script = Files.readAllLines(new File(file.getParentFile(), name + ".calls").toPath());
        List<String> outputs = new ArrayList<>();
        String error = null;
        try {
            new Player(Files.readAllBytes(file.toPath())).play(script, outputs);
        } catch (Throwable thrown) {
            error = thrown.toString();
        }
        return "{\"name\":\"" + name + "\",\"error\":"
                + (error == null ? JSON_NULL : CanvasGoldenProbe.jsonString(error.replace("\"", "'")))
                + ",\"paints\":[" + String.join(",", outputs) + "]}";
    }

    /** One document's session: CanvasGoldenProbe.play's setup, then one paint per changing request. */
    static class Player {
        final WallClock clock = new WallClock();
        final CoreDocument doc = new CoreDocument(clock);
        final StringOverridingContext ctx = new StringOverridingContext();
        final CanvasGoldenProbe.RecordingPaint paint;
        final boolean hasLayout;
        final int[] layoutRequests = {0};
        int measuredRequests = 0;
        float lastAnimationTime = CanvasGoldenProbe.FIRST_LAST_ANIMATION_TIME;
        /** The last paint's request, or null before the first. */
        Integer lastTimeMs, lastWidth;
        long lastEpochMillis;
        int frames = 0;
        String lastOutput;
        /** Each id the host wrote since the last paint, with what it read before the first write. */
        final Map<Integer, Object> touchedBefore = new LinkedHashMap<>();
        /** How the ids of each name written since the last paint are read. */
        final Map<String, Function<Integer, Object>> readersOfWrittenNames = new HashMap<>();
        /** Each name the host has written since load. */
        final Set<String> hostOwnedNames = new HashSet<>();
        /** Whether a write since the last paint was the host's first to its name. */
        boolean hostTookANameSinceThePaint = false;

        Player(byte[] bytes) {
            doc.initFromBuffer(RemoteComposeBuffer.fromInputStream(new ByteArrayInputStream(bytes)));
            ctx.setClock(clock);
            doc.initializeContext(ctx, null);
            ctx.setAnimationEnabled(true);
            ctx.setDensity(1f);
            doc.setLayoutCallback(() -> layoutRequests[0]++);
            ctx.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, -Float.MAX_VALUE);
            ctx.loadFloat(RemoteContext.ID_FONT_SIZE, 14f);
            doc.applyDataOperations(ctx);
            hasLayout = doc.getRootLayoutComponent() != null;
            paint = new CanvasGoldenProbe.RecordingPaint(
                    ctx, CanvasGoldenProbe.SECOND_WIDTH * 2, VIEW_HEIGHT);
            ctx.setPaintContext(paint);
        }

        void play(List<String> script, List<String> outputs) {
            boolean readsWallClock = script.get(0).equals("readsWallClock 1");
            for (String line : script.subList(1, script.size())) {
                if (line.isBlank()) continue;
                // Texts in the scripts hold no spaces.
                String[] words = line.split(" ");
                switch (words[0]) {
                    case "float" -> write(words[1], id -> Float.floatToIntBits(ctx.getFloat(id)),
                            () -> ctx.setNamedFloatOverride(words[1], Float.parseFloat(words[2])));
                    case "text" -> write(words[1], ctx::getText,
                            () -> ctx.setNamedStringOverride(words[1], words[2]));
                    case "firstPaint" -> { } // AndroidX has no such call: no state changes
                    case "request" -> outputs.add(request(Integer.parseInt(words[1]),
                            Integer.parseInt(words[2]), Long.parseLong(words[3]), readsWallClock));
                    default -> throw new IllegalArgumentException(line);
                }
            }
        }

        /** A host write to `name`, as the probe in CanvasGoldenProbe makes it: override, then
         * invalidate the measure. */
        void write(String name, Function<Integer, Object> read, Runnable write) {
            for (int id : ctx.varNames.getOrDefault(name, List.of())) {
                touchedBefore.putIfAbsent(id, read.apply(id));
            }
            readersOfWrittenNames.put(name, read);
            hostTookANameSinceThePaint |= hostOwnedNames.add(name);
            write.run();
            doc.invalidateMeasure();
        }

        /** The frame-model rule "change = content over touched ids": a first write takes the name,
         * which is a change even at an equal value. */
        boolean hostWritesChangedTheState() {
            if (hostTookANameSinceThePaint) return true;
            for (Map.Entry<String, Function<Integer, Object>> written
                    : readersOfWrittenNames.entrySet()) {
                for (int id : ctx.varNames.getOrDefault(written.getKey(), List.of())) {
                    if (!Objects.equals(touchedBefore.get(id), written.getValue().apply(id))) return true;
                }
            }
            return false;
        }

        String request(int timeMs, int width, long epochMillis, boolean readsWallClock) {
            boolean atTheInstant = lastTimeMs != null && lastTimeMs == timeMs;
            boolean newFrame = !atTheInstant || hostWritesChangedTheState()
                    || (readsWallClock && epochMillis != lastEpochMillis);
            if (!newFrame && lastWidth == width) return lastOutput;
            if (newFrame) frames++;
            touchedBefore.clear();
            readersOfWrittenNames.clear();
            hostTookANameSinceThePaint = false;
            clock.epochMillis = epochMillis;
            lastOutput = paint(timeMs, width);
            lastTimeMs = timeMs;
            lastWidth = width;
            lastEpochMillis = epochMillis;
            return lastOutput;
        }

        /** CanvasGoldenProbe.play's measure and paint for one frame. */
        String paint(int timeMs, int width) {
            // RemoteComposeView.onMeasure (:1198-1280): no measure before the first draw; a size
            // change invalidates the measure after measuring.
            if (lastWidth == null) {
                doc.invalidateMeasure();
            } else if (hasLayout && width != lastWidth) {
                measuredRequests = layoutRequests[0];
                doc.measure(ctx, 0, width, 0, VIEW_HEIGHT);
                doc.invalidateMeasure();
            } else if (hasLayout && layoutRequests[0] > measuredRequests) {
                measuredRequests = layoutRequests[0];
                doc.measure(ctx, 0, width, 0, VIEW_HEIGHT);
            }
            paint.clear();
            float animationTime = timeMs / 1000f;
            ctx.setAnimationTime(animationTime);
            ctx.loadFloat(RemoteContext.ID_ANIMATION_TIME, animationTime);
            ctx.loadFloat(RemoteContext.ID_ANIMATION_DELTA_TIME, animationTime - lastAnimationTime);
            lastAnimationTime = animationTime;
            ctx.currentTime = START_MS + timeMs;
            if (lastWidth != null) paint.reset();
            ctx.mWidth = width;
            ctx.mHeight = VIEW_HEIGHT;
            doc.paint(ctx, Theme.LIGHT);
            doc.needsRepaint();
            String layoutWidth = JSON_NULL, shownWidth = JSON_NULL;
            Component box = hasLayout ? doc.getComponent(CanvasGoldenProbe.BOX_ID) : null;
            if (box != null) {
                shownWidth = CanvasGoldenProbe.json(box.getWidth());
                layoutWidth = box.mAnimateMeasure != null
                        ? CanvasGoldenProbe.json(box.mAnimateMeasure.getTarget().getW()) : shownWidth;
            }
            return "{\"frame\":" + frames + ",\"timeMs\":" + timeMs
                    + ",\"layoutWidth\":" + layoutWidth + ",\"shownWidth\":" + shownWidth
                    + ",\"rects\":[" + String.join(",", paint.rects) + "]}";
        }
    }
}
