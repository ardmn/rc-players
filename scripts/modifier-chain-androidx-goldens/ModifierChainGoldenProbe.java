/*
 * Copyright (C) 2026 The rc-players authors
 *
 * Portions (AndroidLikeContext's method bodies) are copied from AndroidX
 * compose/remote/remote-player-core/.../AndroidRemoteContext.java and RemoteBitmapDecoder.java
 * at eea249910d72, and
 * Java2DPaintContext follows AndroidPaintContext.java at the same revision, method by method:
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
import androidx.compose.remote.core.RemoteComposeBuffer;
import androidx.compose.remote.core.RemoteContext;
import androidx.compose.remote.core.VariableSupport;
import androidx.compose.remote.core.operations.BitmapData;
import androidx.compose.remote.core.operations.FloatExpression;
import androidx.compose.remote.core.operations.Theme;
import androidx.compose.remote.core.operations.paint.PaintBundle;
import androidx.compose.remote.core.operations.paint.PaintChangeAdapter;

import java.awt.BasicStroke;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.Shape;
import java.awt.geom.AffineTransform;
import java.awt.geom.Ellipse2D;
import java.awt.geom.Line2D;
import java.awt.geom.Path2D;
import java.awt.geom.Rectangle2D;
import java.awt.geom.RoundRectangle2D;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.PrintStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayDeque;
import java.util.Arrays;
import java.util.HashMap;

import javax.imageio.ImageIO;

/** Plays each document at density 1 at its declared size, as the View player does, into a PNG
 * (a {@code <name>.rows} "first count" file keeps those rows); prints "name ok" or "name error". */
public class ModifierChainGoldenProbe {
    /** Frames painted before the one written: component values settle after the first layout. */
    static final int FRAMES = 3;
    static final int FRAME_MS = 16;
    static final String ROWS_SUFFIX = ".rows";

    /** HeadlessRemoteContext with AndroidRemoteContext's float and listener bodies (:523-624). */
    static class AndroidLikeContext extends HeadlessRemoteContext {
        @Override public void loadFloat(int id, float value) { mRemoteComposeState.updateFloat(id, value); }
        @Override public void overrideFloat(int id, float value) { mRemoteComposeState.overrideFloat(id, value); }
        @Override public float getFloat(int id) { return (float) mRemoteComposeState.getFloat(id); }
        @Override public void loadAnimatedFloat(int id, FloatExpression f) { mRemoteComposeState.cacheData(id, f); }
        @Override public void listensTo(int id, VariableSupport v) { mRemoteComposeState.listenToVar(id, v); }
        @Override public int updateOps() { return mRemoteComposeState.getOpsToUpdate(this, currentTime); }

        /** The decoded bitmaps by id, as AndroidRemoteContext caches them in its state. */
        final HashMap<Integer, BufferedImage> bitmaps = new HashMap<>();

        /** AndroidRemoteContext.loadBitmap (:418-436) through RemoteBitmapDecoder.decodeBitmap's
         * inline TYPE_PNG_8888 case (:52-70), BitmapFactory.decodeByteArray; ImageIO here. */
        @Override public void loadBitmap(int imageId, short encoding, short type, int width,
                int height, byte[] data) {
            super.loadBitmap(imageId, encoding, type, width, height, data);
            if (bitmaps.containsKey(imageId) || encoding != BitmapData.ENCODING_INLINE
                    || type != BitmapData.TYPE_PNG_8888) {
                return;
            }
            try {
                BufferedImage image = ImageIO.read(new ByteArrayInputStream(data));
                if (image != null) bitmaps.put(imageId, image);
            } catch (IOException e) {
                throw new UncheckedIOException(e);
            }
        }
    }

    /**
     * AndroidPaintContext's canvas calls on a Java2D image, antialiased. SoftwareRasterPaintContext
     * ignores clips and rounded rectangles, so every call a modifier chain makes is overridden;
     * so are bitmaps; the rest (text, paths) stays the raster's no-op or approximation.
     */
    static class Java2DPaintContext extends SoftwareRasterPaintContext {
        /** android.graphics.Paint defaults: opaque black, FILL, hairline (0). */
        static final int DEFAULT_COLOR = 0xFF000000;
        static final int DEFAULT_STYLE = PaintBundle.STYLE_FILL;
        static final float DEFAULT_STROKE_WIDTH = 0f;
        /** android.graphics.Paint's default miter limit. */
        static final float MITER_LIMIT = 4f;

        final BufferedImage image;
        final Graphics2D graphics;
        /** Canvas.save() entries: the matrix and the clip. */
        final ArrayDeque<Object[]> canvasStack = new ArrayDeque<>();
        /** savePaint() entries: color, style, stroke width's float bits. */
        final ArrayDeque<int[]> paintStack = new ArrayDeque<>();
        int color = DEFAULT_COLOR;
        int style = DEFAULT_STYLE;
        float strokeWidth = DEFAULT_STROKE_WIDTH;

        /** AndroidPaintContext.mCachedPaintChanges (:1238-1257): only color, style and width. */
        final PaintChangeAdapter paintChanges = new PaintChangeAdapter() {
            @Override public void setColor(int argb) { color = argb; }
            @Override public void setStyle(int paintStyle) { style = paintStyle; }
            @Override public void setStrokeWidth(float width) { strokeWidth = width; }
        };

        final AndroidLikeContext remote;

        Java2DPaintContext(AndroidLikeContext context, int width, int height) {
            super(context, width, height);
            remote = context;
            image = new BufferedImage(width, height, BufferedImage.TYPE_INT_ARGB);
            graphics = image.createGraphics();
            graphics.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
            graphics.setRenderingHint(RenderingHints.KEY_STROKE_CONTROL, RenderingHints.VALUE_STROKE_PURE);
        }

        // :238-242 and :1503-1507, mCanvas.save().
        @Override public void save() { canvasStack.push(new Object[] {graphics.getTransform(), graphics.getClip()}); }
        @Override public void matrixSave() { save(); }
        // :247-253: a layer saves as save() does; its alpha is not modelled.
        @Override public void saveLayer(float x, float y, float width, float height) { save(); }

        // :256-259 and :1509-1512, mCanvas.restore().
        @Override public void restore() {
            if (canvasStack.isEmpty()) return;
            Object[] saved = canvasStack.pop();
            graphics.setTransform((AffineTransform) saved[0]);
            graphics.setClip((Shape) saved[1]);
        }
        @Override public void matrixRestore() { restore(); }

        // :461-464 and :1481-1484, mCanvas.translate.
        @Override public void translate(float x, float y) { graphics.translate(x, y); }
        @Override public void matrixTranslate(float x, float y) { graphics.translate(x, y); }

        // :299 and :1471-1478, mCanvas.scale with an optional pivot.
        @Override public void scale(float scaleX, float scaleY) { graphics.scale(scaleX, scaleY); }
        @Override public void matrixScale(float scaleX, float scaleY, float centerX, float centerY) {
            if (Float.isNaN(centerX)) {
                graphics.scale(scaleX, scaleY);
            } else {
                graphics.translate(centerX, centerY);
                graphics.scale(scaleX, scaleY);
                graphics.translate(-centerX, -centerY);
            }
        }

        // :1493-1500, mCanvas.rotate with an optional pivot (degrees).
        @Override public void matrixRotate(float degrees, float pivotX, float pivotY) {
            if (Float.isNaN(pivotX)) {
                graphics.rotate(Math.toRadians(degrees));
            } else {
                graphics.rotate(Math.toRadians(degrees), pivotX, pivotY);
            }
        }

        // :1515-1518, mCanvas.clipRect (intersect).
        @Override public void clipRect(float left, float top, float right, float bottom) {
            graphics.clip(new Rectangle2D.Float(left, top, right - left, bottom - top));
        }

        /**
         * :1521-1543: Path.addRoundRect(0, 0, width, height, radii, CW) with radii in the order
         * top-left (topStart), top-right (topEnd), bottom-right (bottomEnd), bottom-left
         * (bottomStart), then mCanvas.clipPath (intersect).
         */
        @Override public void roundedClipRect(float width, float height, float topStart,
                float topEnd, float bottomStart, float bottomEnd) {
            graphics.clip(roundRectPath(width, height, topStart, topEnd, bottomEnd, bottomStart));
        }

        /**
         * A rectangle with circular corners. Skia's SkRRect::setRectRadii scales
         * every radius down by one factor when two on a side add up to more than the side.
         */
        static Path2D roundRectPath(float width, float height, float topLeft, float topRight,
                float bottomRight, float bottomLeft) {
            double scale = 1;
            scale = Math.min(scale, sideScale(width, topLeft, topRight));
            scale = Math.min(scale, sideScale(width, bottomLeft, bottomRight));
            scale = Math.min(scale, sideScale(height, topLeft, bottomLeft));
            scale = Math.min(scale, sideScale(height, topRight, bottomRight));
            double tl = Math.max(0, topLeft) * scale, tr = Math.max(0, topRight) * scale;
            double br = Math.max(0, bottomRight) * scale, bl = Math.max(0, bottomLeft) * scale;
            Path2D.Double path = new Path2D.Double();
            path.moveTo(tl, 0);
            path.lineTo(width - tr, 0);
            quarter(path, width - tr, 0, width, 0, width, tr);
            path.lineTo(width, height - br);
            quarter(path, width, height - br, width, height, width - br, height);
            path.lineTo(bl, height);
            quarter(path, bl, height, 0, height, 0, height - bl);
            path.lineTo(0, tl);
            quarter(path, 0, tl, 0, 0, tl, 0);
            path.closePath();
            return path;
        }

        static double sideScale(float side, float first, float second) {
            double sum = Math.max(0, first) + Math.max(0, second);
            return sum > side ? side / sum : 1;
        }

        /** 4/3 (sqrt(2) - 1): the control-point ratio of a cubic quarter circle. */
        static final double KAPPA = 0.5522847498307936;

        /** A quarter circle from the current point (startX, startY) to (endX, endY) about the
         * rectangle corner (cornerX, cornerY); a zero radius makes it a corner. */
        static void quarter(Path2D.Double path, double startX, double startY, double cornerX,
                double cornerY, double endX, double endY) {
            path.curveTo(startX + (cornerX - startX) * KAPPA, startY + (cornerY - startY) * KAPPA,
                    endX + (cornerX - endX) * KAPPA, endY + (cornerY - endY) * KAPPA, endX, endY);
        }

        // :516-519, :538-542, :492-495, :504-507 and :498-501: mCanvas.draw* with mPaint.
        @Override public void drawRect(float left, float top, float right, float bottom) {
            paint(new Rectangle2D.Float(left, top, right - left, bottom - top));
        }
        @Override public void drawRoundRect(float left, float top, float right, float bottom,
                float radiusX, float radiusY) {
            paint(new RoundRectangle2D.Float(left, top, right - left, bottom - top, 2 * radiusX, 2 * radiusY));
        }
        @Override public void drawCircle(float centerX, float centerY, float radius) {
            paint(new Ellipse2D.Float(centerX - radius, centerY - radius, 2 * radius, 2 * radius));
        }
        @Override public void drawOval(float left, float top, float right, float bottom) {
            paint(new Ellipse2D.Float(left, top, right - left, bottom - top));
        }
        @Override public void drawLine(float x1, float y1, float x2, float y2) {
            stroke(new Line2D.Float(x1, y1, x2, y2));
        }

        // :276-296, mCanvas.drawBitmap(bitmap, src, dst, mPaint) of a cached bitmap.
        @Override public void drawBitmap(int imageId, int srcLeft, int srcTop, int srcRight,
                int srcBottom, int dstLeft, int dstTop, int dstRight, int dstBottom, int cdId) {
            BufferedImage bitmap = remote.bitmaps.get(imageId);
            if (bitmap == null) return;
            graphics.drawImage(bitmap, dstLeft, dstTop, dstRight, dstBottom, srcLeft, srcTop,
                    srcRight, srcBottom, null);
        }

        /** android.graphics.Paint.Style: FILL fills, STROKE strokes, FILL_AND_STROKE does both. */
        void paint(Shape shape) {
            graphics.setColor(new Color(color, true));
            if (style != PaintBundle.STYLE_STROKE) graphics.fill(shape);
            if (style != PaintBundle.STYLE_FILL) stroke(shape);
        }

        /** Android's default cap is BUTT and join MITER. */
        void stroke(Shape shape) {
            graphics.setColor(new Color(color, true));
            graphics.setStroke(new BasicStroke(strokeWidth, BasicStroke.CAP_BUTT,
                    BasicStroke.JOIN_MITER, MITER_LIMIT));
            graphics.draw(shape);
        }

        // :1466-1468, paintData.applyPaintChange(this, mCachedPaintChanges).
        @Override public void applyPaint(PaintBundle paintBundle) {
            paintBundle.applyPaintChange(this, paintChanges);
        }

        // :522-530, a copy of mPaint pushed and popped.
        @Override public void savePaint() {
            paintStack.push(new int[] {color, style, Float.floatToIntBits(strokeWidth)});
        }
        @Override public void restorePaint() {
            if (paintStack.isEmpty()) return;
            int[] saved = paintStack.pop();
            color = saved[0];
            style = saved[1];
            strokeWidth = Float.intBitsToFloat(saved[2]);
        }

        // :532-535, mPaint.reset() then the bundle.
        @Override public void replacePaint(PaintBundle paintBundle) {
            resetPaint();
            applyPaint(paintBundle);
        }

        // :1581-1590, mPaint.reset().
        @Override public void reset() { resetPaint(); }

        void resetPaint() {
            color = DEFAULT_COLOR;
            style = DEFAULT_STYLE;
            strokeWidth = DEFAULT_STROKE_WIDTH;
        }
    }

    /**
     * Usage: ModifierChainGoldenProbe <documents dir> <output dir> <outcomes file>. The outcomes go
     * to their own file because remote-core prints to stdout too.
     */
    public static void main(String[] args) throws Exception {
        File[] documents = new File(args[0]).listFiles((dir, name) -> name.endsWith(".rc"));
        Arrays.sort(documents); // lint-ok: R15 a stable output order; a few hundred files
        File output = new File(args[1]);
        output.mkdirs();
        try (PrintStream log = new PrintStream(new File(args[2]), StandardCharsets.UTF_8)) {
            for (File document : documents) {
                String name = document.getName().replaceFirst("\\.rc$", "");
                try {
                    BufferedImage frame = play(Files.readAllBytes(document.toPath()));
                    File rows = new File(document.getParentFile(), name + ROWS_SUFFIX);
                    if (rows.exists()) {
                        String[] range = Files.readString(rows.toPath()).trim().split(" ");
                        frame = frame.getSubimage(0, Integer.parseInt(range[0]), frame.getWidth(),
                                Integer.parseInt(range[1]));
                    }
                    ImageIO.write(frame, "png", new File(output, name + ".png"));
                    log.println(name + " ok");
                } catch (Throwable thrown) {
                    log.println(name + " error " + thrown.toString().replace('\n', ' '));
                }
            }
        }
    }

    /** RemoteComposeView.setDocument, then onDraw FRAMES times; returns the last frame. */
    static BufferedImage play(byte[] bytes) {
        CoreDocument document = new CoreDocument();
        document.initFromBuffer(RemoteComposeBuffer.fromInputStream(new ByteArrayInputStream(bytes)));
        AndroidLikeContext context = new AndroidLikeContext();
        document.initializeContext(context, null);
        context.setAnimationEnabled(true);
        context.setDensity(1f);
        context.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, -Float.MAX_VALUE);
        document.applyDataOperations(context);
        int width = document.getWidth();
        int height = document.getHeight();
        Java2DPaintContext paint = null;
        for (int frame = 0; frame < FRAMES; frame++) {
            paint = new Java2DPaintContext(context, width, height);
            context.setPaintContext(paint);
            if (frame == 0) document.invalidateMeasure();
            float animationTime = frame * FRAME_MS / 1000f;
            context.setAnimationTime(animationTime);
            context.loadFloat(RemoteContext.ID_ANIMATION_TIME, animationTime);
            context.currentTime = (long) frame * FRAME_MS;
            context.mWidth = width;
            context.mHeight = height;
            document.paint(context, Theme.LIGHT);
        }
        return paint.image;
    }
}
