// Forma Sculta-Pipe + Compact DSL Evaluators & GBNF Grammar Spec
// Implements transactional execution (`eval_script`), primitives, booleans, modifiers,
// multi-location `at=[(x,y,z),...]`, materials, units, section, clearance.
// Translated from crates/sculta-lang/src/{lib.rs,pipeline.rs,compact.rs}

import "std/fmath"
import "std/json"
import "math3d"
import "mesh"
import "primitives"
import "ops"
import "export_import"

fn fm_spec_pipe() -> string:
    return "Sculta-Pipe: part = box(w,d,h) | cyl(r,h) | sphere(r) | cone(rb,rt,h) | torus(R,r) | pipe(ro,ri,h) | gear(teeth,mod,h) | thread(r,pitch,turns) | text3d(s,h,d) | load(path) | ops: mat(name,color=(r,g,b),metallic,roughness) | cut(prim,at=[...]) | union(prim) | intersect(prim) | bevel(amt) | shell(t) | subsurf(n) | decimate(r) | twist(deg) | taper(f) | wave(a,f) | mirror(axis) | pattern_linear(n,dx,dy,dz) | pattern_radial(n,r) | tx(x,y,z) | rx/ry/rz(deg) | scale(sx,sy,sz) | on(base) | align(axis,mode,v); commands: units(u), section(part,z), clearance(a,b)"

fn fm_spec_gbnf() -> string:
    return "root ::= stmt+\nstmt ::= ident \"=\" expr (\"|\" op)* \"\\n\" | \"units\" \"(\" str \")\" \"\\n\" | \"section\" \"(\" ident \",\" num \")\" \"\\n\"\nexpr ::= (\"box\"|\"cyl\"|\"sphere\"|\"cone\"|\"torus\"|\"pipe\"|\"gear\"|\"thread\") \"(\" args \")\"\nop ::= (\"mat\"|\"cut\"|\"union\"|\"intersect\"|\"bevel\"|\"shell\"|\"subsurf\"|\"decimate\"|\"twist\"|\"taper\"|\"wave\"|\"mirror\"|\"pattern_linear\"|\"pattern_radial\"|\"tx\"|\"ty\"|\"tz\"|\"rx\"|\"ry\"|\"rz\"|\"scale\"|\"on\"|\"align\") \"(\" args \")\"\n"

model EvalObservation:
    ok: int
    err: string
    summary: string
    section_hits: int
    clearance_val: float

fn _dsl_trim(s: string) -> string:
    n := len(s)
    l := 0
    while l < n and (byte_at(s, l) == 32 or byte_at(s, l) == 9 or byte_at(s, l) == 13 or byte_at(s, l) == 10):
        l = l + 1
    r := n
    while r > l and (byte_at(s, r - 1) == 32 or byte_at(s, r - 1) == 9 or byte_at(s, r - 1) == 13 or byte_at(s, r - 1) == 10):
        r = r - 1
    if r <= l:
        return ""
    return s[l:r]

fn _dsl_strip_quotes(s: string) -> string:
    t := _dsl_trim(s)
    n := len(t)
    if n >= 2 and ((byte_at(t, 0) == 34 and byte_at(t, n - 1) == 34) or (byte_at(t, 0) == 39 and byte_at(t, n - 1) == 39)):
        return t[1:(n - 1)]
    return t

// Split by delimiter at parenthesis/bracket depth 0
fn _dsl_split_top(s: string, sep: int) -> vector[string]:
    out := vector[string]()
    n := len(s)
    depth := 0
    in_q := 0
    st := 0
    i := 0
    while i < n:
        b := byte_at(s, i)
        if b == 34 or b == 39:
            in_q = 1 - in_q
        elif in_q == 0:
            if b == 40 or b == 91:
                depth = depth + 1
            elif b == 41 or b == 93:
                if depth > 0: depth = depth - 1
            elif b == sep and depth == 0:
                part := _dsl_trim(s[st:i])
                if len(part) > 0:
                    out.push(part)
                st = i + 1
        i = i + 1
    tail := _dsl_trim(s[st:n])
    if len(tail) > 0:
        out.push(tail)
    return out

fn _dsl_parse_call(expr: string, &fn_name: string, &args_str: string) -> int:
    t := _dsl_trim(expr)
    n := len(t)
    op := -1
    i := 0
    while i < n:
        if byte_at(t, i) == 40:
            op = i
            i = n
        else:
            i = i + 1
    if op <= 0 or byte_at(t, n - 1) != 41:
        return 0
    fn_name = _dsl_trim(t[0:op])
    args_str = t[(op + 1):(n - 1)]
    return 1

fn _dsl_pos_nums(args_str: string) -> vector[float]:
    args := _dsl_split_top(args_str, 44)
    nums := vector[float]()
    i := 0
    while i < list_size(args):
        a := args[i]
        // Only take positional numeric args (skip keyword args containing '=')
        has_eq := 0
        j := 0
        while j < len(a):
            if byte_at(a, j) == 61: has_eq = 1
            j = j + 1
        if has_eq == 0:
            nums.push(fm_parse_float(a, 0.0))
        i = i + 1
    return nums

fn _dsl_kw_val(args_str: string, key: string) -> string:
    args := _dsl_split_top(args_str, 44)
    i := 0
    while i < list_size(args):
        a := args[i]
        eq := -1
        j := 0
        while j < len(a):
            if byte_at(a, j) == 61:
                eq = j
                j = len(a)
            else:
                j = j + 1
        if eq > 0 and _dsl_trim(a[0:eq]) == key:
            return _dsl_trim(a[(eq + 1):len(a)])
        i = i + 1
    return ""

fn _dsl_parse_vec3_list(raw: string) -> vector[Vec3]:
    out := vector[Vec3]()
    t := _dsl_trim(raw)
    if len(t) >= 2 and byte_at(t, 0) == 91 and byte_at(t, len(t) - 1) == 93:
        inner := t[1:(len(t) - 1)]
        items := _dsl_split_top(inner, 44)
        i := 0
        while i < list_size(items):
            it := _dsl_trim(items[i])
            if len(it) >= 2 and byte_at(it, 0) == 40 and byte_at(it, len(it) - 1) == 41:
                comps := _dsl_split_top(it[1:(len(it) - 1)], 44)
                if list_size(comps) >= 3:
                    out.push(Vec3(fm_parse_float(comps[0], 0.0), fm_parse_float(comps[1], 0.0), fm_parse_float(comps[2], 0.0)))
            i = i + 1
    elif len(t) >= 2 and byte_at(t, 0) == 40 and byte_at(t, len(t) - 1) == 41:
        comps := _dsl_split_top(t[1:(len(t) - 1)], 44)
        if list_size(comps) >= 3:
            out.push(Vec3(fm_parse_float(comps[0], 0.0), fm_parse_float(comps[1], 0.0), fm_parse_float(comps[2], 0.0)))
    return out

fn _dsl_eval_prim(&sc: Scene, expr: string, &ok: int) -> PolyMesh:
    fnm := ""
    astr := ""
    if _dsl_parse_call(expr, fnm, astr) == 0:
        idx := fm_scene_find_idx(sc, _dsl_trim(expr))
        if idx >= 0:
            return fm_mesh_clone(sc.parts[idx].mesh)
        ok = 0
        return fm_mesh_empty()
    nums := _dsl_pos_nums(astr)
    if fnm == "box":
        w := 1.0
        d := 1.0
        h := 1.0
        if list_size(nums) >= 1: w = nums[0]
        if list_size(nums) >= 2: d = nums[1]
        if list_size(nums) >= 3: h = nums[2]
        return make_box(w, d, h)
    if fnm == "cyl" or fnm == "cylinder":
        r := 0.5
        h := 1.0
        segs := 24
        if list_size(nums) >= 1: r = nums[0]
        if list_size(nums) >= 2: h = nums[1]
        if list_size(nums) >= 3: segs = to_int(nums[2])
        return make_cylinder(r, h, segs)
    if fnm == "cone":
        rb := 0.5
        rt := 0.0
        h := 1.0
        segs := 24
        if list_size(nums) >= 1: rb = nums[0]
        if list_size(nums) >= 2: rt = nums[1]
        if list_size(nums) >= 3: h = nums[2]
        if list_size(nums) >= 4: segs = to_int(nums[3])
        return make_cone(rb, rt, h, segs)
    if fnm == "sphere":
        r := 0.5
        if list_size(nums) >= 1: r = nums[0]
        return make_sphere(r, 20, 14)
    if fnm == "torus":
        mr := 1.0
        mnr := 0.25
        if list_size(nums) >= 1: mr = nums[0]
        if list_size(nums) >= 2: mnr = nums[1]
        return make_torus(mr, mnr, 24, 12)
    if fnm == "pipe":
        ro := 1.0
        ri := 0.6
        h := 1.0
        if list_size(nums) >= 1: ro = nums[0]
        if list_size(nums) >= 2: ri = nums[1]
        if list_size(nums) >= 3: h = nums[2]
        return make_pipe(ro, ri, h, 24)
    if fnm == "gear":
        teeth := 12
        mod_sz := 0.2
        h := 0.4
        if list_size(nums) >= 1: teeth = to_int(nums[0])
        if list_size(nums) >= 2: mod_sz = nums[1]
        if list_size(nums) >= 3: h = nums[2]
        return make_gear(teeth, mod_sz, h)
    if fnm == "thread":
        r := 0.5
        pitch := 0.2
        turns := 4
        if list_size(nums) >= 1: r = nums[0]
        if list_size(nums) >= 2: pitch = nums[1]
        if list_size(nums) >= 3: turns = to_int(nums[2])
        return make_thread(r, pitch, turns, 0.06, 18)
    if fnm == "text3d":
        args := _dsl_split_top(astr, 44)
        txt := "A"
        if list_size(args) >= 1: txt = _dsl_strip_quotes(args[0])
        h := 1.0
        dp := 0.2
        if list_size(nums) >= 2: h = nums[1]
        if list_size(nums) >= 3: dp = nums[2]
        return make_text_3d(txt, h, dp)
    if fnm == "load":
        args := _dsl_split_top(astr, 44)
        if list_size(args) >= 1:
            return fm_import_path(_dsl_strip_quotes(args[0]))
    ok = 0
    return fm_mesh_empty()

fn _dsl_apply_pipe_op(&sc: Scene, &cur: PolyMesh, op_str: string, &ok: int) -> PolyMesh:
    fnm := ""
    astr := ""
    if _dsl_parse_call(op_str, fnm, astr) == 0:
        ok = 0
        return fm_mesh_clone(cur)
    args := _dsl_split_top(astr, 44)
    nums := _dsl_pos_nums(astr)

    if fnm == "mat":
        res := fm_mesh_clone(cur)
        mname := "material"
        if list_size(args) >= 1: mname = _dsl_strip_quotes(args[0])
        r := 0.72
        g := 0.75
        b := 0.80
        met := 0.1
        rough := 0.45
        c_kw := _dsl_kw_val(astr, "color")
        if len(c_kw) >= 2:
            pts := _dsl_parse_vec3_list(c_kw)
            if list_size(pts) >= 1:
                r = pts[0].x
                g = pts[0].y
                b = pts[0].z
        m_kw := _dsl_kw_val(astr, "metallic")
        if len(m_kw) > 0: met = fm_parse_float(m_kw, met)
        r_kw := _dsl_kw_val(astr, "roughness")
        if len(r_kw) > 0: rough = fm_parse_float(r_kw, rough)
        fm_set_mat(res, mname, r, g, b, met, rough)
        return res

    if fnm == "cut" or fnm == "union" or fnm == "intersect":
        mode := 1
        if fnm == "union": mode = 0
        elif fnm == "intersect": mode = 2
        if list_size(args) < 1:
            ok = 0
            return fm_mesh_clone(cur)
        sub_base := _dsl_eval_prim(sc, args[0], ok)
        if ok == 0:
            return fm_mesh_clone(cur)
        at_kw := _dsl_kw_val(astr, "at")
        if len(at_kw) > 0:
            pts := _dsl_parse_vec3_list(at_kw)
            acc := fm_mesh_clone(cur)
            pi := 0
            while pi < list_size(pts):
                inst := fm_mesh_clone(sub_base)
                fm_translate(inst, pts[pi].x, pts[pi].y, pts[pi].z)
                acc = fm_bool_op(acc, inst, mode)
                pi = pi + 1
            return acc
        return fm_bool_op(cur, sub_base, mode)

    if fnm == "tx" or fnm == "translate":
        res := fm_mesh_clone(cur)
        dx := 0.0
        dy := 0.0
        dz := 0.0
        if list_size(nums) == 1:
            dx = nums[0]
        elif list_size(nums) >= 3:
            dx = nums[0]
            dy = nums[1]
            dz = nums[2]
        fm_translate(res, dx, dy, dz)
        return res
    if fnm == "ty":
        res := fm_mesh_clone(cur)
        if list_size(nums) >= 1: fm_translate(res, 0.0, nums[0], 0.0)
        return res
    if fnm == "tz":
        res := fm_mesh_clone(cur)
        if list_size(nums) >= 1: fm_translate(res, 0.0, 0.0, nums[0])
        return res
    if fnm == "rx":
        res := fm_mesh_clone(cur)
        if list_size(nums) >= 1: fm_rotate_deg(res, nums[0], 0.0, 0.0)
        return res
    if fnm == "ry":
        res := fm_mesh_clone(cur)
        if list_size(nums) >= 1: fm_rotate_deg(res, 0.0, nums[0], 0.0)
        return res
    if fnm == "rz" or fnm == "rotate":
        res := fm_mesh_clone(cur)
        if list_size(nums) == 1: fm_rotate_deg(res, 0.0, 0.0, nums[0])
        elif list_size(nums) >= 3: fm_rotate_deg(res, nums[0], nums[1], nums[2])
        return res
    if fnm == "scale":
        res := fm_mesh_clone(cur)
        if list_size(nums) == 1: fm_scale(res, nums[0], nums[0], nums[0])
        elif list_size(nums) >= 3: fm_scale(res, nums[0], nums[1], nums[2])
        return res
    if fnm == "bevel":
        amt := 0.05
        if list_size(nums) >= 1: amt = nums[0]
        return fm_bevel_chamfer(cur, amt)
    if fnm == "shell":
        th := 0.1
        if list_size(nums) >= 1: th = nums[0]
        return fm_shell_solid(cur, th)
    if fnm == "subsurf":
        lv := 1
        if list_size(nums) >= 1: lv = to_int(nums[0])
        return fm_subsurf(cur, lv)
    if fnm == "decimate":
        rt := 0.5
        if list_size(nums) >= 1: rt = nums[0]
        return fm_decimate(cur, rt)
    if fnm == "twist":
        res := fm_mesh_clone(cur)
        rt := 30.0
        if list_size(nums) >= 1: rt = nums[0]
        fm_deform_twist(res, rt)
        return res
    if fnm == "taper":
        res := fm_mesh_clone(cur)
        f := 0.1
        if list_size(nums) >= 1: f = nums[0]
        fm_deform_taper(res, f)
        return res
    if fnm == "wave":
        res := fm_mesh_clone(cur)
        a := 0.1
        f := 2.0
        if list_size(nums) >= 1: a = nums[0]
        if list_size(nums) >= 2: f = nums[1]
        fm_deform_wave(res, a, f)
        return res
    if fnm == "mirror":
        ax := "x"
        if list_size(args) >= 1: ax = _dsl_strip_quotes(args[0])
        return fm_mirror(cur, ax, 1)
    if fnm == "pattern_linear":
        if list_size(nums) >= 4:
            return fm_pattern_linear(cur, to_int(nums[0]), nums[1], nums[2], nums[3])
        return fm_mesh_clone(cur)
    if fnm == "pattern_radial":
        cnt := 6
        rad := 0.0
        if list_size(nums) >= 1: cnt = to_int(nums[0])
        if list_size(nums) >= 2: rad = nums[1]
        return fm_pattern_radial(cur, cnt, rad)
    if fnm == "on":
        res := fm_mesh_clone(cur)
        if list_size(args) >= 1:
            bidx := fm_scene_find_idx(sc, _dsl_trim(args[0]))
            if bidx >= 0:
                fm_place_on(res, sc.parts[bidx].mesh, 0.0)
        return res
    if fnm == "align":
        res := fm_mesh_clone(cur)
        if list_size(args) >= 3:
            fm_align(res, _dsl_strip_quotes(args[0]), _dsl_strip_quotes(args[1]), fm_parse_float(args[2], 0.0))
        return res

    ok = 0
    return fm_mesh_clone(cur)

// Merge multiline pipe blocks (`  | op(...)`) cleanly and evaluate transactionally
fn fm_eval_script(&sc: Scene, src: string, strict: int = 1) -> EvalObservation:
    snap := _fm_take_snap(sc)
    fm_scene_push_undo(sc)

    // Normalize line continuations starting with '|'
    raw_lines := vector[string]()
    n := len(src)
    st := 0
    i := 0
    while i <= n:
        if i == n or byte_at(src, i) == 10:
            ln := _dsl_trim(src[st:i])
            if len(ln) > 0 and byte_at(ln, 0) != 35 and not (len(ln) >= 2 and byte_at(ln, 0) == 47 and byte_at(ln, 1) == 47):
                if byte_at(ln, 0) == 124 and list_size(raw_lines) > 0:
                    prev := raw_lines[list_size(raw_lines) - 1]
                    raw_lines[(list_size(raw_lines) - 1)] = prev + " " + ln
                else:
                    raw_lines.push(ln)
            st = i + 1
        i = i + 1

    sec_hits := 0
    clr_val := 0.0
    li := 0
    while li < list_size(raw_lines):
        stmt := raw_lines[li]
        // Check assignment `name = expr | op | ...`
        eq := -1
        depth := 0
        j := 0
        while j < len(stmt):
            b := byte_at(stmt, j)
            if b == 40 or b == 91: depth = depth + 1
            elif b == 41 or b == 93: depth = depth - 1
            elif b == 61 and depth == 0:
                eq = j
                j = len(stmt)
            j = j + 1
        if eq > 0:
            pname := _dsl_trim(stmt[0:eq])
            rhs := _dsl_trim(stmt[(eq + 1):len(stmt)])
            stages := _dsl_split_top(rhs, 124)
            if list_size(stages) < 1:
                _fm_restore_snap(sc, snap)
                return EvalObservation(0, "Empty RHS in assignment to " + pname, "", 0, 0.0)
            ok := 1
            mesh := _dsl_eval_prim(sc, stages[0], ok)
            if ok == 0:
                _fm_restore_snap(sc, snap)
                return EvalObservation(0, "Failed to evaluate primitive: " + stages[0], "", 0, 0.0)
            si := 1
            while si < list_size(stages):
                mesh = _dsl_apply_pipe_op(sc, mesh, stages[si], ok)
                if ok == 0:
                    _fm_restore_snap(sc, snap)
                    return EvalObservation(0, "Unknown or invalid pipe op: " + stages[si], "", 0, 0.0)
                si = si + 1
            if strict == 1:
                inv := fm_mesh_invariants(mesh)
                if inv.tris == 0 or inv.is_manifold == 0:
                    _fm_restore_snap(sc, snap)
                    return EvalObservation(0, "Strict invariant violation on '" + pname + "' (rolled back)", "", 0, 0.0)
            fm_scene_upsert(sc, pname, mesh)
        else:
            fnm := ""
            astr := ""
            if _dsl_parse_call(stmt, fnm, astr) == 1:
                args := _dsl_split_top(astr, 44)
                if fnm == "units" and list_size(args) >= 1:
                    sc.unit = fm_unit_norm(_dsl_strip_quotes(args[0]))
                elif fnm == "section" and list_size(args) >= 2:
                    pidx := fm_scene_find_idx(sc, _dsl_trim(args[0]))
                    if pidx >= 0:
                        sec_hits = fm_section_z_hits(sc.parts[pidx].mesh, fm_parse_float(args[1], 0.0))
                elif fnm == "clearance" and list_size(args) >= 2:
                    ia := fm_scene_find_idx(sc, _dsl_trim(args[0]))
                    ib := fm_scene_find_idx(sc, _dsl_trim(args[1]))
                    if ia >= 0 and ib >= 0:
                        clr_val = fm_clearance_aabb(sc.parts[ia].mesh, sc.parts[ib].mesh)
        li = li + 1

    sum := "parts=" + to_text(list_size(sc.parts)) + " unit=" + sc.unit
    if len(sc.last_part) > 0:
        idx := fm_scene_find_idx(sc, sc.last_part)
        if idx >= 0:
            inv := fm_mesh_invariants(sc.parts[idx].mesh)
            sum = sum + " active=" + sc.last_part + "(V=" + to_text(inv.verts) + ",T=" + to_text(inv.tris) + ",vol=" + fm_fmt(inv.volume, 4) + ",wt=" + to_text(inv.is_watertight) + ")"
    return EvalObservation(1, "", sum, sec_hits, clr_val)
