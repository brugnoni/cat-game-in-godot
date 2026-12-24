"""Builds Miso (mesh, skeleton, palette, animations) and exports a .glb.

Run with Blender's Python module (pip install bpy pillow):
    python tools/blender/miso.py assets/models/miso.glb [preview_dir]

Axes: Z up, the cat faces -Y, its left side is +X.
Colors come from a palette texture, so a Skin is only another palette.
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

FPS = 30
PALETTE = {  # sampled from the original sprite
    "fur": "F0922F", "stripe": "A84C18", "cream": "FBDDB6", "pink": "F7A79C",
    "nose": "9C3A3C", "black": "120E16", "eye": "FFC933", "white": "FFFFFF",
    "scarf": "BE3032", "scarf_dark": "8E2028", "steel": "938C98", "steel_dark": "6B6472",
    "trim": "DAD2D4", "plum": "543A48", "leather": "7A4526", "leather_dark": "4E2A1E",
    "gold": "F2AE3A", "blade": "E6E3EA",
}
NAMES = list(PALETTE)

verts, faces, face_cols, weights = [], [], [], []


# ---------- mesh helpers ----------

def add(vs, fs, col, bone):
    """col: name or f(face centre) -> name. bone: name or f(index) -> {bone: weight}."""
    base = len(verts)
    for i, v in enumerate(vs):
        verts.append(Vector(v))
        weights.append(bone(i) if callable(bone) else {bone: 1.0})
    for f in fs:
        faces.append([base + i for i in f])
        c = sum((Vector(vs[i]) for i in f), Vector()) / len(f)
        face_cols.append(col(c) if callable(col) else col)


def ball(center, radii, col, bone, seg=10, rings=7, shape=None, rot=None):
    c = Vector(center)
    vs = [(0, 0, 1)]
    for r in range(1, rings):
        t = math.pi * r / rings
        for s in range(seg):
            a = 2 * math.pi * (s + 0.5 * (r % 2)) / seg
            vs.append((math.sin(t) * math.cos(a), math.sin(t) * math.sin(a), math.cos(t)))
    vs.append((0, 0, -1))
    out = []
    for v in vs:
        v = Vector(shape(Vector(v)) if shape else v)
        v = Vector((v.x * radii[0], v.y * radii[1], v.z * radii[2]))
        out.append(c + (rot @ v if rot else v))
    fs = [(0, 1 + s, 1 + (s + 1) % seg) for s in range(seg)]
    for r in range(rings - 2):
        a, b = 1 + r * seg, 1 + (r + 1) * seg
        for s in range(seg):
            n = (s + 1) % seg
            if r % 2 == 0:  # rows are staggered, so split into triangles
                fs += [(a + s, b + s, b + n), (a + s, b + n, a + n)]
            else:
                fs += [(a + s, b + s, a + n), (a + n, b + s, b + n)]
    last = len(vs) - 1
    k = 1 + (rings - 2) * seg
    fs += [(k + (s + 1) % seg, k + s, last) for s in range(seg)]
    add(out, fs, col, bone)
    return out, fs


def tube(points, radii, col, bones, seg=8, caps=(True, True), side=(1, 0, 0), phase=0.5):
    """Rings along points. radii: (side, other). col may be a list per segment.
    bones: one name, or a list with one name or weight dict per ring."""
    pts = [Vector(p) for p in points]
    vs = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = (Vector(side) - t * t.dot(Vector(side))).normalized()
        w = t.cross(u)
        ru, rw = radii[i]
        for s in range(seg):
            a = 2 * math.pi * (s + phase) / seg
            vs.append(p + u * math.cos(a) * ru + w * math.sin(a) * rw)
    seg_cols = col if isinstance(col, list) else [col] * (len(pts) - 1)
    ring_bone = bones if isinstance(bones, list) else [bones] * len(pts)
    first = len(faces)
    fs, cols = [], []
    for i in range(len(pts) - 1):
        for s in range(seg):
            n = (s + 1) % seg
            fs.append((i * seg + s, i * seg + n, (i + 1) * seg + n, (i + 1) * seg + s))
            cols.append(seg_cols[i])
    if caps[0]:
        fs.append(tuple(reversed(range(seg))))
        cols.append(seg_cols[0])
    if caps[1]:
        fs.append(tuple((len(pts) - 1) * seg + s for s in range(seg)))
        cols.append(seg_cols[-1])

    def weight(i):
        b = ring_bone[i // seg]
        return b if isinstance(b, dict) else {b: 1.0}

    add(vs, fs, "fur", weight)
    for i, c in enumerate(cols):
        if callable(c):
            f = faces[first + i]
            c = c(sum((verts[j] for j in f), Vector()) / len(f))
        face_cols[first + i] = c


def slab(corners, thick, col, bone, edge=None):
    """Thin plate from an outline; thickness goes along its normal."""
    p = [Vector(c) for c in corners]
    n = (p[1] - p[0]).cross(p[2] - p[0]).normalized() * thick
    k = len(p)
    vs = p + [v + n for v in p]
    add(vs, [tuple(reversed(range(k))), tuple(range(k, 2 * k))], col, bone)
    add(vs, [(i, (i + 1) % k, k + (i + 1) % k, k + i) for i in range(k)], edge or col, bone)


class Surface:
    """Paints flat decals onto a mesh by casting rays from its centre."""

    def __init__(self, center, vs, fs, bone):
        self.c, self.bone = Vector(center), bone
        self.tree = BVHTree.FromPolygons(vs, fs)

    def at(self, az, el, lift):  # degrees; 0, 0 is straight ahead, +az is the cat's left
        a, e = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        hit = self.tree.ray_cast(self.c + d * 2, -d)[0]
        return hit + d * lift

    def stripe(self, path, widths, col, lift=0.007, steps=9):
        """Tapered line through (az, el) points."""
        def lerp(seq, t):
            x = t * (len(seq) - 1)
            i = min(int(x), len(seq) - 2)
            return Vector(seq[i]).lerp(Vector(seq[i + 1]), x - i)
        path = [Vector(p) for p in path]
        ws = [Vector((w, 0)) for w in widths]
        vs = []
        for i in range(steps + 1):
            t = i / steps
            p = lerp(path, t)
            d = (lerp(path, min(t + 0.05, 1)) - lerp(path, max(t - 0.05, 0))).normalized()
            n = Vector((-d.y, d.x)) * lerp(ws, t).x
            vs += [self.at(*(p + n), lift), self.at(*p, lift), self.at(*(p - n), lift)]
        fs = []
        for i in range(steps):
            for k in (0, 1):
                a = i * 3 + k
                fs.append((a, a + 1, a + 4, a + 3))
        add(vs, fs, col, self.bone)

    def disc(self, center, size, col, lift, clip=None, n=16, rings=4):
        cx, cy = center
        pts = [center]
        for r in range(1, rings + 1):
            for i in range(n):
                a = 2 * math.pi * i / n
                pts.append((cx + size[0] * r / rings * math.cos(a),
                            cy + size[1] * r / rings * math.sin(a)))
        if clip:
            pts = [(x, min(y, clip(x))) for x, y in pts]
        vs = [self.at(x, y, lift) for x, y in pts]
        fs = [(0, 1 + i, 1 + (i + 1) % n) for i in range(n)]
        for r in range(rings - 1):
            a, b = 1 + r * n, 1 + (r + 1) * n
            fs += [(a + i, b + i, b + (i + 1) % n, a + (i + 1) % n) for i in range(n)]
        add(vs, fs, col, self.bone)


# ---------- the cat ----------

HEAD = Vector((0, -0.02, 1.27))
TAIL = [(0, 0.13, 0.36), (0, 0.27, 0.29), (0, 0.42, 0.28), (0, 0.55, 0.35), (0, 0.61, 0.48),
        (0, 0.57, 0.61), (0, 0.48, 0.68)]
SCARF_A = [(0.05, 0.17, 0.93), (0.09, 0.31, 0.97), (0.14, 0.47, 0.93), (0.20, 0.64, 0.97)]
SCARF_B = [(-0.05, 0.17, 0.91), (-0.09, 0.28, 0.85), (-0.12, 0.39, 0.74), (-0.17, 0.52, 0.68)]


def build_head():
    def shape(v):
        x, y, z = v
        cheek = 1 + 0.10 * math.exp(-((z + 0.35) ** 2) / 0.12)
        return x * cheek, y * (1 + 0.05 * (z < 0)), z * (0.93 if z > 0 else 0.98)

    def color(c):
        d = c - HEAD
        front = d.y < -0.13
        return "cream" if front and d.z < -0.055 - abs(d.x) * 0.12 and abs(d.x) < 0.25 else "fur"

    vs, fs = ball(HEAD, (0.35, 0.31, 0.285), color, "head", seg=16, rings=11, shape=shape)
    face = Surface(HEAD, vs, fs, "head")
    ball((0, -0.300, 1.185), (0.135, 0.075, 0.075), "cream", "head", seg=10, rings=6)
    ball((0, -0.372, 1.222), (0.036, 0.022, 0.024), "nose", "head", seg=6, rings=4)
    for s in (1, -1):  # smile, on the muzzle
        pts = [(0, -0.379, 1.185), (0.020 * s, -0.378, 1.166), (0.050 * s, -0.366, 1.160),
               (0.076 * s, -0.346, 1.172)]
        tube(pts, [(0.0055, 0.0055)] * 4, "nose", "head", seg=4)
    tube([(0, -0.380, 1.205), (0, -0.380, 1.183)], [(0.0055, 0.0055)] * 2, "nose", "head", seg=4)

    for s in (1, -1):
        brow = lambda x, s=s: 7 + 0.42 * (abs(x) - 28)  # slanted lid: determined look
        lid = lambda x, s=s: brow(x) + 3.6
        face.disc((29 * s, 1), (14.5, 17), "black", 0.006, lid)
        face.disc((30.5 * s, 0.5), (11.5, 14), "eye", 0.010, brow)
        face.disc((24.5 * s, 0.5), (6.5, 13.5), "black", 0.014, brow)
        face.disc((29.5 * s, 3.2), (2.2, 2.4), "white", 0.018)
        face.stripe([(13 * s, 34), (15 * s, 50), (19 * s, 66)], (0.8, 3.2, 1), "stripe")
        for el in (-4, -20):
            face.stripe([(62 * s, el), (84 * s, el + 3), (108 * s, el - 2)], (0.6, 4.0, 1.2), "stripe")
        for el in (38, 14, -10):  # back of the head, seen by the battle camera
            face.stripe([(178 * s, el), (160 * s, el + 3), (138 * s, el - 5)], (4.5, 4, 0.8), "stripe")
        # cheek tufts
        for z, l in ((1.215, 0.105), (1.115, 0.085)):
            tube([(0.31 * s, 0.00, z), (0.31 * s + l * s, 0.035, z - 0.025)],
                 [(0.052, 0.085), (0.004, 0.004)], "fur", "head", seg=5, side=(0, 0, 1))
        # ears
        ear = "ear.L" if s > 0 else "ear.R"
        b = [Vector((0.050 * s, -0.060, 1.500)), Vector((0.345 * s, -0.025, 1.365)),
             Vector((0.200 * s, 0.150, 1.420))]
        tip = Vector((0.270 * s, 0.015, 1.705))
        add([*b, tip], [(0, 1, 3), (1, 2, 3), (2, 0, 3), (0, 2, 1)], "fur", ear)
        mid = (b[0] + b[1]) / 2
        inner = [mid.lerp(b[0], 0.62), mid.lerp(b[1], 0.62), mid.lerp(tip, 0.76)]
        n = (b[1] - b[0]).cross(tip - b[0]).normalized()
        n = n if n.y < 0 else -n
        inner = [p + n * 0.006 + Vector((0, 0, 0.022)) for p in inner]
        add(inner, [(0, 1, 2)], "pink", ear)
    face.stripe([(0, 36), (0, 52), (0, 70)], (0.8, 3.4, 1), "stripe")


def build_body():
    # shorts, tunic, breastplate, neck
    tube([(0, 0, 0.27), (0, 0, 0.34), (0, 0, 0.45)], [(0.19, 0.145), (0.215, 0.165), (0.185, 0.145)],
         "plum", "hips", seg=10)
    tube([(0, 0, 0.44), (0, 0, 0.50)], [(0.200, 0.160)] * 2, "leather", "hips", seg=10)
    tube([(0, 0, 0.49), (0, -0.005, 0.60), (0, -0.01, 0.75), (0, 0, 0.87), (0, 0, 0.93)],
         [(0.180, 0.140), (0.205, 0.162), (0.225, 0.172), (0.185, 0.145), (0.11, 0.10)],
         ["steel_dark", "steel", "steel", "plum"],
         [{"spine": 1}, {"spine": 0.6, "chest": 0.4}, "chest", "chest", "chest"], seg=10)
    tube([(0, -0.146, 0.55), (0, -0.168, 0.77)], [(0.009, 0.012)] * 2, "trim", "chest", seg=4)
    # buckle
    slab([(-0.062, -0.158, 0.420), (0.062, -0.158, 0.420), (0.062, -0.158, 0.525),
          (-0.062, -0.158, 0.525)], 0.026, "gold", "hips")
    slab([(-0.034, -0.183, 0.445), (0.034, -0.183, 0.445), (0.034, -0.183, 0.500),
          (-0.034, -0.183, 0.500)], 0.004, "leather_dark", "hips")
    # skirt plates: angle around the body, width, color
    for ang, w, col in ((-33, 0.105, "leather"), (33, 0.105, "steel"), (-92, 0.10, "steel"),
                        (92, 0.10, "steel"), (150, 0.10, "steel"), (-150, 0.10, "steel")):
        a = math.radians(ang)
        out = Vector((math.sin(a), -math.cos(a), 0))
        side = Vector((math.cos(a), math.sin(a), 0))
        top = Vector((out.x * 0.188, out.y * 0.148, 0.455))
        low = Vector((out.x * 0.262, out.y * 0.215, 0.285))

        def quad(k, t0, t1, lift):
            p0, p1 = top.lerp(low, t0) + out * lift, top.lerp(low, t1) + out * lift
            return [p1 - side * w * k, p1 + side * w * k, p0 + side * w * k * 0.85, p0 - side * w * k * 0.85]
        slab(quad(1, 0, 1, 0), 0.016, "trim", "hips")
        slab(quad(0.74, 0.0, 0.80, 0.014), 0.010, col, "hips")
    # tail
    ring = [{"tail1": 1}, {"tail1": .5, "tail2": .5}, {"tail2": .5, "tail3": .5},
            {"tail3": .5, "tail4": .5}, {"tail4": .5, "tail5": .5}, {"tail5": 1}, {"tail5": 1}]
    pts, rad, cols, wts = [], [], [], []
    for i in range(len(TAIL) - 1):  # each step is fur then a stripe
        a, b = Vector(TAIL[i]), Vector(TAIL[i + 1])
        pts += [a, a.lerp(b, 0.62)]
        rad += [(0.062 + 0.004 * i,) * 2, (0.065 + 0.004 * i,) * 2]
        cols += ["fur", "stripe"]
        wts += [ring[i], ring[i + 1]]
    pts += [Vector(TAIL[-1]), Vector(TAIL[-1]) + Vector((0, -0.045, 0.012))]
    rad += [(0.070, 0.070), (0.032, 0.032)]
    cols += ["fur"]
    cols[-2] = "fur"
    wts += [ring[-1], ring[-1]]
    tube(pts, rad, cols, wts, seg=8)


def build_scarf():
    n = 14
    vs, fs = [], []
    for i in range(n):  # a thick ring that droops at the front
        a = 2 * math.pi * i / n
        out = Vector((math.sin(a), -math.cos(a), 0))
        droop = max(0, math.cos(a)) ** 2
        c = Vector((out.x * 0.165, out.y * 0.145, 0.955 - 0.055 * droop))
        for k in range(6):
            b = 2 * math.pi * k / 6
            vs.append(c + out * math.cos(b) * 0.070 + Vector((0, 0, math.sin(b) * (0.058 + 0.030 * droop))))
    for i in range(n):
        for k in range(6):
            fs.append((i * 6 + k, ((i + 1) % n) * 6 + k, ((i + 1) % n) * 6 + (k + 1) % 6, i * 6 + (k + 1) % 6))
    add(vs, fs, lambda c: "scarf_dark" if c.z < 0.915 - 0.055 * max(0, -c.y / 0.2) else "scarf", "chest")
    for path, name, w in ((SCARF_A, "scarfA", 0.085), (SCARF_B, "scarfB", 0.070)):
        tube(path, [(w * 0.7, 0.028), (w, 0.024), (w * 1.1, 0.020), (w * 0.55, 0.008)],
             "scarf" if name == "scarfA" else "scarf_dark",
             ["chest", {name + "1": .5, name + "2": .5}, {name + "2": .5, name + "3": .5}, name + "3"], seg=6)


SHOULDER = Vector((0.235, 0.0, 0.835))
ELBOW = Vector((0.335, 0.015, 0.655))
WRIST = Vector((0.375, -0.045, 0.500))
PAW = Vector((0.385, -0.070, 0.440))


def side_of(v, s):
    return Vector((v.x * s, v.y, v.z))


def build_limbs():
    for s, n in ((1, ".L"), (-1, ".R")):
        sh, el, wr, paw = (side_of(v, s) for v in (SHOULDER, ELBOW, WRIST, PAW))
        tube([sh, sh.lerp(el, 0.5), el], [(0.068, 0.068), (0.070, 0.070), (0.060, 0.060)], "plum",
             ["upper_arm" + n, "upper_arm" + n, {"upper_arm" + n: .5, "forearm" + n: .5}], seg=8)
        ball(el, (0.060, 0.060, 0.060), "plum", "forearm" + n, seg=8, rings=5)
        tube([el.lerp(wr, 0.10), el.lerp(wr, 0.28), el.lerp(wr, 0.28), wr],
             [(0.082, 0.082), (0.084, 0.084), (0.074, 0.074), (0.064, 0.064)],
             ["trim", "trim", "steel"], "forearm" + n, seg=8)
        ball(paw, (0.074, 0.078, 0.072), "cream", "hand" + n, seg=9, rings=6)
        ball(paw + Vector((-0.050 * s, -0.042, 0.020)), (0.030, 0.034, 0.030), "cream", "hand" + n, seg=6, rings=4)
        # pauldron: trim under, steel cap over
        r = Matrix.Rotation(math.radians(28 * s), 3, "Y")
        dome = lambda v: (v.x, v.y, max(v.z, -0.20))
        cap = lambda v: (v.x, v.y, max(v.z, 0.12))
        c = side_of(Vector((0.262, 0, 0.845)), s)
        ball(c, (0.122, 0.128, 0.105), "trim", "upper_arm" + n, seg=10, rings=6, shape=dome, rot=r)
        ball(c, (0.130, 0.136, 0.120), "steel", "upper_arm" + n, seg=10, rings=6, shape=cap, rot=r)
        # legs
        x = 0.110 * s
        tube([(x, 0, 0.33), (x, 0, 0.24), (x * 1.04, 0, 0.19), (x * 1.06, 0, 0.145), (x * 1.08, 0.005, 0.07)],
             [(0.082, 0.085), (0.080, 0.082), (0.077, 0.079), (0.074, 0.076), (0.072, 0.074)],
             ["plum", "fur", "stripe", "fur"],
             ["thigh" + n, {"thigh" + n: .6, "shin" + n: .4}, "shin" + n, "shin" + n, "foot" + n], seg=8)
        flat = lambda v: (v.x, v.y, max(v.z, -0.62))
        fc = Vector((x * 1.12, -0.045, 0.050))
        vs, fs = ball(fc, (0.090, 0.128, 0.080), "cream", "foot" + n, seg=10, rings=7, shape=flat)
        foot = Surface(fc, vs, fs, "foot" + n)
        for az in (-16, 16):
            foot.stripe([(az, 0), (az, 34)], (2.6, 2.0), "stripe", 0.004, 5)


def build_sword():
    d = Vector((0, -0.80, 0.60)).normalized()  # forward and up, as in the sprite
    o = PAW + Vector((0, -0.01, 0))
    up = d.cross(Vector((1, 0, 0))).normalized()
    b = "weapon"
    tube([o - d * 0.085, o + d * 0.075], [(0.022, 0.022)] * 2, "leather_dark", b, seg=6)
    ball(o - d * 0.100, (0.032, 0.032, 0.032), "gold", b, seg=6, rings=4)
    tube([o + d * 0.075 - up * 0.125, o + d * 0.088, o + d * 0.075 + up * 0.125],
         [(0.026, 0.020), (0.032, 0.026), (0.026, 0.020)], "gold", b, seg=6)
    # diamond blade: light edge above, darker below
    ts = [(0.09, 0.056), (0.44, 0.060), (0.56, 0.004)]
    vs = []
    for t, w in ts:
        c = o + d * t
        vs += [c + up * w, c + Vector((0.016 if w > 0.01 else 0.002, 0, 0)), c - up * w,
               c - Vector((0.016 if w > 0.01 else 0.002, 0, 0))]
    fs = [(i * 4 + k, i * 4 + (k + 1) % 4, i * 4 + 4 + (k + 1) % 4, i * 4 + 4 + k) for i in (0, 1) for k in range(4)]
    axis = o
    add(vs, fs + [(3, 2, 1, 0), (8, 9, 10, 11)],
        lambda c: "blade" if (c - axis).dot(up) > 0 else "steel", b)


# ---------- skeleton ----------

def build_armature():
    data = bpy.data.armatures.new("Skeleton")
    arm = bpy.data.objects.new("Miso", data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None):
        b = data.edit_bones.new(name)
        b.head, b.tail = head, tail
        b.parent = data.edit_bones[parent] if parent else None

    bone("root", (0, 0, 0), (0, 0.15, 0))
    bone("hips", (0, 0, 0.36), (0, 0, 0.47), "root")
    bone("spine", (0, 0, 0.47), (0, 0, 0.64), "hips")
    bone("chest", (0, 0, 0.64), (0, 0, 0.92), "spine")
    bone("head", (0, 0, 0.98), (0, 0, 1.5), "chest")
    for s, n in ((1, ".L"), (-1, ".R")):
        sh, el, wr, paw = (side_of(v, s) for v in (SHOULDER, ELBOW, WRIST, PAW))
        bone("ear" + n, (0.2 * s, 0, 1.45), (0.27 * s, 0, 1.73), "head")
        bone("upper_arm" + n, sh, el, "chest")
        bone("forearm" + n, el, wr, "upper_arm" + n)
        bone("hand" + n, wr, paw + Vector((0, 0, -0.05)), "forearm" + n)
        x = 0.11 * s
        bone("thigh" + n, (x, 0, 0.33), (x * 1.03, 0, 0.21), "hips")
        bone("shin" + n, (x * 1.03, 0, 0.21), (x * 1.08, 0, 0.09), "thigh" + n)
        bone("foot" + n, (x * 1.08, 0, 0.09), (x * 1.1, -0.12, 0.03), "shin" + n)
    bone("weapon", PAW, PAW + Vector((0, -0.16, 0.12)), "hand.L")
    for i in range(5):
        bone(f"tail{i + 1}", TAIL[i], TAIL[i + 1], f"tail{i}" if i else "hips")
    for name, path in (("scarfA", SCARF_A), ("scarfB", SCARF_B)):
        for i in range(3):
            bone(f"{name}{i + 1}", path[i], path[i + 1], f"{name}{i}" if i else "chest")
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def build_mesh(arm, palette_path):
    build_head()
    build_body()
    build_scarf()
    build_limbs()
    build_sword()
    mesh = bpy.data.meshes.new("Miso")
    mesh.from_pydata(verts, [], faces)
    obj = bpy.data.objects.new("MisoMesh", mesh)
    bpy.context.collection.objects.link(obj)

    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        u = (NAMES.index(face_cols[poly.index]) + 0.5) / len(NAMES)
        for li in poly.loop_indices:
            uv.data[li].uv = (u, 0.5)

    img = bpy.data.images.new("miso_palette", len(NAMES) * 4, 4)
    row = []
    for n in NAMES:
        rgb = [int(PALETTE[n][i:i + 2], 16) / 255 for i in (0, 2, 4)]
        row += [*rgb, 1.0] * 4
    img.pixels = row * 4
    img.filepath_raw, img.file_format = palette_path, "PNG"
    img.save()
    mat = bpy.data.materials.new("palette")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    tex = nodes.new("ShaderNodeTexImage")
    tex.image, tex.interpolation = img, "Closest"
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.85
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    mesh.materials.append(mat)

    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    known = {b.name for b in arm.data.bones}
    for i, ws in enumerate(weights):
        for b, w in ws.items():
            assert b in known, b
            (obj.vertex_groups.get(b) or obj.vertex_groups.new(name=b)).add([i], w, "REPLACE")
    obj.parent = arm
    obj.modifiers.new("Armature", "ARMATURE").object = arm
    return obj


# ---------- animation ----------
# Rotations are degrees around the character's own axes, whatever the bone direction:
# +X leans forward (and swings a hanging limb back), +Y rolls to its left, +Z turns to its left.

STANCE = {
    "hips": (4, 0, -14), "spine": (5, 0, 4), "chest": (3, 0, 4), "head": (-10, 0, 8),
    "upper_arm.L": (-32, -8, 0), "forearm.L": (-42, 0, -12), "hand.L": (-8, 0, 0),
    "upper_arm.R": (18, 12, 0), "forearm.R": (-55, 0, 18),
    "thigh.L": (-16, -6, 0), "shin.L": (20, 0, 0), "foot.L": (-8, 0, 14),
    "thigh.R": (14, 8, 0), "shin.R": (12, 0, 0), "foot.R": (-30, 0, 14),
}


def pose(arm, t, changes, base=STANCE, hips=(0, 0, 0)):
    frame = 1 + t * FPS
    angles = {**base, **changes}
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        x, y, z = (math.radians(a) for a in angles.get(pb.name, (0, 0, 0)))
        q = Quaternion((0, 0, 1), z) @ Quaternion((0, 1, 0), y) @ Quaternion((1, 0, 0), x)
        rest = pb.bone.matrix_local.to_quaternion()
        local = rest.inverted() @ q @ rest
        if local.dot(pb.rotation_quaternion) < 0:
            local.negate()
        pb.rotation_quaternion = local
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        if pb.name == "hips":
            pb.location = rest.inverted() @ Vector(hips)
            pb.keyframe_insert("location", frame=frame)


def flow(phase, amp=1.0, lift=0.0):
    """Tail and scarf ripple: each link follows the previous one."""
    out = {}
    for i in range(5):
        out[f"tail{i + 1}"] = (lift * 0.4, 0, 9 * amp * math.sin(phase - i * 0.7))
    for name, o in (("scarfA", 0.0), ("scarfB", 1.1)):
        for i in range(3):
            out[f"{name}{i + 1}"] = (lift + 9 * amp * math.sin(phase + o - i * 0.9), 0,
                                     5 * amp * math.sin(phase * 1.0 + o - i))
    return out


def clip(arm, name, keys):
    for pb in arm.pose.bones:
        pb.rotation_quaternion, pb.location = (1, 0, 0, 0), (0, 0, 0)
    arm.animation_data_create()
    act = bpy.data.actions.new(name)
    arm.animation_data.action = act
    for t, changes, hips in keys:
        pose(arm, t, changes, hips=hips)
    arm.animation_data.action = None
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, 1, act)
    track.mute = True
    return act


def build_animations(arm):
    tau = 2 * math.pi
    keys = []
    for i in range(9):  # idle: breathing, tail sway, one ear flick
        p = tau * i / 8
        b = math.sin(p)
        keys.append((i * 0.25, {
            **flow(p), "chest": (3 - 2.5 * b, 0, 4), "head": (-10 + 2 * b, 1.5 * math.sin(p - 0.8), 8),
            "upper_arm.L": (-32 + 3 * b, -8, 0), "upper_arm.R": (18 - 3 * b, 12, 0),
            "ear.R": (0, 14 if i == 5 else 0, 0)}, (0, 0, -0.005 + 0.005 * b)))
    clip(arm, "idle-loop", keys)

    keys = []
    for i in range(9):  # run
        p = tau * i / 8
        s, c = math.sin(p), math.cos(p)
        keys.append((i * 0.07, {
            **flow(p * 1, 0.8, lift=16), "hips": (12, 0, 8 * s), "spine": (8, 0, -5 * s), "chest": (4, 0, -8 * s),
            "head": (-20, 0, 4 * s),
            "thigh.L": (-48 * s - 6, 0, 0), "shin.L": (32 + 34 * c, 0, 0), "foot.L": (-6, 0, 0),
            "thigh.R": (48 * s - 6, 0, 0), "shin.R": (32 - 34 * c, 0, 0), "foot.R": (-6, 0, 0),
            "upper_arm.L": (28 * s - 5, -10, 0), "forearm.L": (-60, 0, 0), "hand.L": (0, 0, 0),
            "upper_arm.R": (-48 * s, 10, 0), "forearm.R": (-70, 0, 0)}, (0, 0, 0.015 + 0.035 * abs(c))))
    clip(arm, "run-loop", keys)

    wind = {"hips": (-2, 0, 14), "spine": (-8, 0, 16), "chest": (-8, 0, 18), "head": (4, 0, -26),
            "upper_arm.L": (-150, -14, 0), "forearm.L": (-50, 0, 0), "hand.L": (10, 0, 0),
            "upper_arm.R": (-40, 14, 0), "forearm.R": (-50, 0, 30)}
    hit = {"hips": (16, 0, -30), "spine": (16, 0, -14), "chest": (12, 0, -16), "head": (-26, 0, 34),
           "upper_arm.L": (-52, 0, -22), "forearm.L": (-6, 0, -14), "hand.L": (34, 0, 0),
           "upper_arm.R": (48, 24, 0), "forearm.R": (-30, 0, 0),
           "thigh.L": (-44, 0, 0), "shin.L": (40, 0, 0), "foot.L": (-4, 0, 14),
           "thigh.R": (26, 6, 0), "shin.R": (10, 0, 0), "foot.R": (-36, 0, 14)}
    follow = {**hit, "upper_arm.L": (-38, 0, -44), "hand.L": (40, 0, 0), "chest": (15, 0, -22)}
    clip(arm, "attack", [
        (0.00, flow(0), (0, 0, 0)),
        (0.30, {**wind, **flow(1.2, 1, -10)}, (0, 0.05, 0.0)),
        (0.40, {**wind, **flow(1.6, 1, -14)}, (0, 0.06, 0.0)),
        (0.50, {**hit, **flow(2.4, 1.6, 26)}, (0, -0.13, -0.035)),  # impact
        (0.68, {**follow, **flow(3.6, 1.4, 10)}, (0, -0.14, -0.04)),
        (1.10, flow(tau), (0, 0, 0))])

    clip(arm, "hit", [
        (0.00, flow(0), (0, 0, 0)),
        (0.10, {**flow(1, 1.6, -20), "hips": (-8, 0, -20), "spine": (-14, 0, -8), "chest": (-14, 0, -6),
                "head": (16, 8, 0), "ear.L": (0, 30, 0), "ear.R": (0, -30, 0),
                "upper_arm.L": (-6, -50, 0), "forearm.L": (0, 0, 0), "hand.L": (26, 0, 0), "upper_arm.R": (-50, 34, 0)}, (0, 0.10, -0.015)),
        (0.22, {**flow(2, 1.2), "spine": (-6, 0, 0), "head": (4, 4, 4)}, (0, 0.07, -0.01)),
        (0.50, flow(tau), (0, 0, 0))])

    knees = {"thigh.L": (-70, -6, 0), "shin.L": (110, 0, 0), "foot.L": (-10, 0, 0),
             "thigh.R": (-60, 6, 0), "shin.R": (112, 0, 0), "foot.R": (-10, 0, 0)}
    lying = {"hips": (88, 0, 0), "spine": (0, 0, 6), "chest": (-2, 0, 6), "head": (-8, 0, 42),
             "upper_arm.L": (-19, -19, 0), "forearm.L": (-38, 0, -7), "hand.L": (5, -41, 46),
             "upper_arm.R": (-20, 30, 0), "forearm.R": (-30, 0, 0),
             "thigh.L": (4, -8, 0), "shin.L": (6, 0, 0), "foot.L": (40, 0, 0),
             "thigh.R": (-10, 8, 0), "shin.R": (16, 0, 0), "foot.R": (40, 0, 0),
             "ear.L": (0, 22, 0), "ear.R": (0, -22, 0)}
    drop = {f"tail{i + 1}": (a, 0, 8) for i, a in enumerate((-68, -20, -32, -38, -40))}
    drop |= {f"scarf{n}{i + 1}": (a, 0, 0) for n in "AB" for i, a in enumerate((-72, -14, -4))}
    clip(arm, "defeat", [
        (0.00, flow(0), (0, 0, 0)),
        (0.18, {**flow(1, 1.4, -16), "spine": (-16, 0, 0), "chest": (-12, 0, 0), "head": (18, 0, 0)}, (0, 0.05, 0)),
        (0.55, {**knees, **flow(2), "hips": (10, 0, 0), "spine": (14, 0, 0), "chest": (10, 0, 0),
                "head": (22, 0, 0)}, (0, 0.02, -0.15)),
        (0.90, {**lying, **drop}, (0, 0.02, -0.18)),
        (1.00, {**lying, **drop, "head": (-14, 0, 42)}, (0, 0.02, -0.165)),
        (1.15, {**lying, **drop}, (0, 0.02, -0.18))])


# ---------- preview ----------

def render(arm, folder):
    from PIL import Image
    sc = bpy.context.scene
    sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = "CYCLES", 24, True
    sc.render.resolution_x = sc.render.resolution_y = 480
    sc.view_settings.view_transform = "Standard"
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (0.13, 0.14, 0.20, 1)
    for loc, energy, col in (((-2.5, -3, 3.5), 260, (1, .86, .68)), ((3, 2.5, 2.5), 160, (.6, .55, 1))):
        l = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
        l.data.energy, l.data.color, l.data.size, l.location = energy, col, 1.5, loc
        l.rotation_euler = (Vector((0, 0, .8)) - l.location).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(l)
    bpy.ops.mesh.primitive_plane_add(size=30)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = 60
    sc.collection.objects.link(cam)
    sc.camera = cam

    def shot(az, clip_name, t, el=12, dist=4.3):
        a, e = math.radians(az), math.radians(el)
        cam.location = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * dist + Vector((0, 0, .85))
        cam.rotation_euler = (Vector((0, 0, .82)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        for tr in arm.animation_data.nla_tracks:
            tr.mute = tr.name != clip_name
        arm.data.pose_position = "POSE" if clip_name else "REST"
        f = 1 + t * FPS
        sc.frame_set(int(f), subframe=f % 1)
        sc.render.filepath = os.path.join(folder, "_s.png")
        bpy.ops.render.render(write_still=True)
        return Image.open(sc.render.filepath).convert("RGB")

    sheets = {
        "turn": [(0, None, 0), (45, None, 0), (90, None, 0), (180, None, 0), (45, "idle-loop", 0), (215, "idle-loop", 0)],
        "anim": [(150, "attack", 0.4), (150, "attack", 0.5), (60, "defeat", 0.55), (300, "defeat", 1.15),
                 (60, "hit", 0.1), (60, "defeat", 1.15)],
    }
    for name, shots in sheets.items():
        if len(sys.argv) > 3 and name not in sys.argv[3:]:
            continue
        ims = [shot(*s) for s in shots]
        w = ims[0].width
        sheet = Image.new("RGB", (w * 3, w * 2))
        for i, im in enumerate(ims):
            sheet.paste(im, (i % 3 * w, i // 3 * w))
        sheet.save(os.path.join(folder, name + ".png"))


def main():
    out = os.path.abspath(sys.argv[1])
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    arm = build_armature()
    obj = build_mesh(arm, os.path.join(bpy.app.tempdir, "miso_palette.png"))
    build_animations(arm)
    bpy.ops.export_scene.gltf(filepath=out, export_animation_mode="NLA_TRACKS", export_yup=True)
    print("triangles:", sum(len(p.vertices) - 2 for p in obj.data.polygons))
    if len(sys.argv) > 2:
        render(arm, sys.argv[2])


if __name__ == "__main__":
    main()
