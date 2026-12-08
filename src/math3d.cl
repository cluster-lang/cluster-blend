// Forma 3D Math, Units, Bounds, Plane/Ray Intersection, and Formatting Helpers
// Translated from crates/sculta-core/src/{math.rs,units.rs}

import "std/fmath"

model Vec3:
    x: float
    y: float
    z: float

model Aabb:
    min: Vec3
    max: Vec3

fn v3(x: float, y: float, z: float) -> Vec3:
    return Vec3(x, y, z)

fn v3_zero() -> Vec3:
    return Vec3(0.0, 0.0, 0.0)

fn v3_add(&a: Vec3, &b: Vec3) -> Vec3:
    return Vec3(a.x + b.x, a.y + b.y, a.z + b.z)

fn v3_sub(&a: Vec3, &b: Vec3) -> Vec3:
    return Vec3(a.x - b.x, a.y - b.y, a.z - b.z)

fn v3_scale(&a: Vec3, s: float) -> Vec3:
    return Vec3(a.x * s, a.y * s, a.z * s)

fn v3_dot(&a: Vec3, &b: Vec3) -> float:
    return a.x * b.x + a.y * b.y + a.z * b.z

fn v3_cross(&a: Vec3, &b: Vec3) -> Vec3:
    return Vec3(
        a.y * b.z - a.z * b.y,
        a.z * b.x - a.x * b.z,
        a.x * b.y - a.y * b.x
    )

fn v3_len_sq(&a: Vec3) -> float:
    return v3_dot(a, a)

fn v3_len(&a: Vec3) -> float:
    return fmath_sqrt(v3_len_sq(a))

fn v3_norm(&a: Vec3) -> Vec3:
    l := v3_len(a)
    if l <= 0.000000000001:
        return Vec3(0.0, 0.0, 1.0)
    return v3_scale(a, 1.0 / l)

fn v3_lerp(&a: Vec3, &b: Vec3, t: float) -> Vec3:
    return Vec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)

fn v3_rot_x(&p: Vec3, rad: float) -> Vec3:
    s := fmath_sin(rad)
    c := fmath_cos(rad)
    return Vec3(p.x, p.y * c - p.z * s, p.y * s + p.z * c)

fn v3_rot_y(&p: Vec3, rad: float) -> Vec3:
    s := fmath_sin(rad)
    c := fmath_cos(rad)
    return Vec3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c)

fn v3_rot_z(&p: Vec3, rad: float) -> Vec3:
    s := fmath_sin(rad)
    c := fmath_cos(rad)
    return Vec3(p.x * c - p.y * s, p.x * s + p.y * c, p.z)

fn v3_rot_euler_deg(&p: Vec3, rx: float, ry: float, rz: float) -> Vec3:
    d2r := 0.017453292519943295
    v := v3_rot_x(p, rx * d2r)
    v = v3_rot_y(v, ry * d2r)
    return v3_rot_z(v, rz * d2r)

fn v3_min(&a: Vec3, &b: Vec3) -> Vec3:
    x := a.x
    if b.x < x:
        x = b.x
    y := a.y
    if b.y < y:
        y = b.y
    z := a.z
    if b.z < z:
        z = b.z
    return Vec3(x, y, z)

fn v3_max(&a: Vec3, &b: Vec3) -> Vec3:
    x := a.x
    if b.x > x:
        x = b.x
    y := a.y
    if b.y > y:
        y = b.y
    z := a.z
    if b.z > z:
        z = b.z
    return Vec3(x, y, z)

// Unit system ("m", "cm", "mm", "um", "in", "ft") -> scale to metres
fn fm_unit_to_metres(u: string) -> float:
    if u == "mm":
        return 0.001
    if u == "cm":
        return 0.01
    if u == "um":
        return 0.000001
    if u == "in":
        return 0.0254
    if u == "ft":
        return 0.3048
    return 1.0

fn fm_unit_norm(u: string) -> string:
    if u == "mm" or u == "cm" or u == "um" or u == "in" or u == "ft" or u == "m":
        return u
    return "m"

// Ray-triangle Moller-Trumbore intersection: returns t > 0 or -1.0
fn fm_ray_tri_hit(&orig: Vec3, &dir: Vec3, &v0: Vec3, &v1: Vec3, &v2: Vec3) -> float:
    e1 := v3_sub(v1, v0)
    e2 := v3_sub(v2, v0)
    h := v3_cross(dir, e2)
    a := v3_dot(e1, h)
    if a > -0.000000001 and a < 0.000000001:
        return -1.0
    f := 1.0 / a
    s := v3_sub(orig, v0)
    u := f * v3_dot(s, h)
    if u < 0.0 or u > 1.0:
        return -1.0
    q := v3_cross(s, e1)
    v := f * v3_dot(dir, q)
    if v < 0.0 or u + v > 1.0:
        return -1.0
    t := f * v3_dot(e2, q)
    if t > 0.0000001:
        return t
    return -1.0

fn fm_parse_float(s: string, dflt: float = 0.0) -> float:
    n := len(s)
    if n == 0:
        return dflt
    i := 0
    while i < n and (byte_at(s, i) == 32 or byte_at(s, i) == 9):
        i = i + 1
    if i >= n:
        return dflt
    neg := false
    if byte_at(s, i) == 45:
        neg = true
        i = i + 1
    elif byte_at(s, i) == 43:
        i = i + 1
    whole := 0.0
    saw := false
    while i < n and byte_at(s, i) >= 48 and byte_at(s, i) <= 57:
        whole = whole * 10.0 + to_float(byte_at(s, i) - 48)
        saw = true
        i = i + 1
    frac := 0.0
    sc := 0.1
    if i < n and byte_at(s, i) == 46:
        i = i + 1
        while i < n and byte_at(s, i) >= 48 and byte_at(s, i) <= 57:
            frac = frac + to_float(byte_at(s, i) - 48) * sc
            sc = sc * 0.1
            saw = true
            i = i + 1
    if not saw:
        return dflt
    val := whole + frac
    if neg:
        val = -val
    return val

fn fm_fmt(x: float, dec: int = 4) -> string:
    neg := false
    v := x
    if v < 0.0:
        neg = true
        v = -v
    pow10 := 1.0
    d := 0
    while d < dec:
        pow10 = pow10 * 10.0
        d = d + 1
    sc := to_int(fmath_round(v * pow10))
    ipow := to_int(pow10)
    ip := sc / ipow
    fp := sc % ipow
    fs := to_text(fp)
    while len(fs) < dec:
        fs = "0" + fs
    res := to_text(ip) + "." + fs
    if neg and sc > 0:
        res = "-" + res
    return res
