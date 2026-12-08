// Forma MCP Server (`sculta-mcp`: 4 tools: eval, inspect, tx, export) + HTTP/1.1 Headless Server
// Translated from crates/sculta-mcp/src/main.rs + crates/sculta-server/src/main.rs

import "std/fs"
import "std/json"
import "std/http"
import "std/net"
import "math3d"
import "mesh"
import "cad_dfm"
import "export_import"
import "render_draw"
import "dsl"

extern fn fgets(buf: ptr, n: int, stream: ptr) -> ptr
extern fn fdopen(fd: int, mode: ptr) -> ptr

fn _fm_base64_encode(&data: vector[int]) -> string:
    tbl := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    out := ""
    n := list_size(data)
    i := 0
    while i < n:
        b0 := data[i] & 255
        b1 := 0
        b2 := 0
        has1 := 0
        has2 := 0
        if i + 1 < n:
            b1 = data[i + 1] & 255
            has1 = 1
        if i + 2 < n:
            b2 = data[i + 2] & 255
            has2 = 1
        tr := (b0 << 16) | (b1 << 8) | b2
        out = out + chr(byte_at(tbl, (tr >> 18) & 63))
        out = out + chr(byte_at(tbl, (tr >> 12) & 63))
        if has1 == 1:
            out = out + chr(byte_at(tbl, (tr >> 6) & 63))
        else:
            out = out + "="
        if has2 == 1:
            out = out + chr(byte_at(tbl, tr & 63))
        else:
            out = out + "="
        i = i + 3
    return out

fn fm_mcp_handle_request(&sc: Scene, raw: string) -> string:
    method := json_find_str(raw, "method")
    id_str := "1"
    id_v := json_find_int(raw, "id")
    if id_v > 0:
        id_str = to_text(id_v)

    if method == "initialize":
        return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"cluster-forma-mcp\",\"version\":\"0.4.6\"}}}"

    if method == "tools/list":
        spec := fm_spec_pipe()
        tools := "[{\"name\":\"eval\",\"description\":" + json_quote(spec) + ",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"code\":{\"type\":\"string\"},\"strict\":{\"type\":\"boolean\"}},\"required\":[\"code\"]}},{\"name\":\"inspect\",\"description\":\"Scene invariants, features, and DFM lint.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"part\":{\"type\":\"string\"},\"lint\":{\"type\":\"boolean\"}}}},{\"name\":\"tx\",\"description\":\"Scene snapshot transactions (checkpoint|rollback|undo|reset).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"action\":{\"type\":\"string\"}},\"required\":[\"action\"]}},{\"name\":\"export\",\"description\":\"Export mesh/render (.glb,.stl,.obj,.step,.3mf,.png,.svg).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"}},\"required\":[\"path\"]}}]"
        return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"tools\":" + tools + "}}"

    if method == "tools/call":
        tname := json_find_str(raw, "name")
        if tname == "eval":
            code := json_find_str(raw, "code")
            strict := 1
            if string_contains(raw, "\"strict\":false") == 1:
                strict = 0
            obs := fm_eval_script(sc, code, strict)
            if obs.ok == 1:
                return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":" + json_quote(obs.summary) + "}]}}"
            return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"isError\":true,\"content\":[{\"type\":\"text\",\"text\":" + json_quote(obs.err) + "}]}}"

        if tname == "inspect":
            pname := json_find_str(raw, "part")
            if len(pname) == 0: pname = sc.last_part
            idx := fm_scene_find_idx(sc, pname)
            if idx < 0:
                return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"no parts in scene\"}]}}"
            ft := fm_extract_features(sc.parts[idx].mesh)
            msg := "part=" + pname + " verts=" + to_text(ft.inv.verts) + " tris=" + to_text(ft.inv.tris) + " vol=" + fm_fmt(ft.inv.volume, 4) + " planar=" + to_text(ft.planar_faces) + " genus=" + to_text(ft.inv.genus)
            return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":" + json_quote(msg) + "}]}}"

        if tname == "tx":
            act := json_find_str(raw, "action")
            msg := "ok"
            if act == "checkpoint":
                cid := fm_scene_checkpoint(sc)
                msg = "checkpoint=" + to_text(cid)
            elif act == "rollback":
                r := fm_scene_rollback(sc)
                msg = "rollback=" + to_text(r)
            elif act == "undo":
                r := fm_scene_undo(sc)
                msg = "undo=" + to_text(r)
            elif act == "reset":
                fm_scene_reset(sc)
                msg = "reset=1"
            return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":" + json_quote(msg) + "}]}}"

        if tname == "export":
            path := json_find_str(raw, "path")
            if len(path) == 0: path = "out.glb"
            if _fm_ends_with(path, ".png") == 1:
                png := fm_render_png_bytes(sc, 128, "quad", 1)
                file_write_bytes(path, png)
                b64 := _fm_base64_encode(png)
                return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"image\",\"data\":" + json_quote(b64) + ",\"mimeType\":\"image/png\"}]}}"
            elif _fm_ends_with(path, ".svg") == 1:
                write_text(path, fm_draw_svg(sc, 1))
            else:
                fm_export_path(sc, path, 1)
            return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":" + json_quote("exported " + path) + "}]}}"

    return "{\"jsonrpc\":\"2.0\",\"id\":" + id_str + ",\"result\":{}}"

fn fm_mcp_stdio_loop():
    sc := fm_scene_new()
    unsafe:
        sin := fdopen(0, str_cstr("r"))
        if sin == null:
            return
        buf := mem_alloc(32768)
        while fgets(buf, 32760, sin) != null:
            line := cstr_to_str(buf)
            t := _dsl_trim(line)
            if len(t) > 0:
                put fm_mcp_handle_request(sc, t)

fn fm_serve_http(port: int = 8085, max_requests: int = 0):
    sc := fm_scene_new()
    lfd := tcp_listen(port)
    if lfd < 0:
        put "ERR: failed to listen on port " + to_text(port)
        return
    put "cluster-forma server listening on http://127.0.0.1:" + to_text(port)
    handled := 0
    while max_requests == 0 or handled < max_requests:
        cfd := tcp_accept(lfd)
        if cfd >= 0:
            raw := tcp_read(cfd, 32768)
            if len(raw) > 0:
                req := http_parse_request(raw)
                resp := ""
                if req.path == "/health":
                    resp = http_build_response(200, "application/json", "{\"status\":\"ok\",\"engine\":\"cluster-forma\"}", 0)
                elif req.path == "/eval":
                    code := json_find_str(req.body, "code")
                    obs := fm_eval_script(sc, code, 1)
                    if obs.ok == 1:
                        resp = http_build_response(200, "application/json", "{\"ok\":true,\"summary\":" + json_quote(obs.summary) + "}", 0)
                    else:
                        resp = http_build_response(400, "application/json", "{\"ok\":false,\"error\":" + json_quote(obs.err) + "}", 0)
                elif req.path == "/lint":
                    iss := fm_lint_scene(sc, "general")
                    resp = http_build_response(200, "application/json", "{\"issues\":" + to_text(list_size(iss)) + "}", 0)
                else:
                    resp = http_build_response(200, "text/plain", "cluster-forma HTTP API (/health, /eval, /lint)", 0)
                tcp_write(cfd, resp)
            tcp_close(cfd)
            handled = handled + 1
    tcp_close(lfd)
