# Fonts for tv_screenshots.dart: Flutter's Roboto, with the star and arrows an Android device takes
# from its symbol font, which a test can't. Needs fontTools.
#   python3 tool/tv_fonts.py <flutter sdk>/bin/cache/artifacts/material_fonts DejaVuSans.ttf <folder>
import shutil, sys
from pathlib import Path
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

source, symbols, out = Path(sys.argv[1]), TTFont(sys.argv[2]), Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)
shutil.copy(source / "MaterialIcons-Regular.otf", out)
names, glyphs = symbols.getBestCmap(), symbols.getGlyphSet()
for weight in ["Regular", "Medium", "Bold", "Black", "Light", "Italic"]:
    font = TTFont(source / f"Roboto-{weight}.ttf")
    assert font["head"].unitsPerEm == symbols["head"].unitsPerEm
    for code in map(ord, "★→←"):
        if code in font.getBestCmap():
            continue
        name, pen = f"symbol{code:x}", TTGlyphPen(None)
        glyphs[names[code]].draw(pen)
        font.setGlyphOrder(font.getGlyphOrder() + [name])
        font["glyf"][name] = pen.glyph()
        font["hmtx"][name] = symbols["hmtx"][names[code]]
        for table in font["cmap"].tables:
            if table.isUnicode():
                table.cmap[code] = name
    font.save(out / f"Roboto-{weight}.ttf")
