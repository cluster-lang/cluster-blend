// Cluster Forma CLI — Pure Cluster Translation of wrong-nebula/forma (Sculta 3D Polyhedral Modeling Engine)
// Subcommands: eval, lint, render, draw, inspect, convert, fit, spec, mcp, serve, version, --help

import "std/fs"
import "math3d"
import "mesh"
import "primitives"
import "ops"
import "cad_dfm"
import "export_import"
import "render_draw"
import "dsl"
import "server_mcp"

fn fm_print_help():
    put "cluster-forma 0.4.6 — Pure Cluster 3D Polyhedral CAD/Mesh Engine & Sculta-Pipe DSL"
    put ""
    put "USAGE: cluster-forma <command> [options]"
    put "  eval [--scene] [--unit m|mm|cm|um|in|ft] [--strict|--no-strict] [--critique] [--out FILE] [--render PNG] [--view quad|front|back|right|left|top|iso] [--size 256] [--draw SVG] <script.sculta>"
    put "  lint [--profile general|mechanical|print] <script.sculta>"
    put "  render [--scene] [--view quad|iso|...] [--size 256] --out <preview.png> <script.sculta>"
    put "  draw [--scene] --out <blueprint.svg> <script.sculta>"
    put "  inspect <mesh.(stl|obj)>"
    put "  convert <in.(stl|obj)> <out.(glb|stl|obj|step|3mf)>"
    put "  fit <hole_diam> <shaft_diam>"
    put "  spec [--gbnf]"
    put "  mcp"
    put "  serve [--port 8085]"

fn _fm_arg_val(&args: vector[string], flag: string, flag2: string, dflt: string) -> string:
    i := 0
    while i + 1 < list_size(args):
        if args[i] == flag or (len(flag2) > 0 and args[i] == flag2):
            return args[i + 1]
        i = i + 1
    return dflt

fn _fm_has_flag(&args: vector[string], flag: string) -> int:
    i := 0
    while i < list_size(args):
        if args[i] == flag:
            return 1
        i = i + 1
    return 0

fn _fm_find_input_file(&args: vector[string]) -> string:
    n := list_size(args)
    if n == 0:
        return ""
    // Return last arg that isn't a flag or flag value
    skip_next := 0
    cand := ""
    i := 0
    while i < n:
        if skip_next == 1:
            skip_next = 0
        else:
            a := args[i]
            if a == "--out" or a == "-o" or a == "--render" or a == "--draw" or a == "--view" or a == "--size" or a == "--unit" or a == "-u" or a == "--profile":
                skip_next = 1
            elif len(a) > 0 and byte_at(a, 0) != 45:
                cand = a
        i = i + 1
    return cand

fn main():
    argc := sys_argc()
    if argc < 1:
        fm_print_help()
        sys_exit(0)
    cmd := sys_arg(0)
    args := vector[string]()
    ai := 1
    while ai < argc:
        args.push(sys_arg(ai))
        ai = ai + 1

    if cmd == "--help" or cmd == "-h" or cmd == "help":
        fm_print_help()
        sys_exit(0)
    if cmd == "--version" or cmd == "-V" or cmd == "-v" or cmd == "version":
        put "cluster-forma 0.4.6"
        sys_exit(0)

    if cmd == "spec":
        if _fm_has_flag(args, "--gbnf") == 1:
            put fm_spec_gbnf()
        else:
            put fm_spec_pipe()
        sys_exit(0)

    if cmd == "fit":
        if list_size(args) < 2:
            put "ERR: usage: cluster-forma fit <hole> <shaft>"
            sys_exit(2)
        put fm_iso_fit_classify(fm_parse_float(args[0], 10.0), fm_parse_float(args[1], 10.0))
        sys_exit(0)

    if cmd == "inspect":
        inp := _fm_find_input_file(args)
        if len(inp) == 0 or path_exists(inp) != 1:
            put "ERR: file not found: " + inp
            sys_exit(1)
        m := fm_import_path(inp)
        ft := fm_extract_features(m)
        put "mesh=" + inp + " verts=" + to_text(ft.inv.verts) + " tris=" + to_text(ft.inv.tris) + " watertight=" + to_text(ft.inv.is_watertight) + " genus=" + to_text(ft.inv.genus) + " vol=" + fm_fmt(ft.inv.volume, 5) + " area=" + fm_fmt(ft.inv.surface_area, 5) + " planar_faces=" + to_text(ft.planar_faces)
        sys_exit(0)

    if cmd == "convert":
        if list_size(args) < 2:
            put "ERR: usage: cluster-forma convert <in> <out>"
            sys_exit(2)
        m := fm_import_path(args[0])
        sc := fm_scene_new()
        fm_scene_upsert(sc, "part", m)
        rc := fm_export_path(sc, args[1], 1)
        if rc < 0:
            put "ERR: unsupported export extension: " + args[1]
            sys_exit(1)
        put "Converted " + args[0] + " -> " + args[1]
        sys_exit(0)

    if cmd == "mcp":
        fm_mcp_stdio_loop()
        sys_exit(0)

    if cmd == "serve":
        port := to_int(_fm_arg_val(args, "--port", "-p", "8085"))
        fm_serve_http(port, 0)
        sys_exit(0)

    if cmd == "eval" or cmd == "lint" or cmd == "render" or cmd == "draw":
        inp := _fm_find_input_file(args)
        if len(inp) == 0 or path_exists(inp) != 1:
            put "ERR: script file not found: " + inp
            sys_exit(1)
        src := read_text(inp)
        sc := fm_scene_new()
        u := _fm_arg_val(args, "--unit", "-u", "")
        if len(u) > 0: sc.unit = fm_unit_norm(u)
        strict := 1
        if _fm_has_flag(args, "--no-strict") == 1: strict = 0

        obs := fm_eval_script(sc, src, strict)
        if obs.ok == 0:
            put "ERR: " + obs.err
            sys_exit(3)
        put obs.summary

        if cmd == "lint" or _fm_has_flag(args, "--critique") == 1:
            prof := _fm_arg_val(args, "--profile", "", "general")
            iss := fm_lint_scene(sc, prof)
            i := 0
            while i < list_size(iss):
                put iss[i]
                i = i + 1

        all_parts := _fm_has_flag(args, "--scene")
        out_p := _fm_arg_val(args, "--out", "-o", "")
        ren_p := _fm_arg_val(args, "--render", "", "")
        drw_p := _fm_arg_val(args, "--draw", "", "")
        view := _fm_arg_val(args, "--view", "", "quad")
        sz := to_int(_fm_arg_val(args, "--size", "", "256"))

        if cmd == "render" and len(out_p) > 0:
            fm_render_png_file(sc, out_p, sz, view, all_parts)
        elif cmd == "draw" and len(out_p) > 0:
            write_text(out_p, fm_draw_svg(sc, all_parts))
        elif len(out_p) > 0:
            fm_export_path(sc, out_p, all_parts)

        if len(ren_p) > 0:
            fm_render_png_file(sc, ren_p, sz, view, all_parts)
        if len(drw_p) > 0:
            write_text(drw_p, fm_draw_svg(sc, all_parts))
        sys_exit(0)

    put "ERR: unknown command '" + cmd + "'"
    sys_exit(2)
