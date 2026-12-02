# Traces a black-on-white drawing (PNG) into a 24x24 SVG path. Curfinity was
# made with it, then turned 90° counter-clockwise (gap on top) in the SVG.
# Needs numpy, pillow and contourpy: python curfinity_trace.py in.png out.svg
import sys, numpy as np, contourpy
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
g = np.asarray(Image.open(src).convert('L'), dtype=float)
ink = 255 - g
gen = contourpy.contour_generator(z=ink, line_type='Separate')
lines = [l for l in gen.lines(127.5) if len(l) > 20]
def rdp(p, eps):
    if len(p) < 3: return p
    a, b = p[0], p[-1]; d = b - a; n = np.hypot(*d)
    dist = np.abs(d[0]*(p[:,1]-a[1]) - d[1]*(p[:,0]-a[0])) / n if n else np.hypot(*(p - a).T)
    i = int(np.argmax(dist))
    if dist[i] > eps:
        return np.vstack([rdp(p[:i+1], eps)[:-1], rdp(p[i:], eps)])
    return np.array([a, b])
polys = []
for l in lines:
    l = l[:-1] if np.allclose(l[0], l[-1]) else l
    # split closed ring at farthest point for rdp
    k = int(np.argmax(np.hypot(*(l - l[0]).T)))
    p = np.vstack([rdp(l[:k+1], 0.35)[:-1], rdp(np.vstack([l[k:], l[:1]]), 0.35)[:-1]])
    polys.append(p)
allp = np.vstack(polys)
lo, hi = allp.min(0), allp.max(0)
size = (hi - lo).max()
# fit into 24x24 with 1 unit padding, centred
scale = 22 / size
off = (24 - (hi - lo) * scale) / 2
def tr(p): return (p - lo) * scale + off
d = ''
for p in polys:
    q = tr(p)
    d += 'M' + ' L'.join(f'{x:.2f} {y:.2f}' for x, y in q) + 'Z '
open(out, 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path fill-rule="evenodd" d="{d.strip()}"/></svg>\n')
print(len(polys), [len(p) for p in polys], 'scale', scale, 'bbox', lo, hi)
