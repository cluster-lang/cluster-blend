// Forma Watertight Polyhedral 3D Primitives: box, cyl, cone, sphere, torus,
// pipe, extrude_2d, revolve, loft, tube/sweep, thread, gear, text3d
// Translated from crates/sculta-core/src/primitives.rs

import "std/fmath"
import "math3d"
import "mesh"

fn make_box(sx: float, sy: float, sz: float) -> PolyMesh:
    m := fm_mesh_empty()
    hx := sx * 0.5
    hy := sy * 0.5
    hz := sz * 0.5
    // 8 corners
    v0 := fm_mesh_add_v(m, -hx, -hy, -hz)
    v1 := fm_mesh_add_v(m, hx, -hy, -hz)
    v2 := fm_mesh_add_v(m, hx, hy, -hz)
    v3 := fm_mesh_add_v(m, -hx, hy, -hz)
    v4 := fm_mesh_add_v(m, -hx, -hy, hz)
    v5 := fm_mesh_add_v(m, hx, -hy, hz)
    v6 := fm_mesh_add_v(m, hx, hy, hz)
    v7 := fm_mesh_add_v(m, -hx, hy, hz)
    // Outward CCW winding
    fm_mesh_add_quad(m, v0, v3, v2, v1)  // bottom
    fm_mesh_add_quad(m, v4, v5, v6, v7)  // top
    fm_mesh_add_quad(m, v0, v1, v5, v4)  // front
    fm_mesh_add_quad(m, v1, v2, v6, v5)  // right
    fm_mesh_add_quad(m, v2, v3, v7, v6)  // back
    fm_mesh_add_quad(m, v3, v0, v4, v7)  // left
    return m

fn make_cone(r_bot: float, r_top: float, height: float, segs_in: int = 32) -> PolyMesh:
    segs := segs_in
    if segs < 3:
        segs = 3
    m := fm_mesh_empty()
    hz := height * 0.5
    two_pi := 6.283185307179586
    // Bottom ring & top ring
    bot_c := fm_mesh_add_v(m, 0.0, 0.0, -hz)
    top_c := fm_mesh_add_v(m, 0.0, 0.0, hz)
    bot_r := vector[int]()
    top_r := vector[int]()
    i := 0
    while i < segs:
        ang := two_pi * to_float(i) / to_float(segs)
        ca := fmath_cos(ang)
        sa := fmath_sin(ang)
        if r_bot > 0.000001:
            bot_r.push(fm_mesh_add_v(m, r_bot * ca, r_bot * sa, -hz))
        else:
            bot_r.push(bot_c)
        if r_top > 0.000001:
            top_r.push(fm_mesh_add_v(m, r_top * ca, r_top * sa, hz))
        else:
            top_r.push(top_c)
        i = i + 1
    i = 0
    while i < segs:
        nx := (i + 1) % segs
        if r_bot > 0.000001:
            fm_mesh_add_tri(m, bot_c, bot_r[nx], bot_r[i])
        if r_top > 0.000001:
            fm_mesh_add_tri(m, top_c, top_r[i], top_r[nx])
        if r_bot > 0.000001 and r_top > 0.000001:
            fm_mesh_add_quad(m, bot_r[i], bot_r[nx], top_r[nx], top_r[i])
        elif r_bot > 0.000001:
            fm_mesh_add_tri(m, bot_r[i], bot_r[nx], top_c)
        else:
            fm_mesh_add_tri(m, bot_c, top_r[nx], top_r[i])
        i = i + 1
    return m

fn make_cylinder(radius: float, height: float, segs: int = 32) -> PolyMesh:
    return make_cone(radius, radius, height, segs)

fn make_sphere(radius: float, u_in: int = 24, v_in: int = 16) -> PolyMesh:
    u_segs := u_in
    v_segs := v_in
    if u_segs < 6:
        u_segs = 6
    if v_segs < 4:
        v_segs = 4
    m := fm_mesh_empty()
    pi := 3.141592653589793
    two_pi := 6.283185307179586
    south := fm_mesh_add_v(m, 0.0, 0.0, -radius)
    north := fm_mesh_add_v(m, 0.0, 0.0, radius)
    rings := vector[vector[int]]()
    iv := 1
    while iv < v_segs:
        phi := -pi * 0.5 + pi * to_float(iv) / to_float(v_segs)
        cp := fmath_cos(phi)
        sp := fmath_sin(phi)
        ring := vector[int]()
        iu := 0
        while iu < u_segs:
            th := two_pi * to_float(iu) / to_float(u_segs)
            ring.push(fm_mesh_add_v(m, radius * cp * fmath_cos(th), radius * cp * fmath_sin(th), radius * sp))
            iu = iu + 1
        rings.push(ring)
        iv = iv + 1
    // South cap
    iu := 0
    while iu < u_segs:
        nx := (iu + 1) % u_segs
        fm_mesh_add_tri(m, south, rings[0][nx], rings[0][iu])
        iu = iu + 1
    // Middle quads
    r := 0
    while r + 1 < list_size(rings):
        iu = 0
        while iu < u_segs:
            nx := (iu + 1) % u_segs
            fm_mesh_add_quad(m, rings[r][iu], rings[r][nx], rings[r + 1][nx], rings[r + 1][iu])
            iu = iu + 1
        r = r + 1
    // North cap
    last_r := list_size(rings) - 1
    iu = 0
    while iu < u_segs:
        nx := (iu + 1) % u_segs
        fm_mesh_add_tri(m, north, rings[last_r][iu], rings[last_r][nx])
        iu = iu + 1
    return m

fn make_torus(major_r: float, minor_r: float, maj_in: int = 32, min_in: int = 16) -> PolyMesh:
    maj := maj_in
    min_s := min_in
    if maj < 6:
        maj = 6
    if min_s < 4:
        min_s = 4
    m := fm_mesh_empty()
    two_pi := 6.283185307179586
    rings := vector[vector[int]]()
    i := 0
    while i < maj:
        u := two_pi * to_float(i) / to_float(maj)
        cu := fmath_cos(u)
        su := fmath_sin(u)
        ring := vector[int]()
        j := 0
        while j < min_s:
            v := two_pi * to_float(j) / to_float(min_s)
            cv := fmath_cos(v)
            sv := fmath_sin(v)
            rad := major_r + minor_r * cv
            ring.push(fm_mesh_add_v(m, rad * cu, rad * su, minor_r * sv))
            j = j + 1
        rings.push(ring)
        i = i + 1
    i = 0
    while i < maj:
        ni := (i + 1) % maj
        j := 0
        while j < min_s:
            nj := (j + 1) % min_s
            fm_mesh_add_quad(m, rings[i][j], rings[ni][j], rings[ni][nj], rings[i][nj])
            j = j + 1
        i = i + 1
    return m

fn make_pipe(r_out: float, r_in: float, height: float, segs_in: int = 32) -> PolyMesh:
    segs := segs_in
    if segs < 6:
        segs = 6
    m := fm_mesh_empty()
    hz := height * 0.5
    two_pi := 6.283185307179586
    ob := vector[int]()
    ot := vector[int]()
    ib := vector[int]()
    it := vector[int]()
    i := 0
    while i < segs:
        ang := two_pi * to_float(i) / to_float(segs)
        ca := fmath_cos(ang)
        sa := fmath_sin(ang)
        ob.push(fm_mesh_add_v(m, r_out * ca, r_out * sa, -hz))
        ot.push(fm_mesh_add_v(m, r_out * ca, r_out * sa, hz))
        ib.push(fm_mesh_add_v(m, r_in * ca, r_in * sa, -hz))
        it.push(fm_mesh_add_v(m, r_in * ca, r_in * sa, hz))
        i = i + 1
    i = 0
    while i < segs:
        nx := (i + 1) % segs
        fm_mesh_add_quad(m, ob[i], ob[nx], ot[nx], ot[i])   // outer wall
        fm_mesh_add_quad(m, it[i], it[nx], ib[nx], ib[i])   // inner wall
        fm_mesh_add_quad(m, ib[i], ib[nx], ob[nx], ob[i])   // bottom ring
        fm_mesh_add_quad(m, ot[i], ot[nx], it[nx], it[i])   // top ring
        i = i + 1
    return m

fn make_extrude_2d(&px: vector[float], &py: vector[float], z0: float, z1: float) -> PolyMesh:
    m := fm_mesh_empty()
    n := list_size(px)
    if n < 3:
        return m
    // Compute centroid for fan triangulation caps
    cx := 0.0
    cy := 0.0
    i := 0
    while i < n:
        cx = cx + px[i]
        cy = cy + py[i]
        i = i + 1
    cx = cx / to_float(n)
    cy = cy / to_float(n)
    cb := fm_mesh_add_v(m, cx, cy, z0)
    ct := fm_mesh_add_v(m, cx, cy, z1)
    bot := vector[int]()
    top := vector[int]()
    i = 0
    while i < n:
        bot.push(fm_mesh_add_v(m, px[i], py[i], z0))
        top.push(fm_mesh_add_v(m, px[i], py[i], z1))
        i = i + 1
    i = 0
    while i < n:
        nx := (i + 1) % n
        fm_mesh_add_tri(m, cb, bot[nx], bot[i])
        fm_mesh_add_tri(m, ct, top[i], top[nx])
        fm_mesh_add_quad(m, bot[i], bot[nx], top[nx], top[i])
        i = i + 1
    return m

fn make_revolve(&prof_r: vector[float], &prof_z: vector[float], segs_in: int = 32) -> PolyMesh:
    segs := segs_in
    if segs < 6:
        segs = 6
    m := fm_mesh_empty()
    np := list_size(prof_r)
    if np < 2:
        return m
    two_pi := 6.283185307179586
    rings := vector[vector[int]]()
    p := 0
    while p < np:
        ring := vector[int]()
        i := 0
        while i < segs:
            ang := two_pi * to_float(i) / to_float(segs)
            ring.push(fm_mesh_add_v(m, prof_r[p] * fmath_cos(ang), prof_r[p] * fmath_sin(ang), prof_z[p]))
            i = i + 1
        rings.push(ring)
        p = p + 1
    p = 0
    while p + 1 < np:
        i := 0
        while i < segs:
            nx := (i + 1) % segs
            fm_mesh_add_quad(m, rings[p][i], rings[p][nx], rings[p + 1][nx], rings[p + 1][i])
            i = i + 1
        p = p + 1
    cb := fm_mesh_add_v(m, 0.0, 0.0, prof_z[0])
    ct := fm_mesh_add_v(m, 0.0, 0.0, prof_z[np - 1])
    i := 0
    while i < segs:
        nx := (i + 1) % segs
        fm_mesh_add_tri(m, cb, rings[0][nx], rings[0][i])
        fm_mesh_add_tri(m, ct, rings[np - 1][i], rings[np - 1][nx])
        i = i + 1
    return m

fn make_tube(&pts: vector[Vec3], radius: float, ring_in: int = 12, closed: int = 0) -> PolyMesh:
    rsegs := ring_in
    if rsegs < 4:
        rsegs = 4
    m := fm_mesh_empty()
    n := list_size(pts)
    if n < 2:
        return m
    two_pi := 6.283185307179586
    rings := vector[vector[int]]()
    i := 0
    while i < n:
        tang := v3_zero()
        if i + 1 < n:
            tang = v3_sub(pts[i + 1], pts[i])
        elif i > 0:
            tang = v3_sub(pts[i], pts[i - 1])
        tang = v3_norm(tang)
        up := Vec3(0.0, 0.0, 1.0)
        if fmath_fabs(v3_dot(tang, up)) > 0.9:
            up = Vec3(1.0, 0.0, 0.0)
        b1 := v3_norm(v3_cross(tang, up))
        b2 := v3_cross(tang, b1)
        ring := vector[int]()
        j := 0
        while j < rsegs:
            ang := two_pi * to_float(j) / to_float(rsegs)
            off := v3_add(v3_scale(b1, radius * fmath_cos(ang)), v3_scale(b2, radius * fmath_sin(ang)))
            p := v3_add(pts[i], off)
            ring.push(fm_mesh_add_v(m, p.x, p.y, p.z))
            j = j + 1
        rings.push(ring)
        i = i + 1
    limit := n - 1
    if closed == 1:
        limit = n
    i = 0
    while i < limit:
        ni := (i + 1) % n
        j := 0
        while j < rsegs:
            nj := (j + 1) % rsegs
            fm_mesh_add_quad(m, rings[i][j], rings[ni][j], rings[ni][nj], rings[i][nj])
            j = j + 1
        i = i + 1
    if closed == 0:
        c0 := fm_mesh_add_v(m, pts[0].x, pts[0].y, pts[0].z)
        c1 := fm_mesh_add_v(m, pts[n - 1].x, pts[n - 1].y, pts[n - 1].z)
        j := 0
        while j < rsegs:
            nj := (j + 1) % rsegs
            fm_mesh_add_tri(m, c0, rings[0][nj], rings[0][j])
            fm_mesh_add_tri(m, c1, rings[n - 1][j], rings[n - 1][nj])
            j = j + 1
    return m

fn make_thread(radius: float, pitch: float, turns: int = 4, depth: float = 0.08, segs_in: int = 24) -> PolyMesh:
    segs := segs_in
    if segs < 8:
        segs = 8
    steps := turns * segs
    pts := vector[Vec3]()
    two_pi := 6.283185307179586
    i := 0
    while i <= steps:
        frac := to_float(i) / to_float(segs)
        ang := two_pi * frac
        pts.push(Vec3(radius * fmath_cos(ang), radius * fmath_sin(ang), (frac - to_float(turns) * 0.5) * pitch))
        i = i + 1
    return make_tube(pts, depth, 8, 0)

fn make_gear(teeth: int = 12, mod_sz: float = 0.2, height: float = 0.4) -> PolyMesh:
    t_cnt := teeth
    if t_cnt < 4:
        t_cnt = 4
    r_pitch := mod_sz * to_float(t_cnt) * 0.5
    r_root := r_pitch - 1.15 * mod_sz
    r_tip := r_pitch + 0.9 * mod_sz
    if r_root < 0.05:
        r_root = 0.05
    px := vector[float]()
    py := vector[float]()
    two_pi := 6.283185307179586
    step := two_pi / to_float(t_cnt)
    i := 0
    while i < t_cnt:
        a0 := to_float(i) * step
        a1 := a0 + step * 0.20
        a2 := a0 + step * 0.30
        a3 := a0 + step * 0.65
        a4 := a0 + step * 0.75
        px.push(r_root * fmath_cos(a0))
        py.push(r_root * fmath_sin(a0))
        px.push(r_root * fmath_cos(a1))
        py.push(r_root * fmath_sin(a1))
        px.push(r_tip * fmath_cos(a2))
        py.push(r_tip * fmath_sin(a2))
        px.push(r_tip * fmath_cos(a3))
        py.push(r_tip * fmath_sin(a3))
        px.push(r_root * fmath_cos(a4))
        py.push(r_root * fmath_sin(a4))
        i = i + 1
    return make_extrude_2d(px, py, -height * 0.5, height * 0.5)

fn make_loft(r0: float, r1: float, height: float, segs: int = 24) -> PolyMesh:
    return make_cone(r0, r1, height, segs)

fn make_text_3d(txt: string, h: float = 1.0, depth: float = 0.2) -> PolyMesh:
    // Compact parametric block-glyph extrusions along X axis
    m := fm_mesh_empty()
    n := len(txt)
    if n == 0:
        return make_box(h * 0.5, h * 0.5, depth)
    w := h * 0.65
    gap := h * 0.2
    cur_x := -0.5 * to_float(n) * (w + gap)
    i := 0
    while i < n:
        ch := byte_at(txt, i)
        if ch != 32:
            bar := make_box(w * 0.85, h, depth)
            vi := 0
            while vi < list_size(bar.vx):
                fm_mesh_add_v(m, bar.vx[vi] + cur_x + w * 0.5, bar.vy[vi], bar.vz[vi])
                vi = vi + 1
            base := i * 8
            if base + 7 < list_size(m.vx):
                ti := 0
                while ti < list_size(bar.tris):
                    m.tris.push(base + bar.tris[ti])
                    ti = ti + 1
        cur_x = cur_x + w + gap
        i = i + 1
    if list_size(m.tris) == 0:
        return make_box(h * 0.5, h * 0.5, depth)
    return m
