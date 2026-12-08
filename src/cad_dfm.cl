// Forma Geometric Feature Extraction, Craftsmanship & Print DFM Lint, Orientation, ISO Fits
// Translated from crates/sculta-core/src/{features.rs,print} + crates/sculta-cad/src/{cnc_dfm.rs,fits.rs}

import "std/fmath"
import "math3d"
import "mesh"
import "ops"

model MeshFeatures:
    planar_faces: int
    top_area: float
    min_wall_est: float
    overhang_tris: int
    symmetry_x: int
    symmetry_y: int
    inv: MeshInvariants

fn fm_extract_features(&m: PolyMesh) -> MeshFeatures:
    inv := fm_mesh_invariants(m)
    nt := fm_mesh_tri_count(m)
    planar := 0
    top_area := 0.0
    overhangs := 0
    t := 0
    while t < nt:
        p0 := fm_mesh_v(m, m.tris[t * 3])
        p1 := fm_mesh_v(m, m.tris[t * 3 + 1])
        p2 := fm_mesh_v(m, m.tris[t * 3 + 2])
        cr := v3_cross(v3_sub(p1, p0), v3_sub(p2, p0))
        ar := 0.5 * v3_len(cr)
        n := v3_norm(cr)
        if fmath_fabs(n.z) > 0.99 or fmath_fabs(n.x) > 0.99 or fmath_fabs(n.y) > 0.99:
            planar = planar + 1
        if n.z > 0.9:
            top_area = top_area + ar
        // Overhang > 45 deg facing down (n.z < -0.707) excluding base floor
        if n.z < -0.707 and n.z > -0.999:
            overhangs = overhangs + 1
        t = t + 1
    dims := v3_sub(inv.max_pt, inv.min_pt)
    wall := dims.x
    if dims.y < wall: wall = dims.y
    if dims.z < wall: wall = dims.z
    cen := v3_scale(v3_add(inv.min_pt, inv.max_pt), 0.5)
    sym_x := 0
    sym_y := 0
    if fmath_fabs(cen.x) < 0.01: sym_x = 1
    if fmath_fabs(cen.y) < 0.01: sym_y = 1
    return MeshFeatures(planar, top_area, wall, overhangs, sym_x, sym_y, inv)

fn fm_lint_scene(&sc: Scene, profile: string = "general") -> vector[string]:
    issues := vector[string]()
    i := 0
    while i < list_size(sc.parts):
        p := sc.parts[i]
        ft := fm_extract_features(p.mesh)
        if ft.inv.tris == 0:
            issues.push("ERR[" + p.name + "]: empty mesh (0 triangles)")
        if ft.inv.is_manifold == 0:
            issues.push("WARN[" + p.name + "]: non-manifold edges detected")
        if ft.inv.is_watertight == 0:
            issues.push("WARN[" + p.name + "]: boundary=" + to_text(ft.inv.boundary_edges) + " not watertight")
        if profile == "print" and ft.overhang_tris > 0:
            issues.push("PRINT_DFM[" + p.name + "]: " + to_text(ft.overhang_tris) + " overhang faces (>45 deg)")
        if profile == "mechanical" and ft.min_wall_est < 0.001:
            issues.push("MECH_DFM[" + p.name + "]: thin feature wall=" + fm_fmt(ft.min_wall_est, 4))
        i = i + 1
    // Pairwise assembly contact graph: INTERSECTING / CONTACT / NEAR_GAP / DISJOINT
    diag := 1.0
    i = 0
    while i < list_size(sc.parts):
        j := i + 1
        while j < list_size(sc.parts):
            cl := fm_clearance_aabb(sc.parts[i].mesh, sc.parts[j].mesh)
            if cl <= 0.0:
                issues.push("PAIR[" + sc.parts[i].name + "," + sc.parts[j].name + "]: CONTACT_OR_INTERSECTING")
            elif cl < diag * 0.001:
                issues.push("PAIR[" + sc.parts[i].name + "," + sc.parts[j].name + "]: NEAR_GAP=" + fm_fmt(cl, 5))
            j = j + 1
        i = i + 1
    return issues

// ISO hole-shaft clearance fit classifier (H7/g6 vs H7/p6 press fit)
fn fm_iso_fit_classify(hole_d: float, shaft_d: float) -> string:
    clearance := hole_d - shaft_d
    if clearance > 0.01:
        return "CLEARANCE_FREE (" + fm_fmt(clearance, 4) + ")"
    if clearance >= 0.0:
        return "SLIDING_H7g6 (" + fm_fmt(clearance, 4) + ")"
    if clearance > -0.02:
        return "TRANSITION_H7k6 (" + fm_fmt(clearance, 4) + ")"
    return "INTERFERENCE_PRESS_H7p6 (" + fm_fmt(clearance, 4) + ")"
