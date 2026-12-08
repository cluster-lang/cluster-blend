// Forma PolyMesh, Material, MeshInvariants, Semantic Selectors & Transactional Scene
// Translated from crates/sculta-core/src/{mesh.rs,invariants.rs,selector.rs,scene.rs}

import "std/fmath"
import "math3d"

model Material:
    name: string
    r: float
    g: float
    b: float
    metallic: float
    roughness: float

model PolyMesh:
    vx: vector[float]
    vy: vector[float]
    vz: vector[float]
    tris: vector[int]      // 3 * num_tris vertex indices
    mat: Material

model MeshInvariants:
    verts: int
    tris: int
    edges: int
    euler_chi: int
    genus: int
    is_manifold: int
    is_watertight: int
    boundary_edges: int
    volume: float
    surface_area: float
    min_pt: Vec3
    max_pt: Vec3

model ScenePart:
    name: string
    mesh: PolyMesh

model SceneSnapshot:
    names: vector[string]
    meshes: vector[PolyMesh]
    unit: string
    last_part: string

model Scene:
    parts: vector[ScenePart]
    unit: string
    last_part: string
    checkpoints: vector[SceneSnapshot]
    undo_stack: vector[SceneSnapshot]

fn fm_default_mat() -> Material:
    return Material("default", 0.72, 0.75, 0.80, 0.1, 0.45)

fn fm_mesh_empty() -> PolyMesh:
    return PolyMesh(vector[float](), vector[float](), vector[float](), vector[int](), fm_default_mat())

fn fm_mesh_clone(&m: PolyMesh) -> PolyMesh:
    nvx := vector[float]()
    nvy := vector[float]()
    nvz := vector[float]()
    ntris := vector[int]()
    i := 0
    while i < list_size(m.vx):
        nvx.push(m.vx[i])
        nvy.push(m.vy[i])
        nvz.push(m.vz[i])
        i = i + 1
    i = 0
    while i < list_size(m.tris):
        ntris.push(m.tris[i])
        i = i + 1
    mt := Material(m.mat.name, m.mat.r, m.mat.g, m.mat.b, m.mat.metallic, m.mat.roughness)
    return PolyMesh(nvx, nvy, nvz, ntris, mt)

fn fm_mesh_add_v(&m: PolyMesh, x: float, y: float, z: float) -> int:
    idx := list_size(m.vx)
    m.vx.push(x)
    m.vy.push(y)
    m.vz.push(z)
    return idx

fn fm_mesh_add_tri(&m: PolyMesh, a: int, b: int, c: int):
    if a != b and b != c and c != a:
        m.tris.push(a)
        m.tris.push(b)
        m.tris.push(c)

fn fm_mesh_add_quad(&m: PolyMesh, a: int, b: int, c: int, d: int):
    fm_mesh_add_tri(m, a, b, c)
    fm_mesh_add_tri(m, a, c, d)

fn fm_mesh_v(&m: PolyMesh, idx: int) -> Vec3:
    return Vec3(m.vx[idx], m.vy[idx], m.vz[idx])

fn fm_mesh_tri_count(&m: PolyMesh) -> int:
    return list_size(m.tris) / 3

fn fm_mesh_bounds(&m: PolyMesh) -> Aabb:
    nv := list_size(m.vx)
    if nv == 0:
        return Aabb(v3_zero(), v3_zero())
    mn := Vec3(m.vx[0], m.vy[0], m.vz[0])
    mx := Vec3(m.vx[0], m.vy[0], m.vz[0])
    i := 1
    while i < nv:
        p := Vec3(m.vx[i], m.vy[i], m.vz[i])
        mn = v3_min(mn, p)
        mx = v3_max(mx, p)
        i = i + 1
    return Aabb(mn, mx)

fn fm_mesh_contains_point(&m: PolyMesh, &pt: Vec3) -> int:
    bb := fm_mesh_bounds(m)
    if pt.x < bb.min.x - 0.0001 or pt.x > bb.max.x + 0.0001 or pt.y < bb.min.y - 0.0001 or pt.y > bb.max.y + 0.0001 or pt.z < bb.min.z - 0.0001 or pt.z > bb.max.z + 0.0001:
        return 0
    // Non-axis-aligned ray direction avoids hitting shared edges orthogonally
    dir := v3_norm(Vec3(0.57735, 0.61237, 0.54006))
    nt := fm_mesh_tri_count(m)
    hits := 0
    t := 0
    while t < nt:
        i0 := m.tris[t * 3]
        i1 := m.tris[t * 3 + 1]
        i2 := m.tris[t * 3 + 2]
        a := fm_mesh_v(m, i0)
        b := fm_mesh_v(m, i1)
        c := fm_mesh_v(m, i2)
        if fm_ray_tri_hit(pt, dir, a, b, c) > 0.0:
            hits = hits + 1
        t = t + 1
    if (hits % 2) == 1:
        return 1
    return 0

fn fm_mesh_invariants(&m: PolyMesh) -> MeshInvariants:
    nv := list_size(m.vx)
    nt := fm_mesh_tri_count(m)
    bb := fm_mesh_bounds(m)
    vol := 0.0
    area := 0.0
    // Track undirected edge incidence counts for watertightness/manifold check
    edge_counts := dict[string, int]()
    t := 0
    while t < nt:
        i0 := m.tris[t * 3]
        i1 := m.tris[t * 3 + 1]
        i2 := m.tris[t * 3 + 2]
        p0 := fm_mesh_v(m, i0)
        p1 := fm_mesh_v(m, i1)
        p2 := fm_mesh_v(m, i2)
        cr := v3_cross(v3_sub(p1, p0), v3_sub(p2, p0))
        area = area + 0.5 * v3_len(cr)
        vol = vol + v3_dot(p0, v3_cross(p1, p2)) / 6.0

        // Count 3 edges canonically
        e := 0
        while e < 3:
            u := i0
            v := i1
            if e == 1:
                u = i1
                v = i2
            elif e == 2:
                u = i2
                v = i0
            lo := u
            hi := v
            if hi < lo:
                lo = v
                hi = u
            k := to_text(lo) + ":" + to_text(hi)
            cnt := 1
            if edge_counts.has(k) == 1:
                cnt = edge_counts[k] + 1
            edge_counts[k] = cnt
            e = e + 1
        t = t + 1

    if vol < 0.0:
        vol = -vol
    ne := len(edge_counts)
    vals := edge_counts.values()
    boundary := 0
    non_man := 0
    i := 0
    while i < list_size(vals):
        cnt := vals[i]
        if cnt == 1:
            boundary = boundary + 1
        elif cnt != 2:
            non_man = non_man + 1
        i = i + 1
    is_man := 1
    is_wt := 1
    if non_man > 0:
        is_man = 0
    if boundary > 0 or non_man > 0 or nt == 0:
        is_wt = 0
    chi := nv - ne + nt
    genus := 0
    if is_wt == 1:
        g2 := 2 - chi
        if g2 > 0:
            genus = g2 / 2
    return MeshInvariants(nv, nt, ne, chi, genus, is_man, is_wt, boundary, vol, area, bb.min, bb.max)

// Semantic face selector matching Sculta-Pipe (`top`, `bottom`, `sides`, `front`, `back`, `left`, `right`, `all`)
fn fm_select_tris(&m: PolyMesh, sel: string) -> vector[int]:
    nt := fm_mesh_tri_count(m)
    out := vector[int]()
    t := 0
    while t < nt:
        p0 := fm_mesh_v(m, m.tris[t * 3])
        p1 := fm_mesh_v(m, m.tris[t * 3 + 1])
        p2 := fm_mesh_v(m, m.tris[t * 3 + 2])
        n := v3_norm(v3_cross(v3_sub(p1, p0), v3_sub(p2, p0)))
        match_f := 0
        if sel == "all" or len(sel) == 0:
            match_f = 1
        elif sel == "top" and n.z > 0.7:
            match_f = 1
        elif sel == "bottom" and n.z < -0.7:
            match_f = 1
        elif sel == "sides" and fmath_fabs(n.z) < 0.35:
            match_f = 1
        elif sel == "front" and n.y < -0.7:
            match_f = 1
        elif sel == "back" and n.y > 0.7:
            match_f = 1
        elif sel == "left" and n.x < -0.7:
            match_f = 1
        elif sel == "right" and n.x > 0.7:
            match_f = 1
        if match_f == 1:
            out.push(t)
        t = t + 1
    return out

fn fm_scene_new() -> Scene:
    return Scene(vector[ScenePart](), "m", "", vector[SceneSnapshot](), vector[SceneSnapshot]())

fn _fm_take_snap(&sc: Scene) -> SceneSnapshot:
    names := vector[string]()
    meshes := vector[PolyMesh]()
    i := 0
    while i < list_size(sc.parts):
        names.push(sc.parts[i].name)
        meshes.push(fm_mesh_clone(sc.parts[i].mesh))
        i = i + 1
    return SceneSnapshot(names, meshes, sc.unit, sc.last_part)

fn _fm_restore_snap(&sc: Scene, &snap: SceneSnapshot):
    sc.parts = vector[ScenePart]()
    i := 0
    while i < list_size(snap.names):
        sc.parts.push(ScenePart(snap.names[i], fm_mesh_clone(snap.meshes[i])))
        i = i + 1
    sc.unit = snap.unit
    sc.last_part = snap.last_part

fn fm_scene_checkpoint(&sc: Scene) -> int:
    sc.checkpoints.push(_fm_take_snap(sc))
    return list_size(sc.checkpoints) - 1

fn fm_scene_push_undo(&sc: Scene):
    sc.undo_stack.push(_fm_take_snap(sc))

fn fm_scene_undo(&sc: Scene) -> int:
    n := list_size(sc.undo_stack)
    if n == 0:
        return 0
    snap := sc.undo_stack[n - 1]
    // Pop without shrinking crash
    next := vector[SceneSnapshot]()
    i := 0
    while i + 1 < n:
        next.push(sc.undo_stack[i])
        i = i + 1
    sc.undo_stack = next
    _fm_restore_snap(sc, snap)
    return 1

fn fm_scene_rollback(&sc: Scene) -> int:
    n := list_size(sc.checkpoints)
    if n == 0:
        return 0
    snap := sc.checkpoints[n - 1]
    _fm_restore_snap(sc, snap)
    return 1

fn fm_scene_reset(&sc: Scene):
    sc.parts = vector[ScenePart]()
    sc.last_part = ""
    sc.unit = "m"

fn fm_scene_find_idx(&sc: Scene, name: string) -> int:
    i := 0
    while i < list_size(sc.parts):
        if sc.parts[i].name == name:
            return i
        i = i + 1
    return -1

fn fm_scene_upsert(&sc: Scene, name: string, mesh: PolyMesh):
    idx := fm_scene_find_idx(sc, name)
    if idx >= 0:
        sc.parts[(idx)] = ScenePart(name, mesh)
    else:
        sc.parts.push(ScenePart(name, mesh))
    sc.last_part = name
