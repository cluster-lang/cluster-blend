// Forma Zero-GPU Software Studio PNG Renderer + Vector Engineering Blueprint SVG (`sculta render` & `sculta draw`)
// Translated from crates/sculta-core/src/{render.rs,export.rs}

import "std/fmath"
import "std/compress"
import "std/fs"
import "math3d"
import "mesh"

fn _png_push_u32_be(&out: vector[int], v: int):
    out.push((v >> 24) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 8) & 255)
    out.push(v & 255)

fn _png_push_chunk(&out: vector[int], t0: int, t1: int, t2: int, t3: int, &data: vector[int]):
    _png_push_u32_be(out, list_size(data))
    chk := vector[int]()
    chk.push(t0)
    chk.push(t1)
    chk.push(t2)
    chk.push(t3)
    i := 0
    while i < list_size(data):
        chk.push(data[i])
        i = i + 1
    i = 0
    while i < list_size(chk):
        out.push(chk[i])
        i = i + 1
    _png_push_u32_be(out, crc32(chk))

fn _fm_proj_view(&p: Vec3, &cen: Vec3, scale: float, w: int, h: int, view: string) -> Vec3:
    q := v3_sub(p, cen)
    rx := 0.0
    ry := 0.0
    rz := 0.0
    if view == "front":
        rx = q.x
        ry = q.z
        rz = -q.y
    elif view == "back":
        rx = -q.x
        ry = q.z
        rz = q.y
    elif view == "top":
        rx = q.x
        ry = q.y
        rz = q.z
    elif view == "right":
        rx = q.y
        ry = q.z
        rz = q.x
    elif view == "left":
        rx = -q.y
        ry = q.z
        rz = -q.x
    else:
        // Isometric 3/4 view (35.26 deg pitch, -45 deg yaw)
        a := v3_rot_z(q, -0.785398163)
        b := v3_rot_x(a, -0.955316618)
        rx = b.x
        ry = b.y
        rz = b.z
    sx := to_float(w) * 0.5 + rx * scale
    sy := to_float(h) * 0.5 - ry * scale
    return Vec3(sx, sy, rz)

fn _fm_edge_fn(ax: float, ay: float, bx: float, by: float, cx: float, cy: float) -> float:
    return (cx - ax) * (by - ay) - (cy - ay) * (bx - ax)

fn _fm_raster_view(&sc: Scene, &fb: vector[int], &zb: vector[float], fw: int, ox: int, oy: int, vw: int, vh: int, view: string, &cen: Vec3, scale: float, all_parts: int):
    light_key := v3_norm(Vec3(0.45, -0.55, 0.70))
    light_fill := v3_norm(Vec3(-0.6, 0.4, 0.35))
    pi := 0
    while pi < list_size(sc.parts):
        if all_parts == 1 or sc.parts[pi].name == sc.last_part or list_size(sc.parts) == 1:
            m := sc.parts[pi].mesh
            nt := fm_mesh_tri_count(m)
            t := 0
            while t < nt:
                w0 := fm_mesh_v(m, m.tris[t * 3])
                w1 := fm_mesh_v(m, m.tris[t * 3 + 1])
                w2 := fm_mesh_v(m, m.tris[t * 3 + 2])
                nrm := v3_norm(v3_cross(v3_sub(w1, w0), v3_sub(w2, w0)))
                dkey := v3_dot(nrm, light_key)
                if dkey < 0.0: dkey = 0.0
                dfill := v3_dot(nrm, light_fill)
                if dfill < 0.0: dfill = 0.0
                shade := 0.24 + 0.62 * dkey + 0.18 * dfill
                if shade > 1.0: shade = 1.0

                cr := to_int(m.mat.r * shade * 255.0)
                cg := to_int(m.mat.g * shade * 255.0)
                cb := to_int(m.mat.b * shade * 255.0)
                if cr > 255: cr = 255
                if cg > 255: cg = 255
                if cb > 255: cb = 255

                p0 := _fm_proj_view(w0, cen, scale, vw, vh, view)
                p1 := _fm_proj_view(w1, cen, scale, vw, vh, view)
                p2 := _fm_proj_view(w2, cen, scale, vw, vh, view)
                area := _fm_edge_fn(p0.x, p0.y, p1.x, p1.y, p2.x, p2.y)
                if fmath_fabs(area) > 0.001:
                    minx := to_int(fmath_floor(p0.x))
                    if to_int(fmath_floor(p1.x)) < minx: minx = to_int(fmath_floor(p1.x))
                    if to_int(fmath_floor(p2.x)) < minx: minx = to_int(fmath_floor(p2.x))
                    maxx := to_int(fmath_ceil(p0.x))
                    if to_int(fmath_ceil(p1.x)) > maxx: maxx = to_int(fmath_ceil(p1.x))
                    if to_int(fmath_ceil(p2.x)) > maxx: maxx = to_int(fmath_ceil(p2.x))
                    miny := to_int(fmath_floor(p0.y))
                    if to_int(fmath_floor(p1.y)) < miny: miny = to_int(fmath_floor(p1.y))
                    if to_int(fmath_floor(p2.y)) < miny: miny = to_int(fmath_floor(p2.y))
                    maxy := to_int(fmath_ceil(p0.y))
                    if to_int(fmath_ceil(p1.y)) > maxy: maxy = to_int(fmath_ceil(p1.y))
                    if to_int(fmath_ceil(p2.y)) > maxy: maxy = to_int(fmath_ceil(p2.y))
                    if minx < 0: minx = 0
                    if miny < 0: miny = 0
                    if maxx >= vw: maxx = vw - 1
                    if maxy >= vh: maxy = vh - 1
                    py := miny
                    while py <= maxy:
                        px := minx
                        while px <= maxx:
                            fx := to_float(px) + 0.5
                            fy := to_float(py) + 0.5
                            w_0 := _fm_edge_fn(p1.x, p1.y, p2.x, p2.y, fx, fy) / area
                            w_1 := _fm_edge_fn(p2.x, p2.y, p0.x, p0.y, fx, fy) / area
                            w_2 := _fm_edge_fn(p0.x, p0.y, p1.x, p1.y, fx, fy) / area
                            if w_0 >= -0.001 and w_1 >= -0.001 and w_2 >= -0.001:
                                z := w_0 * p0.z + w_1 * p1.z + w_2 * p2.z
                                idx := (oy + py) * fw + (ox + px)
                                if z > zb[idx]:
                                    zb[(idx)] = z
                                    fb[(idx * 3)] = cr
                                    fb[(idx * 3 + 1)] = cg
                                    fb[(idx * 3 + 2)] = cb
                            px = px + 1
                        py = py + 1
                t = t + 1
        pi = pi + 1

fn fm_render_png_bytes(&sc: Scene, size_in: int = 256, view: string = "quad", all_parts: int = 1) -> vector[int]:
    sz := size_in
    if sz < 64: sz = 64
    // Compute scene bounding box
    mn := Vec3(0.0, 0.0, 0.0)
    mx := Vec3(0.0, 0.0, 0.0)
    first := 1
    i := 0
    while i < list_size(sc.parts):
        if all_parts == 1 or sc.parts[i].name == sc.last_part or list_size(sc.parts) == 1:
            bb := fm_mesh_bounds(sc.parts[i].mesh)
            if first == 1:
                mn = bb.min
                mx = bb.max
                first = 0
            else:
                mn = v3_min(mn, bb.min)
                mx = v3_max(mx, bb.max)
        i = i + 1
    cen := v3_scale(v3_add(mn, mx), 0.5)
    diag := v3_len(v3_sub(mx, mn))
    if diag < 0.001: diag = 1.0

    // Dark studio gradient background RGB=(24, 28, 36)
    n_px := sz * sz
    fb := vector[int]()
    zb := vector[float]()
    k := 0
    while k < n_px:
        fb.push(24)
        fb.push(28)
        fb.push(36)
        zb.push(-1000000000.0)
        k = k + 1

    if view == "quad":
        half := sz / 2
        v_scale := to_float(half) * 0.65 / diag
        _fm_raster_view(sc, fb, zb, sz, 0, 0, half, half, "front", cen, v_scale, all_parts)
        _fm_raster_view(sc, fb, zb, sz, half, 0, half, half, "top", cen, v_scale, all_parts)
        _fm_raster_view(sc, fb, zb, sz, 0, half, half, half, "right", cen, v_scale, all_parts)
        _fm_raster_view(sc, fb, zb, sz, half, half, half, half, "iso", cen, v_scale, all_parts)
    else:
        v_scale := to_float(sz) * 0.68 / diag
        _fm_raster_view(sc, fb, zb, sz, 0, 0, sz, sz, view, cen, v_scale, all_parts)

    // Encode RGBA/RGB PNG scanlines (filter=0 per row) + zlib IDAT
    raw_rows := vector[int]()
    y := 0
    while y < sz:
        raw_rows.push(0)
        x := 0
        while x < sz:
            idx := (y * sz + x) * 3
            raw_rows.push(fb[idx])
            raw_rows.push(fb[idx + 1])
            raw_rows.push(fb[idx + 2])
            x = x + 1
        y = y + 1
    idat := zlib_compress(raw_rows)

    ihdr := vector[int]()
    _png_push_u32_be(ihdr, sz)
    _png_push_u32_be(ihdr, sz)
    ihdr.push(8)  // 8-bit
    ihdr.push(2)  // RGB
    ihdr.push(0)
    ihdr.push(0)
    ihdr.push(0)

    png := [137, 80, 78, 71, 13, 10, 26, 10]
    _png_push_chunk(png, 73, 72, 68, 82, ihdr)  // IHDR
    _png_push_chunk(png, 73, 68, 65, 84, idat)  // IDAT
    _png_push_chunk(png, 73, 69, 78, 68, vector[int]())  // IEND
    return png

fn fm_render_png_file(&sc: Scene, path: string, size: int = 256, view: string = "quad", all_parts: int = 1) -> int:
    b := fm_render_png_bytes(sc, size, view, all_parts)
    return file_write_bytes(path, b)

// Dimensioned orthographic + iso SVG blueprint (`sculta draw`)
fn fm_draw_svg(&sc: Scene, all_parts: int = 1) -> string:
    mn := Vec3(0.0, 0.0, 0.0)
    mx := Vec3(0.0, 0.0, 0.0)
    first := 1
    i := 0
    while i < list_size(sc.parts):
        if all_parts == 1 or sc.parts[i].name == sc.last_part or list_size(sc.parts) == 1:
            bb := fm_mesh_bounds(sc.parts[i].mesh)
            if first == 1:
                mn = bb.min
                mx = bb.max
                first = 0
            else:
                mn = v3_min(mn, bb.min)
                mx = v3_max(mx, bb.max)
        i = i + 1
    dims := v3_sub(mx, mn)
    cen := v3_scale(v3_add(mn, mx), 0.5)
    diag := v3_len(dims)
    if diag < 0.001: diag = 1.0
    v_scale := 260.0 / diag

    svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1200\" height=\"900\" viewBox=\"0 0 1200 900\">\n<rect width=\"1200\" height=\"900\" fill=\"#0f141c\"/>\n"
    views := ["front", "top", "right", "iso"]
    oxs := [0, 600, 0, 600]
    oys := [0, 0, 450, 450]
    vi := 0
    while vi < 4:
        vn := views[vi]
        ox := oxs[vi]
        oy := oys[vi]
        svg = svg + "<text x=\"" + to_text(ox + 20) + "\" y=\"" + to_text(oy + 30) + "\" fill=\"#93c5fd\" font-family=\"monospace\" font-size=\"16\">VIEW: " + vn + "</text>\n"
        pi := 0
        while pi < list_size(sc.parts):
            if all_parts == 1 or sc.parts[pi].name == sc.last_part or list_size(sc.parts) == 1:
                m := sc.parts[pi].mesh
                nt := fm_mesh_tri_count(m)
                t := 0
                while t < nt:
                    p0 := _fm_proj_view(fm_mesh_v(m, m.tris[t * 3]), cen, v_scale, 600, 450, vn)
                    p1 := _fm_proj_view(fm_mesh_v(m, m.tris[t * 3 + 1]), cen, v_scale, 600, 450, vn)
                    p2 := _fm_proj_view(fm_mesh_v(m, m.tris[t * 3 + 2]), cen, v_scale, 600, 450, vn)
                    svg = svg + "<polygon points=\"" + fm_fmt(to_float(ox) + p0.x, 1) + "," + fm_fmt(to_float(oy) + p0.y, 1) + " " + fm_fmt(to_float(ox) + p1.x, 1) + "," + fm_fmt(to_float(oy) + p1.y, 1) + " " + fm_fmt(to_float(ox) + p2.x, 1) + "," + fm_fmt(to_float(oy) + p2.y, 1) + "\" fill=\"none\" stroke=\"#60a5fa\" stroke-opacity=\"0.45\" stroke-width=\"0.9\"/>\n"
                    t = t + 1
            pi = pi + 1
        vi = vi + 1
    svg = svg + "<text x=\"20\" y=\"880\" fill=\"#e2e8f0\" font-family=\"monospace\" font-size=\"15\">DIMS (" + sc.unit + "): X=" + fm_fmt(dims.x, 3) + " Y=" + fm_fmt(dims.y, 3) + " Z=" + fm_fmt(dims.z, 3) + "</text>\n</svg>\n"
    return svg
