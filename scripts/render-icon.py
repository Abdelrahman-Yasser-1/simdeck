#!/usr/bin/env python3
"""Renders assets/AppIcon.svg to assets/AppIcon-1024.png with a soft drop shadow.

Needs Python 3 with cairosvg and Pillow (pip install cairosvg pillow).
Usage: scripts/render-icon.py
"""
import io
import pathlib

import cairosvg
from PIL import Image, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
SVG = ROOT / "assets" / "AppIcon.svg"
OUT = ROOT / "assets" / "AppIcon-1024.png"
SIDE = 1024

png = cairosvg.svg2png(bytestring=SVG.read_bytes(), output_width=SIDE, output_height=SIDE)
icon = Image.open(io.BytesIO(png)).convert("RGBA")

# macOS icons carry a gentle shadow under the rounded square.
shadow = Image.new("RGBA", icon.size, (0, 0, 0, 0))
shadow.paste(Image.new("RGBA", icon.size, (0, 0, 0, 110)), (0, 0), icon.split()[3])
shadow = shadow.filter(ImageFilter.GaussianBlur(SIDE * 0.02))

out = Image.new("RGBA", icon.size, (0, 0, 0, 0))
out.alpha_composite(shadow, (0, int(SIDE * 0.012)))
out.alpha_composite(icon)
out.save(OUT)
print(f"Wrote {OUT}")
