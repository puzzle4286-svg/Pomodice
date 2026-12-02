# Builds assets/fonts/Curfinity.ttf from assets/curfinity.svg: U+E000 as a
# centred icon, U+221E sized for text. Needs fonttools:
# python tool/curfinity_font.py assets/curfinity.svg assets/fonts/Curfinity.ttf
import re, sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
svg, out = sys.argv[1], sys.argv[2]
d = re.search(r' d="([^"]+)"', open(svg).read()).group(1)
rings = []
for part in d.split('Z'):
    pts = [tuple(map(float, p.split())) for p in re.split(r'[ML]', part) if p.strip()]
    if pts: rings.append(pts)
EM = 1000
def area(r): return sum(x1*y2 - x2*y1 for (x1, y1), (x2, y2) in zip(r, r[1:] + r[:1])) / 2
ys = [y for r in rings for _, y in r]
def font_pts(r, dx, text):
    if not text:
        # As an icon: 20 of 24 units wide, like Material icons.
        q = [(12 + (x - 12) * 20 / 22, 12 + (y - 12) * 20 / 22) for x, y in r]
        return [(round(x * EM / 24 + dx), round((24 - y) * EM / 24 - 125)) for x, y in q]
    # In text: about as wide as a numeral pair, centred on the math axis
    # like the usual sign.
    k = 820 / (max(xs) - min(xs))
    mid = (max(ys) + min(ys)) / 2
    return [(round((x - min(xs)) * k + dx), round((mid - y) * k + 330)) for x, y in r]
xs = [x for r in rings for x, _ in r]
minx, maxx = min(xs) * EM / 24, max(xs) * EM / 24
def glyph(dx, text=False):
    pen = TTGlyphPen(None)
    big = max(rings, key=lambda r: abs(area(r)))
    for r in rings:
        p = font_pts(r, dx, text)
        a = area(p)
        # TrueType: outer contours clockwise (negative area in y-up), holes counter-clockwise.
        if (r is big) != (a < 0): p = p[::-1]
        pen.moveTo(p[0])
        for q in p[1:]: pen.lineTo(q)
        pen.closePath()
    return pen.glyph()
side = 60
text_dx = side
text_adv = 820 + 2 * side
fb = FontBuilder(EM, isTTF=True)
fb.setupGlyphOrder(['.notdef', 'curfinity', 'curfinity.icon'])
fb.setupCharacterMap({0x221E: 'curfinity', 0xE000: 'curfinity.icon'})
empty = TTGlyphPen(None).glyph()
gt, gi = glyph(text_dx, True), glyph(0)
fb.setupGlyf({'.notdef': empty, 'curfinity': gt, 'curfinity.icon': gi})
# The left side bearing must match each glyph's left edge, or renderers
# move the glyph to it.
lsb = lambda g: (g.recalcBounds(fb.font['glyf']), g.xMin)[1]
fb.setupHorizontalMetrics({'.notdef': (500, 0), 'curfinity': (text_adv, lsb(gt)), 'curfinity.icon': (EM, lsb(gi))})
fb.setupHorizontalHeader(ascent=875, descent=-125)
fb.setupNameTable({'familyName': 'Curfinity', 'styleName': 'Regular'})
fb.setupOS2(sTypoAscender=875, sTypoDescender=-125, usWinAscent=875, usWinDescent=125)
fb.setupPost()
fb.save(out)
print('ok', text_adv)
