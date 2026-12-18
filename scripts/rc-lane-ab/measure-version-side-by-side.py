"""Compose `<name>-v4.png` / `<name>-v5.png` pairs into labelled side-by-side images.

Usage: python3 scripts/rc-lane-ab/measure-version-side-by-side.py <pairs dir> <output dir>

The pairs are what `RcMeasureVersionDefaultEvidenceTest` writes with `-Prc.measureVersion.out`;
`renders/measure-version-default/` holds the committed result.
"""
import sys, os, glob
from PIL import Image, ImageDraw
src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
for v4p in sorted(glob.glob(os.path.join(src, '*-v4.png'))):
    name = os.path.basename(v4p)[:-7]
    a = Image.open(v4p).convert('RGB'); b = Image.open(os.path.join(src, name + '-v5.png')).convert('RGB')
    gap, label = 8, 16
    W = a.width + b.width + gap; H = max(a.height, b.height) + label
    out = Image.new('RGB', (W, H), (255, 255, 255))
    d = ImageDraw.Draw(out)
    d.text((2, 2), 'measure version 4', fill=(0, 0, 0))
    d.text((a.width + gap + 2, 2), 'measure version 5', fill=(0, 0, 0))
    out.paste(a, (0, label)); out.paste(b, (a.width + gap, label))
    d.line([(a.width + gap // 2, 0), (a.width + gap // 2, H)], fill=(200, 0, 0), width=2)
    out.save(os.path.join(dst, name + '-v4-v5.png'), optimize=True)
    print(name, a.size)
