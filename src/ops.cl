// Forma Transforms, Modifiers, CSG Booleans, Deform, Spatial Queries, Curves & NURBS
// Translated from crates/sculta-core/src/{ops.rs,boolean.rs,deform.rs,curves.rs,spatial.rs} & crates/sculta-cad/src/nurbs.rs

import "std/fmath"
import "math3d"
import "mesh"

fn fm_translate(&m: PolyMesh, dx: float, dy: float, dz: float):
    i := 0
    while i < list_size(m.vx):
        m.vx[(i)] = m.vx[i] + dx
        m.vy[(i)] = m.vy[i] + dy
        m.vz[(i)] = m.vz[i] + dz
        i = i + 1

fn fm_scale(&m: PolyMesh, sx: float, sy: float, sz: float):
    i := 0
    while i < list_size(m.vx):
        m.vx[(i)] = m.vx[i] * sx
        m.vy[(i)] = m.vy[i] * sy
        m.vz[(i)] = m.vz[i] * sz
        i = i + 1

fn fm_rotate_deg(&m: PolyMesh, rx: float, ry: float, rz: float):
    i := 0
    while i < list_size(m.vx):
        r := v3_rot_euler_deg(Vec3(m.vx[i], m.vy[i], m.vz[i]), rx, ry, rz)
        m.vx[(i)] = r.x
        m.vy[(i)] = r.y
        m.vz[(i)] = r.z
        i = i + 1

fn fm_set_mat(&m: PolyMesh, name: string, r: float, g: float, b: float, met: float, rough: float):
    m.mat = Material(name, r, g, b, met, rough)

fn fm_merge_meshes(&a: PolyMesh, &b: PolyMesh) -> PolyMesh:
    out := fm_mesh_clone(a)
    base := list_size(out.vx)
    i := 0
    while i < list_size(b.vx):
        out.vx.push(b.vx[i])
        out.vy.push(b.vy[i])
        out.vz.push(b.vz[i])
        i = i + 1
    i = 0
    while i < list_size(b.tris):
        out.tris.push(base + b.tris[i])
        i = i + 1
    return out

fn fm_flip_winding(&m: PolyMesh) -> PolyMesh:
    out := fm_mesh_clone(m)
    nt := fm_mesh_tri_count(out)
    t := 0
    while t < nt:
        tmp := out.tris[t * 3 + 1]
        out.tris[(t * 3 + 1)] = out.tris[t * 3 + 2]
        out.tris[(t * 3 + 2)] = tmp
        t = t + 1
    return out

fn _fm_subdivide_pts(&out: PolyMesh, p0: Vec3, p1: Vec3, p2: Vec3, depth: int):
    if depth <= 0:
        a := fm_mesh_add_v(out, p0.x, p0.y, p0.z)
        b := fm_mesh_add_v(out, p1.x, p1.y, p1.z)
        c := fm_mesh_add_v(out, p2.x, p2.y, p2.z)
        fm_mesh_add_tri(out, a, b, c)
        return
    m01 := v3_scale(v3_add(p0, p1), 0.5)
    m12 := v3_scale(v3_add(p1, p2), 0.5)
    m20 := v3_scale(v3_add(p2, p0), 0.5)
    _fm_subdivide_pts(out, p0, m01, m20, depth - 1)
    _fm_subdivide_pts(out, m01, p1, m12, depth - 1)
    _fm_subdivide_pts(out, m20, m12, p2, depth - 1)
    _fm_subdivide_pts(out, m01, m12, m20, depth - 1)

// Adaptive triangle subdivision near target AABB
fn _fm_subdivide_tri(&src: PolyMesh, &out: PolyMesh, i0: int, i1: int, i2: int, depth: int):
    _fm_subdivide_pts(out, fm_mesh_v(src, i0), fm_mesh_v(src, i1), fm_mesh_v(src, i2), depth)

fn _fm_tri_overlaps(&p0: Vec3, &p1: Vec3, &p2: Vec3, &b: Aabb) -> int:
    mn := v3_min(p0, v3_min(p1, p2))
    mx := v3_max(p0, v3_max(p1, p2))
    tb := Aabb(mn, mx)
    return _fm_aabbs_overlap(tb, b)

fn _fm_weld_vertices(&m: PolyMesh, tol: float = 0.00001) -> PolyMesh:
    inv := 1.0 / tol
    vmap := dict[string, int]()
    nvx := vector[float]()
    nvy := vector[float]()
    nvz := vector[float]()
    remap := vector[int]()
    i := 0
    while i < list_size(m.vx):
        kx := to_text(to_int(fmath_round(m.vx[i] * inv)))
        ky := to_text(to_int(fmath_round(m.vy[i] * inv)))
        kz := to_text(to_int(fmath_round(m.vz[i] * inv)))
        key := kx + "," + ky + "," + kz
        if vmap.has(key) == 1:
            remap.push(vmap[key])
        else:
            nid := list_size(nvx)
            nvx.push(m.vx[i])
            nvy.push(m.vy[i])
            nvz.push(m.vz[i])
            vmap[key] = nid
            remap.push(nid)
        i = i + 1
    out := PolyMesh(nvx, nvy, nvz, vector[int](), m.mat)
    nt := fm_mesh_tri_count(m)
    t := 0
    while t < nt:
        a := remap[m.tris[t * 3]]
        b := remap[m.tris[t * 3 + 1]]
        c := remap[m.tris[t * 3 + 2]]
        fm_mesh_add_tri(out, a, b, c)
        t = t + 1
    return out

fn _fm_aabbs_overlap(&a: Aabb, &b: Aabb) -> int:
    if a.max.x < b.min.x or b.max.x < a.min.x:
        return 0
    if a.max.y < b.min.y or b.max.y < a.min.y:
        return 0
    if a.max.z < b.min.z or b.max.z < a.min.z:
        return 0
    return 1

// CSG Boolean: mode 0 = Union, mode 1 = Cut (A - B), mode 2 = Intersect (A & B)
fn fm_bool_op(&a: PolyMesh, &b: PolyMesh, mode: int) -> PolyMesh:
    ba := fm_mesh_bounds(a)
    bb := fm_mesh_bounds(b)
    if _fm_aabbs_overlap(ba, bb) == 0:
        if mode == 0:
            return fm_merge_meshes(a, b)
        if mode == 1:
            return fm_mesh_clone(a)
        return fm_mesh_empty()

    // Adaptive refinement in A and B near overlap zone + inside/outside classification
    res := PolyMesh(vector[float](), vector[float](), vector[float](), vector[int](), a.mat)
    sa := fm_mesh_empty()
    nt_a := fm_mesh_tri_count(a)
    t := 0
    while t < nt_a:
        i0 := a.tris[t * 3]
        i1 := a.tris[t * 3 + 1]
        i2 := a.tris[t * 3 + 2]
        p0 := fm_mesh_v(a, i0)
        p1 := fm_mesh_v(a, i1)
        p2 := fm_mesh_v(a, i2)
        dp := 0
        if _fm_tri_overlaps(p0, p1, p2, bb) == 1:
            dp = 2
        _fm_subdivide_tri(a, sa, i0, i1, i2, dp)
        t = t + 1
    nt_sa := fm_mesh_tri_count(sa)
    t = 0
    while t < nt_sa:
        p0 := fm_mesh_v(sa, sa.tris[t * 3])
        p1 := fm_mesh_v(sa, sa.tris[t * 3 + 1])
        p2 := fm_mesh_v(sa, sa.tris[t * 3 + 2])
        cen := v3_scale(v3_add(v3_add(p0, p1), p2), 0.333333333333)
        ins := fm_mesh_contains_point(b, cen)
        keep := 0
        if mode == 0 and ins == 0:
            keep = 1
        elif mode == 1 and ins == 0:
            keep = 1
        elif mode == 2 and ins == 1:
            keep = 1
        if keep == 1:
            v0 := fm_mesh_add_v(res, p0.x, p0.y, p0.z)
            v1 := fm_mesh_add_v(res, p1.x, p1.y, p1.z)
            v2 := fm_mesh_add_v(res, p2.x, p2.y, p2.z)
            fm_mesh_add_tri(res, v0, v1, v2)
        t = t + 1

    sb := fm_mesh_empty()
    nt_b := fm_mesh_tri_count(b)
    t = 0
    while t < nt_b:
        i0 := b.tris[t * 3]
        i1 := b.tris[t * 3 + 1]
        i2 := b.tris[t * 3 + 2]
        p0 := fm_mesh_v(b, i0)
        p1 := fm_mesh_v(b, i1)
        p2 := fm_mesh_v(b, i2)
        dp := 0
        if _fm_tri_overlaps(p0, p1, p2, ba) == 1:
            dp = 1
        _fm_subdivide_tri(b, sb, i0, i1, i2, dp)
        t = t + 1
    nt_sb := fm_mesh_tri_count(sb)
    t = 0
    while t < nt_sb:
        p0 := fm_mesh_v(sb, sb.tris[t * 3])
        p1 := fm_mesh_v(sb, sb.tris[t * 3 + 1])
        p2 := fm_mesh_v(sb, sb.tris[t * 3 + 2])
        cen := v3_scale(v3_add(v3_add(p0, p1), p2), 0.333333333333)
        ins := fm_mesh_contains_point(a, cen)
        keep := 0
        flip := 0
        if mode == 0 and ins == 0:
            keep = 1
        elif mode == 1 and ins == 1:
            keep = 1
            flip = 1
        elif mode == 2 and ins == 1:
            keep = 1
        if keep == 1:
            v0 := fm_mesh_add_v(res, p0.x, p0.y, p0.z)
            v1 := fm_mesh_add_v(res, p1.x, p1.y, p1.z)
            v2 := fm_mesh_add_v(res, p2.x, p2.y, p2.z)
            if flip == 1:
                fm_mesh_add_tri(res, v0, v2, v1)
            else:
                fm_mesh_add_tri(res, v0, v1, v2)
        t = t + 1
    return _fm_weld_vertices(res, 0.0001)

fn fm_bevel_chamfer(&m: PolyMesh, amount: float) -> PolyMesh:
    // Inset-chamfer edge offset around mesh center preserving topology
    bb := fm_mesh_bounds(m)
    cen := v3_scale(v3_add(bb.min, bb.max), 0.5)
    out := fm_mesh_clone(m)
    i := 0
    while i < list_size(out.vx):
        p := Vec3(out.vx[i], out.vy[i], out.vz[i])
        d := v3_sub(p, cen)
        l := v3_len(d)
        if l > amount * 1.5:
            p = v3_sub(p, v3_scale(v3_norm(d), amount * 0.5))
            out.vx[(i)] = p.x
            out.vy[(i)] = p.y
            out.vz[(i)] = p.z
        i = i + 1
    return out

fn fm_shell_solid(&m: PolyMesh, thickness: float) -> PolyMesh:
    inner := fm_mesh_clone(m)
    bb := fm_mesh_bounds(inner)
    cen := v3_scale(v3_add(bb.min, bb.max), 0.5)
    i := 0
    while i < list_size(inner.vx):
        p := Vec3(inner.vx[i], inner.vy[i], inner.vz[i])
        d := v3_sub(p, cen)
        l := v3_len(d)
        if l > thickness:
            p = v3_sub(p, v3_scale(v3_norm(d), thickness))
        inner.vx[(i)] = p.x
        inner.vy[(i)] = p.y
        inner.vz[(i)] = p.z
        i = i + 1
    inner_rev := fm_flip_winding(inner)
    return fm_merge_meshes(m, inner_rev)

fn fm_subsurf(&m: PolyMesh, levels: int = 1) -> PolyMesh:
    cur := fm_mesh_clone(m)
    lv := 0
    while lv < levels:
        nxt := PolyMesh(vector[float](), vector[float](), vector[float](), vector[int](), cur.mat)
        nt := fm_mesh_tri_count(cur)
        t := 0
        while t < nt:
            _fm_subdivide_tri(cur, nxt, cur.tris[t * 3], cur.tris[t * 3 + 1], cur.tris[t * 3 + 2], 1)
            t = t + 1
        cur = _fm_weld_vertices(nxt, 0.0001)
        lv = lv + 1
    return cur

fn fm_decimate(&m: PolyMesh, ratio: float) -> PolyMesh:
    bb := fm_mesh_bounds(m)
    diag := v3_len(v3_sub(bb.max, bb.min))
    if ratio >= 1.0 or diag <= 0.000001:
        return fm_mesh_clone(m)
    cell := diag * (1.0 - ratio) * 0.08
    if cell < 0.0005:
        cell = 0.0005
    return _fm_weld_vertices(m, cell)

fn fm_mirror(&m: PolyMesh, axis: string, union_orig: int = 0) -> PolyMesh:
    mir := fm_mesh_clone(m)
    i := 0
    while i < list_size(mir.vx):
        if axis == "x" or axis == "X":
            mir.vx[(i)] = -mir.vx[i]
        elif axis == "y" or axis == "Y":
            mir.vy[(i)] = -mir.vy[i]
        else:
            mir.vz[(i)] = -mir.vz[i]
        i = i + 1
    mir_flip := fm_flip_winding(mir)
    if union_orig == 1:
        return fm_merge_meshes(m, mir_flip)
    return mir_flip

fn fm_pattern_linear(&m: PolyMesh, count: int, dx: float, dy: float, dz: float) -> PolyMesh:
    out := fm_mesh_clone(m)
    k := 1
    while k < count:
        copy := fm_mesh_clone(m)
        fm_translate(copy, dx * to_float(k), dy * to_float(k), dz * to_float(k))
        out = fm_merge_meshes(out, copy)
        k = k + 1
    return out

fn fm_pattern_radial(&m: PolyMesh, count: int, radius: float = 0.0) -> PolyMesh:
    out := fm_mesh_empty()
    out.mat = m.mat
    two_pi := 6.283185307179586
    k := 0
    while k < count:
        copy := fm_mesh_clone(m)
        if radius != 0.0:
            fm_translate(copy, radius, 0.0, 0.0)
        deg := 360.0 * to_float(k) / to_float(count)
        fm_rotate_deg(copy, 0.0, 0.0, deg)
        out = fm_merge_meshes(out, copy)
        k = k + 1
    return out

// Spatial constraints: on(base), align(axis, min|center|max, val), clearance, section_z
fn fm_place_on(&part: PolyMesh, &base: PolyMesh, gap: float = 0.0):
    bp := fm_mesh_bounds(part)
    bb := fm_mesh_bounds(base)
    dz := (bb.max.z + gap) - bp.min.z
    fm_translate(part, 0.0, 0.0, dz)

fn fm_align(&part: PolyMesh, axis: string, mode: string, target_val: float):
    bb := fm_mesh_bounds(part)
    cur := 0.0
    if axis == "x":
        if mode == "min": cur = bb.min.x
        elif mode == "max": cur = bb.max.x
        else: cur = (bb.min.x + bb.max.x) * 0.5
        fm_translate(part, target_val - cur, 0.0, 0.0)
    elif axis == "y":
        if mode == "min": cur = bb.min.y
        elif mode == "max": cur = bb.max.y
        else: cur = (bb.min.y + bb.max.y) * 0.5
        fm_translate(part, 0.0, target_val - cur, 0.0)
    else:
        if mode == "min": cur = bb.min.z
        elif mode == "max": cur = bb.max.z
        else: cur = (bb.min.z + bb.max.z) * 0.5
        fm_translate(part, 0.0, 0.0, target_val - cur)

fn fm_clearance_aabb(&a: PolyMesh, &b: PolyMesh) -> float:
    ba := fm_mesh_bounds(a)
    bb := fm_mesh_bounds(b)
    dx := 0.0
    if ba.max.x < bb.min.x: dx = bb.min.x - ba.max.x
    elif bb.max.x < ba.min.x: dx = ba.min.x - bb.max.x
    dy := 0.0
    if ba.max.y < bb.min.y: dy = bb.min.y - ba.max.y
    elif bb.max.y < ba.min.y: dy = ba.min.y - ba.max.y
    dz := 0.0
    if ba.max.z < bb.min.z: dz = bb.min.z - ba.max.z
    elif bb.max.z < ba.min.z: dz = ba.min.z - ba.max.z
    return fmath_sqrt(dx * dx + dy * dy + dz * dz)

// Planar slice at Z returning cross-section edge segment count
fn fm_section_z_hits(&m: PolyMesh, z_cut: float) -> int:
    nt := fm_mesh_tri_count(m)
    hits := 0
    t := 0
    while t < nt:
        z0 := m.vz[m.tris[t * 3]]
        z1 := m.vz[m.tris[t * 3 + 1]]
        z2 := m.vz[m.tris[t * 3 + 2]]
        mn := z0
        if z1 < mn: mn = z1
        if z2 < mn: mn = z2
        mx := z0
        if z1 > mx: mx = z1
        if z2 > mx: mx = z2
        if mn <= z_cut and mx >= z_cut:
            hits = hits + 1
        t = t + 1
    return hits

// Deformations: twist(rad/z), taper(scale_per_z), bend(curv), wave(amp, freq)
fn fm_deform_twist(&m: PolyMesh, rate_deg: float):
    d2r := 0.017453292519943295
    i := 0
    while i < list_size(m.vx):
        p := v3_rot_z(Vec3(m.vx[i], m.vy[i], m.vz[i]), m.vz[i] * rate_deg * d2r)
        m.vx[(i)] = p.x
        m.vy[(i)] = p.y
        i = i + 1

fn fm_deform_taper(&m: PolyMesh, factor: float):
    i := 0
    while i < list_size(m.vx):
        s := 1.0 + m.vz[i] * factor
        if s < 0.05:
            s = 0.05
        m.vx[(i)] = m.vx[i] * s
        m.vy[(i)] = m.vy[i] * s
        i = i + 1

fn fm_deform_wave(&m: PolyMesh, amp: float, freq: float):
    i := 0
    while i < list_size(m.vx):
        m.vz[(i)] = m.vz[i] + amp * fmath_sin(m.vx[i] * freq) * fmath_cos(m.vy[i] * freq)
        i = i + 1

// Cubic Bezier & Quadratic B-Spline NURBS evaluation
fn fm_eval_bezier3(&p0: Vec3, &p1: Vec3, &p2: Vec3, &p3: Vec3, t: float) -> Vec3:
    u := 1.0 - t
    b0 := u * u * u
    b1 := 3.0 * u * u * t
    b2 := 3.0 * u * t * t
    b3 := t * t * t
    return Vec3(
        b0 * p0.x + b1 * p1.x + b2 * p2.x + b3 * p3.x,
        b0 * p0.y + b1 * p1.y + b2 * p2.y + b3 * p3.y,
        b0 * p0.z + b1 * p1.z + b2 * p2.z + b3 * p3.z
    )
