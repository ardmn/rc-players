//! Glyph outlines for text GPUI cannot rotate.
//!
//! GPUI paints glyphs as axis-aligned atlas sprites: `Window::paint_glyph` always uses the unit
//! transformation, and the text system keeps glyph rasterization private. Text that Remote Compose
//! rotates per glyph (`DrawTextOnPath`) is therefore drawn from the font's outlines as filled
//! paths instead. A host registers the bytes of a font it has also added to GPUI's text system
//! (`TextSystem::add_fonts`) under the family name the player draws with; families without
//! registered outlines keep drawing upright glyphs.

use std::collections::HashMap;
use std::sync::{Arc, OnceLock, RwLock};

use gpui::{FillOptions, FillRule, PathBuilder, PathStyle, Pixels, Point, point, px};

fn registry() -> &'static RwLock<HashMap<String, Arc<[u8]>>> {
    static REGISTRY: OnceLock<RwLock<HashMap<String, Arc<[u8]>>>> = OnceLock::new();
    REGISTRY.get_or_init(Default::default)
}

/// Registers `data` (a TrueType/OpenType font, face 0) as the outlines of `family`. Returns false,
/// and registers nothing, when `data` does not parse as a font.
pub fn register_font_outlines(family: impl Into<String>, data: Arc<[u8]>) -> bool {
    if ttf_parser::Face::parse(&data, 0).is_err() {
        return false;
    }
    registry()
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .insert(family.into(), data);
    true
}

/// Whether `family` has registered outlines.
pub fn has_font_outlines(family: &str) -> bool {
    registry()
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .contains_key(family)
}

/// One glyph placed on a baseline: its origin, the clockwise rotation of its baseline in radians,
/// and its em size, all in device pixels.
#[derive(Clone, Copy, Debug)]
pub struct GlyphPlacement {
    pub origin: Point<Pixels>,
    pub rotation: f32,
    pub font_size: f32,
}

/// What the registered outlines can draw for one character.
pub enum GlyphOutline {
    /// The glyph's filled outline, placed.
    Path(gpui::Path),
    /// A glyph that draws nothing on purpose: whitespace, which has no contours.
    Empty,
    /// No usable outline: the family has none registered, the font lacks the character, or it
    /// has the glyph only as a bitmap or colour image. Draw it another way.
    Unsupported,
}

/// The filled outline of `ch` in `family`, placed by `placement`.
pub fn glyph_outline(family: &str, ch: char, placement: GlyphPlacement) -> GlyphOutline {
    let Some(data) = registry()
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .get(family)
        .cloned()
    else {
        return GlyphOutline::Unsupported;
    };
    let Ok(face) = ttf_parser::Face::parse(&data, 0) else {
        return GlyphOutline::Unsupported;
    };
    let Some(glyph) = face.glyph_index(ch) else {
        return GlyphOutline::Unsupported;
    };
    let units = f32::from(face.units_per_em());
    if units <= 0.0 {
        return GlyphOutline::Unsupported;
    }
    let mut sink = OutlineSink {
        builder: PathBuilder::fill().with_style(PathStyle::Fill(FillOptions {
            fill_rule: FillRule::NonZero,
        })),
        scale: placement.font_size / units,
        cos: placement.rotation.cos(),
        sin: placement.rotation.sin(),
        origin: placement.origin,
    };
    // `outline_glyph` has no answer both for a glyph without contours and for one that exists
    // only as a bitmap or colour image; only whitespace is meant to draw nothing.
    if face.outline_glyph(glyph, &mut sink).is_none() {
        return if ch.is_whitespace() {
            GlyphOutline::Empty
        } else {
            GlyphOutline::Unsupported
        };
    }
    match sink.builder.build() {
        Ok(path) => GlyphOutline::Path(path),
        Err(_) => GlyphOutline::Unsupported,
    }
}

struct OutlineSink {
    builder: PathBuilder,
    scale: f32,
    cos: f32,
    sin: f32,
    origin: Point<Pixels>,
}

impl OutlineSink {
    /// Font units (y up) to device pixels: scaled to the em, flipped to y down, rotated about the
    /// glyph origin and moved onto it.
    fn map(&self, x: f32, y: f32) -> Point<Pixels> {
        let lx = x * self.scale;
        let ly = -y * self.scale;
        point(
            self.origin.x + px(lx * self.cos - ly * self.sin),
            self.origin.y + px(lx * self.sin + ly * self.cos),
        )
    }
}

impl ttf_parser::OutlineBuilder for OutlineSink {
    fn move_to(&mut self, x: f32, y: f32) {
        let p = self.map(x, y);
        self.builder.move_to(p);
    }

    fn line_to(&mut self, x: f32, y: f32) {
        let p = self.map(x, y);
        self.builder.line_to(p);
    }

    fn quad_to(&mut self, x1: f32, y1: f32, x: f32, y: f32) {
        let (c, p) = (self.map(x1, y1), self.map(x, y));
        self.builder.curve_to(p, c);
    }

    fn curve_to(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) {
        let (c1, c2, p) = (self.map(x1, y1), self.map(x2, y2), self.map(x, y));
        self.builder.cubic_bezier_to(p, c1, c2);
    }

    fn close(&mut self) {
        self.builder.close();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn kind(outline: GlyphOutline) -> &'static str {
        match outline {
            GlyphOutline::Path(_) => "path",
            GlyphOutline::Empty => "empty",
            GlyphOutline::Unsupported => "unsupported",
        }
    }

    #[test]
    fn missing_glyphs_are_unsupported_and_whitespace_is_empty() {
        let font = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../Tests/RcNativePlayerUIKitTests/Fixtures/fonts/Roboto-Regular.ttf");
        let Ok(bytes) = std::fs::read(&font) else {
            return;
        };
        assert!(register_font_outlines(
            "OutlineTestRoboto",
            Arc::from(bytes)
        ));
        let at = GlyphPlacement {
            origin: point(px(10.0), px(10.0)),
            rotation: std::f32::consts::FRAC_PI_2,
            font_size: 24.0,
        };
        assert_eq!(kind(glyph_outline("OutlineTestRoboto", 'X', at)), "path");
        assert_eq!(kind(glyph_outline("OutlineTestRoboto", ' ', at)), "empty");
        // Roboto has no snowman.
        assert_eq!(
            kind(glyph_outline("OutlineTestRoboto", '\u{2603}', at)),
            "unsupported"
        );
        assert_eq!(kind(glyph_outline("NoSuchFamily", 'X', at)), "unsupported");
    }

    #[test]
    fn data_that_is_not_a_font_registers_nothing() {
        assert!(!register_font_outlines("NotAFont", Arc::from(&b"nope"[..])));
        assert!(!has_font_outlines("NotAFont"));
    }

    #[test]
    fn a_quarter_turn_maps_the_ascent_to_positive_x() {
        let sink = OutlineSink {
            builder: PathBuilder::fill(),
            scale: 0.5,
            cos: 0.0,
            sin: 1.0,
            origin: point(px(100.0), px(50.0)),
        };
        // 20 units up the glyph (y up), at half scale: 10 px "up", which a 90° clockwise baseline
        // turns to +x.
        let p = sink.map(0.0, 20.0);
        assert_eq!((f32::from(p.x), f32::from(p.y)), (110.0, 50.0));
        // Along the baseline: +y on the page.
        let p = sink.map(20.0, 0.0);
        assert_eq!((f32::from(p.x), f32::from(p.y)), (100.0, 60.0));
    }
}
