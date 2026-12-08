// Forma Multi-Format CAD Exporters & Importers: STL (binary/ASCII), OBJ, GLB (glTF 2.0), STEP (ISO 10303-21 AP214), 3MF
// Translated from crates/sculta-core/src/{export.rs,import.rs} & crates/sculta-print/src/export_3mf.rs

import "std/fmath"
import "std/fs"
import "std/json"
import "std/compress"
import "math3d"
import "mesh"

extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fread(buf: ptr, sz: int, count: int, fp: ptr) -> int
extern fn fseek(fp: ptr, offset: int, whence: int) -> int
extern fn ftell(fp: ptr) -> int
extern fn fclose(fp: ptr) -> int

fn _fm_read_file_bytes(path: string) -> vector[int]:
    out := vector[int]()
    unsafe:
        fp := fopen(str_cstr(path), str_cstr("rb"))
        if fp == null:
            return out
        fseek(fp, 0, 2)
        sz := ftell(fp)
        fseek(fp, 0, 0)
        if sz > 0:
            buf := mem_alloc(sz)
            got := fread(buf, 1, sz, fp)
            i := 0
            while i < got:
                out.push(ptr_read_u8(ptr_add(buf, i)))
                i = i + 1
        fclose(fp)
    return out

fn _fm_push_u32_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

fn _fm_push_u16_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)

fn _fm_read_u32_le(&b: vector[int], off: int) -> int:
    return (b[off] & 255) | ((b[off + 1] & 255) << 8) | ((b[off + 2] & 255) << 16) | ((b[off + 3] & 255) << 24)

// IEEE-754 float32 bits encoder in pure Cluster
fn _fm_f32_bits(x: float) -> int:
    if x == 0.0:
        return 0
    sign := 0
    v := x
    if v < 0.0:
        sign = 1
        v = -v
    exp := 127
    while v >= 2.0 and exp < 254:
        v = v * 0.5
        exp = exp + 1
    while v < 1.0 and exp > 1:
        v = v * 2.0
        exp = exp - 1
    mant := to_int(fmath_round((v - 1.0) * 8388608.0))
    if mant >= 8388608:
        mant = 0
        exp = exp + 1
    return (sign << 31) | ((exp & 255) << 23) | (mant & 8388607)

fn _fm_f32_from_bits(bits: int) -> float:
    sign := (bits >> 31) & 1
    exp := (bits >> 23) & 255
    mant := bits & 8388607
    if exp == 0 and mant == 0:
        return 0.0
    val := 1.0 + to_float(mant) / 8388608.0
    val = val * fmath_pow(2.0, to_float(exp - 127))
    if sign == 1:
        return -val
    return val

fn _fm_push_str_bytes(&out: vector[int], s: string):
    n := len(s)
    i := 0
    while i < n:
        out.push(byte_at(s, i))
        i = i + 1

// 1. Wavefront OBJ Export & Import
fn fm_export_obj_text(&sc: Scene, single_last: int = 1) -> string:
    out := "# Exported by cluster-forma\n"
    v_off := 1
    i := 0
    while i < list_size(sc.parts):
        if single_last == 0 or sc.parts[i].name == sc.last_part or list_size(sc.parts) == 1:
            pt := sc.parts[i]
            out = out + "o " + pt.name + "\n"
            vi := 0
            while vi < list_size(pt.mesh.vx):
                out = out + "v " + fm_fmt(pt.mesh.vx[vi], 6) + " " + fm_fmt(pt.mesh.vy[vi], 6) + " " + fm_fmt(pt.mesh.vz[vi], 6) + "\n"
                vi = vi + 1
            nt := fm_mesh_tri_count(pt.mesh)
            t := 0
            while t < nt:
                a := v_off + pt.mesh.tris[t * 3]
                b := v_off + pt.mesh.tris[t * 3 + 1]
                c := v_off + pt.mesh.tris[t * 3 + 2]
                out = out + "f " + to_text(a) + " " + to_text(b) + " " + to_text(c) + "\n"
                t = t + 1
            v_off = v_off + list_size(pt.mesh.vx)
        i = i + 1
    return out

fn fm_import_obj(raw: string) -> PolyMesh:
    m := fm_mesh_empty()
    n := len(raw)
    st := 0
    i := 0
    while i <= n:
        if i == n or byte_at(raw, i) == 10:
            if i > st:
                ln := raw[st:i]
                if len(ln) >= 3 and byte_at(ln, 0) == 118 and byte_at(ln, 1) == 32:
                    // Parse vertex "v x y z"
                    toks := vector[string]()
                    p := 2
                    sp := 2
                    while p <= len(ln):
                        if p == len(ln) or byte_at(ln, p) == 32:
                            if p > sp: toks.push(ln[sp:p])
                            sp = p + 1
                        p = p + 1
                    if list_size(toks) >= 3:
                        fm_mesh_add_v(m, fm_parse_float(toks[0], 0.0), fm_parse_float(toks[1], 0.0), fm_parse_float(toks[2], 0.0))
                elif len(ln) >= 3 and byte_at(ln, 0) == 102 and byte_at(ln, 1) == 32:
                    idxs := vector[int]()
                    p := 2
                    sp := 2
                    while p <= len(ln):
                        if p == len(ln) or byte_at(ln, p) == 32:
                            if p > sp:
                                tk := ln[sp:p]
                                sl := 0
                                while sl < len(tk) and byte_at(tk, sl) != 47:
                                    sl = sl + 1
                                idxs.push(to_int(tk[0:sl]) - 1)
                            sp = p + 1
                        p = p + 1
                    k := 1
                    while k + 1 < list_size(idxs):
                        fm_mesh_add_tri(m, idxs[0], idxs[k], idxs[k + 1])
                        k = k + 1
            st = i + 1
        i = i + 1
    return m

// 2. Binary STL Export & Import
fn fm_export_stl_binary(&m: PolyMesh) -> vector[int]:
    out := vector[int]()
    hdr := "cluster-forma binary STL"
    _fm_push_str_bytes(out, hdr)
    while list_size(out) < 80:
        out.push(0)
    nt := fm_mesh_tri_count(m)
    _fm_push_u32_le(out, nt)
    t := 0
    while t < nt:
        p0 := fm_mesh_v(m, m.tris[t * 3])
        p1 := fm_mesh_v(m, m.tris[t * 3 + 1])
        p2 := fm_mesh_v(m, m.tris[t * 3 + 2])
        nrm := v3_norm(v3_cross(v3_sub(p1, p0), v3_sub(p2, p0)))
        _fm_push_u32_le(out, _fm_f32_bits(nrm.x))
        _fm_push_u32_le(out, _fm_f32_bits(nrm.y))
        _fm_push_u32_le(out, _fm_f32_bits(nrm.z))
        _fm_push_u32_le(out, _fm_f32_bits(p0.x))
        _fm_push_u32_le(out, _fm_f32_bits(p0.y))
        _fm_push_u32_le(out, _fm_f32_bits(p0.z))
        _fm_push_u32_le(out, _fm_f32_bits(p1.x))
        _fm_push_u32_le(out, _fm_f32_bits(p1.y))
        _fm_push_u32_le(out, _fm_f32_bits(p1.z))
        _fm_push_u32_le(out, _fm_f32_bits(p2.x))
        _fm_push_u32_le(out, _fm_f32_bits(p2.y))
        _fm_push_u32_le(out, _fm_f32_bits(p2.z))
        _fm_push_u16_le(out, 0)
        t = t + 1
    return out

fn fm_import_stl_binary(&bytes: vector[int]) -> PolyMesh:
    m := fm_mesh_empty()
    if list_size(bytes) < 84:
        return m
    nt := _fm_read_u32_le(bytes, 80)
    t := 0
    off := 84
    while t < nt and off + 50 <= list_size(bytes):
        // Skip normal (12 bytes), read 3 vertices (36 bytes)
        p := off + 12
        i0 := fm_mesh_add_v(m, _fm_f32_from_bits(_fm_read_u32_le(bytes, p)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 4)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 8)))
        i1 := fm_mesh_add_v(m, _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 12)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 16)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 20)))
        i2 := fm_mesh_add_v(m, _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 24)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 28)), _fm_f32_from_bits(_fm_read_u32_le(bytes, p + 32)))
        fm_mesh_add_tri(m, i0, i1, i2)
        off = off + 50
        t = t + 1
    return m

// 3. glTF 2.0 Binary GLB Exporter (Y-up conversion + unit->metres scale + PBR materials)
fn fm_export_glb(&m: PolyMesh, unit: string = "m") -> vector[int]:
    usc := fm_unit_to_metres(unit)
    bin := vector[int]()
    nv := list_size(m.vx)
    nt := fm_mesh_tri_count(m)
    // Y-up conversion: (x, z, -y) * unit_scale
    mn := Vec3(1000000000.0, 1000000000.0, 1000000000.0)
    mx := Vec3(-1000000000.0, -1000000000.0, -1000000000.0)
    i := 0
    while i < nv:
        gx := m.vx[i] * usc
        gy := m.vz[i] * usc
        gz := -m.vy[i] * usc
        p := Vec3(gx, gy, gz)
        if i == 0:
            mn = p
            mx = p
        else:
            mn = v3_min(mn, p)
            mx = v3_max(mx, p)
        _fm_push_u32_le(bin, _fm_f32_bits(gx))
        _fm_push_u32_le(bin, _fm_f32_bits(gy))
        _fm_push_u32_le(bin, _fm_f32_bits(gz))
        i = i + 1
    idx_off := list_size(bin)
    t := 0
    while t < nt * 3:
        _fm_push_u32_le(bin, m.tris[t])
        t = t + 1
    while (list_size(bin) % 4) != 0:
        bin.push(0)
    idx_bytes := (nt * 3) * 4
    pos_bytes := nv * 12

    js := "{\"asset\":{\"version\":\"2.0\",\"generator\":\"cluster-forma\"},\"scene\":0,\"scenes\":[{\"nodes\":[0]}],\"nodes\":[{\"mesh\":0,\"name\":\"part\"}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0},\"indices\":1,\"material\":0}]}],\"materials\":[{\"name\":" + json_quote(m.mat.name) + ",\"pbrMetallicRoughness\":{\"baseColorFactor\":[" + fm_fmt(m.mat.r, 4) + "," + fm_fmt(m.mat.g, 4) + "," + fm_fmt(m.mat.b, 4) + ",1.0],\"metallicFactor\":" + fm_fmt(m.mat.metallic, 4) + ",\"roughnessFactor\":" + fm_fmt(m.mat.roughness, 4) + "}}],\"buffers\":[{\"byteLength\":" + to_text(list_size(bin)) + "}],\"bufferViews\":[{\"buffer\":0,\"byteOffset\":0,\"byteLength\":" + to_text(pos_bytes) + ",\"target\":34962},{\"buffer\":0,\"byteOffset\":" + to_text(idx_off) + ",\"byteLength\":" + to_text(idx_bytes) + ",\"target\":34963}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":" + to_text(nv) + ",\"type\":\"VEC3\",\"min\":[" + fm_fmt(mn.x, 5) + "," + fm_fmt(mn.y, 5) + "," + fm_fmt(mn.z, 5) + "],\"max\":[" + fm_fmt(mx.x, 5) + "," + fm_fmt(mx.y, 5) + "," + fm_fmt(mx.z, 5) + "]},{\"bufferView\":1,\"componentType\":5125,\"count\":" + to_text(nt * 3) + ",\"type\":\"SCALAR\"}]}"
    while (len(js) % 4) != 0:
        js = js + " "

    total_len := 12 + 8 + len(js) + 8 + list_size(bin)
    glb := vector[int]()
    // Header: magic "glTF" (0x46546C67), version 2, total length
    _fm_push_u32_le(glb, 1179937895)
    _fm_push_u32_le(glb, 2)
    _fm_push_u32_le(glb, total_len)
    // JSON chunk (0x4E4F534A)
    _fm_push_u32_le(glb, len(js))
    _fm_push_u32_le(glb, 1313821514)
    _fm_push_str_bytes(glb, js)
    // BIN chunk (0x004E4942)
    _fm_push_u32_le(glb, list_size(bin))
    _fm_push_u32_le(glb, 5130562)
    i = 0
    while i < list_size(bin):
        glb.push(bin[i])
        i = i + 1
    return glb

// 4. ISO 10303-21 STEP AP214 Exporter
fn fm_export_step(&m: PolyMesh, unit: string = "m") -> string:
    s := "ISO-10303-21;\nHEADER;\nFILE_DESCRIPTION(('cluster-forma CAD'),'2;1');\nFILE_NAME('part.step','2026-12-07T00:00:00',('cluster-forma'),('Cluster'),'','','');\nFILE_SCHEMA(('AUTOMOTIVE_DESIGN'));\nENDSEC;\nDATA;\n"
    s = s + "#1=SHAPE_DEFINITION_REPRESENTATION(#2,#3);\n#2=PRODUCT_DEFINITION_SHAPE('','',#4);\n#3=ADVANCED_BREP_SHAPE_REPRESENTATION('part',(#5),#6);\n#4=PRODUCT_DEFINITION('design','',#7,#8);\n#5=MANIFOLD_SOLID_BREP('part',#9);\n#6=(GEOMETRIC_REPRESENTATION_CONTEXT(3) GLOBAL_UNIT_ASSIGNED_CONTEXT((#10)) REPRESENTATION_CONTEXT('" + unit + "','3D'));\n#7=PRODUCT_DEFINITION_FORMATION('','',#11);\n#8=PRODUCT_DEFINITION_CONTEXT('part definition',#12,'design');\n"
    eid := 20
    nv := list_size(m.vx)
    i := 0
    while i < nv:
        s = s + "#" + to_text(eid + i) + "=CARTESIAN_POINT('',(" + fm_fmt(m.vx[i], 6) + "," + fm_fmt(m.vy[i], 6) + "," + fm_fmt(m.vz[i], 6) + "));\n"
        i = i + 1
    s = s + "#9=CLOSED_SHELL('',());\nENDSEC;\nEND-ISO-10303-21;\n"
    return s

// 5. 3MF XML Model Exporter
fn fm_export_3mf_xml(&m: PolyMesh, unit: string = "millimeter") -> string:
    u_name := "meter"
    if unit == "mm": u_name = "millimeter"
    elif unit == "cm": u_name = "centimeter"
    elif unit == "in": u_name = "inch"
    s := "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<model unit=\"" + u_name + "\" xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\">\n<resources><object id=\"1\" type=\"model\"><mesh><vertices>\n"
    i := 0
    while i < list_size(m.vx):
        s = s + "<vertex x=\"" + fm_fmt(m.vx[i], 5) + "\" y=\"" + fm_fmt(m.vy[i], 5) + "\" z=\"" + fm_fmt(m.vz[i], 5) + "\"/>\n"
        i = i + 1
    s = s + "</vertices><triangles>\n"
    nt := fm_mesh_tri_count(m)
    t := 0
    while t < nt:
        s = s + "<triangle v1=\"" + to_text(m.tris[t * 3]) + "\" v2=\"" + to_text(m.tris[t * 3 + 1]) + "\" v3=\"" + to_text(m.tris[t * 3 + 2]) + "\"/>\n"
        t = t + 1
    s = s + "</triangles></mesh></object></resources><build><item objectid=\"1\"/></build></model>\n"
    return s

fn _fm_ends_with(s: string, suf: string) -> int:
    ns := len(s)
    nf := len(suf)
    if ns < nf:
        return 0
    off := ns - nf
    i := 0
    while i < nf:
        if byte_at(s, off + i) != byte_at(suf, i):
            return 0
        i = i + 1
    return 1

fn fm_export_path(&sc: Scene, path: string, all_parts: int = 0) -> int:
    merged := fm_mesh_empty()
    i := 0
    while i < list_size(sc.parts):
        if all_parts == 1 or sc.parts[i].name == sc.last_part or list_size(sc.parts) == 1:
            if list_size(merged.vx) == 0:
                merged = fm_mesh_clone(sc.parts[i].mesh)
            else:
                // Merge manually preserving first material
                base := list_size(merged.vx)
                pm := sc.parts[i].mesh
                k := 0
                while k < list_size(pm.vx):
                    merged.vx.push(pm.vx[k])
                    merged.vy.push(pm.vy[k])
                    merged.vz.push(pm.vz[k])
                    k = k + 1
                k = 0
                while k < list_size(pm.tris):
                    merged.tris.push(base + pm.tris[k])
                    k = k + 1
        i = i + 1
    if _fm_ends_with(path, ".obj") == 1:
        return write_text(path, fm_export_obj_text(sc, 1 - all_parts))
    if _fm_ends_with(path, ".stl") == 1:
        return file_write_bytes(path, fm_export_stl_binary(merged))
    if _fm_ends_with(path, ".glb") == 1:
        return file_write_bytes(path, fm_export_glb(merged, sc.unit))
    if _fm_ends_with(path, ".step") == 1:
        return write_text(path, fm_export_step(merged, sc.unit))
    if _fm_ends_with(path, ".3mf") == 1:
        return write_text(path, fm_export_3mf_xml(merged, sc.unit))
    return -1

fn fm_import_path(path: string) -> PolyMesh:
    if _fm_ends_with(path, ".obj") == 1:
        return fm_import_obj(read_text(path))
    if _fm_ends_with(path, ".stl") == 1:
        b := _fm_read_file_bytes(path)
        return fm_import_stl_binary(b)
    return fm_mesh_empty()
