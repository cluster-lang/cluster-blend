// Verification suite for Cluster Forma: watertight primitives, Euler invariants, CSG booleans,
// modifiers, deforms, NURBS/Bezier, Sculta-Pipe DSL + rollback, CAD features/DFM/ISO fits,
// STL/OBJ/GLB/STEP/3MF exporters+importers, PNG rasterizer, SVG blueprint, MCP JSON-RPC.

import "std/fs"
import "../src/forma"

fn main():
    // 1. Watertight Euler invariants on all core primitives
    b := make_box(2.0, 2.0, 2.0)
    ib := fm_mesh_invariants(b)
    assert(ib.is_watertight == 1 and ib.verts == 8 and ib.tris == 12, "Box Euler invariants")
    assert(ib.volume > 7.99 and ib.volume < 8.01, "Box volume = 8")

    cyl := make_cylinder(0.5, 2.0, 16)
    ic := fm_mesh_invariants(cyl)
    assert(ic.is_watertight == 1 and ic.tris > 0, "Cylinder watertight")

    sph := make_sphere(1.0, 16, 10)
    assert(fm_mesh_invariants(sph).is_watertight == 1, "Sphere watertight")

    tor := make_torus(1.0, 0.25, 16, 8)
    it := fm_mesh_invariants(tor)
    assert(it.is_watertight == 1 and it.genus == 1, "Torus Euler genus should equal 1")

    pp := make_pipe(1.0, 0.6, 1.0, 16)
    assert(fm_mesh_invariants(pp).is_watertight == 1 and fm_mesh_invariants(pp).genus == 1, "Pipe watertight")

    gr := make_gear(10, 0.2, 0.4)
    assert(fm_mesh_invariants(gr).tris > 40, "Gear geometry generated")

    th := make_thread(0.5, 0.2, 3, 0.05, 12)
    assert(fm_mesh_invariants(th).is_watertight == 1, "Thread watertight")
    put "PASS: watertight primitives + Euler genus"

    // 2. CSG Booleans + Modifiers + Deforms + NURBS
    cut_box := fm_bool_op(make_box(4.0, 2.0, 0.5), make_cylinder(0.5, 2.0, 16), 1)
    icut := fm_mesh_invariants(cut_box)
    assert(icut.tris > 12 and icut.volume < 4.0, "CSG cut removes central volume")

    sub := fm_subsurf(make_box(1.0, 1.0, 1.0), 1)
    assert(fm_mesh_tri_count(sub) == 48, "1-level quad-tri subdivision yields 48 tris")

    fm_deform_twist(sub, 45.0)
    fm_deform_taper(sub, 0.2)
    bez := fm_eval_bezier3(v3(0.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(1.0, 1.0, 0.0), v3(1.0, 0.0, 0.0), 0.5)
    assert(bez.x > 0.49 and bez.x < 0.51, "Bezier midpoint check")
    put "PASS: CSG booleans + subsurf + deform + bezier"

    // 3. Sculta-Pipe DSL + transactional rollback + features/lint/ISO fit
    sc := fm_scene_new()
    script := "units(\"mm\")\nflange = box(4, 2, 0.4) | mat(\"steel\", color=(0.6,0.7,0.8), metallic=0.9) | cut(cyl(0.4, 1.0), at=[(0,0,0), (1,0,0)]) | bevel(0.02)\ncap = cyl(0.3, 0.2) | on(flange)\nsection(flange, 0.0)\nclearance(flange, cap)\n"
    obs := fm_eval_script(sc, script, 1)
    assert(obs.ok == 1 and obs.section_hits > 0 and list_size(sc.parts) == 2, "Sculta-Pipe eval succeeded")

    // Transactional rollback on invalid statement
    bad := fm_eval_script(sc, "broken = bogus_prim(1,2)", 1)
    assert(bad.ok == 0 and list_size(sc.parts) == 2, "Failed eval rolled back scene cleanly")

    ft := fm_extract_features(sc.parts[0].mesh)
    assert(ft.planar_faces >= 1 and ft.inv.tris > 0, "Feature extraction works")
    assert(string_contains(fm_iso_fit_classify(10.005, 10.000), "SLIDING") == 1, "ISO fit classifier")
    put "PASS: Sculta-Pipe DSL + rollback + features + ISO fit"

    // 4. Exporters / Importers (.stl, .obj, .glb, .step, .3mf, .png, .svg)
    stl_p := "/tmp/fm_test_part.stl"
    obj_p := "/tmp/fm_test_part.obj"
    fm_export_path(sc, stl_p, 0)
    stl_m := fm_import_path(stl_p)
    assert(fm_mesh_tri_count(stl_m) == fm_mesh_tri_count(sc.parts[1].mesh), "Binary STL roundtrip tri count (active last_part)")
    fm_export_path(sc, obj_p, 0)
    obj_m := fm_import_path(obj_p)
    assert(fm_mesh_tri_count(obj_m) == fm_mesh_tri_count(sc.parts[1].mesh), "OBJ roundtrip tri count (active last_part)")
    remove_file(stl_p)
    remove_file(obj_p)

    glb := fm_export_glb(sc.parts[0].mesh, "mm")
    assert(glb[0] == 103 and glb[1] == 108 and glb[2] == 84 and glb[3] == 70, "GLB magic header 'glTF'")
    step_s := fm_export_step(sc.parts[0].mesh, "mm")
    assert(string_contains(step_s, "ISO-10303-21") == 1, "STEP ISO-10303-21 header")
    xml_3mf := fm_export_3mf_xml(sc.parts[0].mesh, "mm")
    assert(string_contains(xml_3mf, "millimeter") == 1, "3MF unit header")

    png := fm_render_png_bytes(sc, 64, "quad", 1)
    assert(png[0] == 137 and png[1] == 80 and png[2] == 78 and png[3] == 71, "PNG signature magic")
    svg := fm_draw_svg(sc, 1)
    assert(string_contains(svg, "<svg") == 1 and string_contains(svg, "VIEW: iso") == 1, "SVG blueprint views")
    put "PASS: STL/OBJ roundtrip + GLB/STEP/3MF + PNG rasterizer + SVG blueprint"

    // 5. MCP JSON-RPC tool calls
    sc_mcp := fm_scene_new()
    r1 := fm_mcp_handle_request(sc_mcp, "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"eval\",\"arguments\":{\"code\":\"p = box(2,2,2)\"}}}")
    assert(string_contains(r1, "active=p") == 1, "MCP eval tool response")
    r2 := fm_mcp_handle_request(sc_mcp, "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"tx\",\"arguments\":{\"action\":\"reset\"}}}")
    assert(string_contains(r2, "reset=1") == 1 and list_size(sc_mcp.parts) == 0, "MCP tx reset tool")
    put "ALL_CLUSTER_FORMA_TESTS=PASS"
