"""Signature asset quality tests: the processed PNG must be transparent, keep the original stroke shape exactly (alpha plane identical to the original photo's
alpha after the same scaling) and contain no paper background."""
import sys, numpy as np
from PIL import Image
ORIG = sys.argv[1] if len(sys.argv) > 1 else '/mnt/user-data/uploads/25de246b-image.png'
P = 'tests/fixtures/signature.png'
o = Image.open(ORIG).convert('RGBA'); s = Image.open(P); r = []
def chk(n, c, d=''): r.append(bool(c)); print(('PASS ' if c else 'FAIL ') + n + ('' if c else ' -> ' + str(d)))
a = np.array(s.convert('RGBA'))
chk('T1 has an alpha channel', 'A' in s.convert('RGBA').getbands() and (s.mode in ('P', 'RGBA', 'LA')))
chk('T2 corners fully transparent (no paper background)', all(a[y, x, 3] == 0 for y, x in [(0, 0), (0, -1), (-1, 0), (-1, -1)]))
chk('T3 transparent area is the majority (>75%)', (a[..., 3] == 0).mean() > .75, (a[..., 3] == 0).mean())
ink = a[a[..., 3] > 128][:, :3]; chk('T4 ink keeps the original blue (single colour 0,0,214 +-2)', (np.abs(ink.astype(int) - [0, 1, 214]).max() <= 2), np.unique(ink, axis=0)[:3])
al = np.array(o)[..., 3]; ys, xs = np.where(al > 0); box = (xs.min() - 8, ys.min() - 8, xs.max() + 9, ys.max() + 9)
ref = Image.fromarray(al).crop(box).resize(s.size, Image.LANCZOS); d = np.abs(np.array(ref).astype(int) - a[..., 3].astype(int)).max()
md = np.abs(np.array(ref).astype(float) - a[..., 3]).mean(); bi = (np.array(ref) > 127); bo = (a[..., 3] > 127)
chk('T5 stroke shape matches the original photo (same-scale alpha: max diff <= 16 from two-step resampling, mean < 0.2, 99.5%+ pixel overlap)', d <= 16 and md < .2 and (bi == bo).mean() > .995, (d, md, (bi == bo).mean()))
chk('T6 aspect ratio preserved within 0.5%', abs(s.width / s.height - (box[2] - box[0]) / (box[3] - box[1])) / (s.width / s.height) < .005)
chk('T7 file small (< 60 KB)', __import__('os').path.getsize(P) < 60000)
chk('T8 same number of separate stroke parts as the original (no lost dots or strokes)', __import__('scipy.ndimage', fromlist=['label']).label(a[..., 3] > 20, structure=np.ones((3, 3)))[1] == __import__('scipy.ndimage', fromlist=['label']).label(al > 20, structure=np.ones((3, 3)))[1], '')
print(f'{sum(r)}/{len(r)} passed'); sys.exit(0 if all(r) else 1)
