# `cluster-forma` — Pure Cluster Translation of `wrong-nebula/forma` (`Sculta`)

A compact, native **Cluster (`.cl`)** headless 3D polyhedral CAD/mesh modeling engine, `Sculta-Pipe` DSL evaluator, zero-GPU studio PNG renderer, SVG engineering blueprint generator, DFM linter, and MCP/HTTP server compiled into a **~246 KB** native Linux ELF binary (`bin/cluster-forma`) and registered as importable package `cl-forma`.

## Architecture & Modules

| Upstream Rust (`forma` / `sculta-*`) | Cluster Module | Capabilities |
|---|---|---|
| `sculta-core/{math.rs,units.rs}` | [src/math3d.cl](src/math3d.cl) | `Vec3`, `Aabb`, Euler rotations, Moller-Trumbore ray-triangle hit, `m/mm/cm/um/in/ft` units |
| `sculta-core/{mesh.rs,invariants.rs,selector.rs,scene.rs}` | [src/mesh.cl](src/mesh.cl) | `PolyMesh`, `Material` PBR, `MeshInvariants` (Euler χ, genus, manifold/watertight, volume), semantic selectors, transactional `Scene` snapshots |
| `sculta-core/primitives.rs` | [src/primitives.cl](src/primitives.cl) | `box`, `cyl`, `cone`, `sphere`, `torus`, `pipe`, `extrude_2d`, `revolve`, `loft`, `tube`, `thread`, `gear`, `text3d` |
| `sculta-core/{ops.rs,boolean.rs,deform.rs,curves.rs,spatial.rs}` + `sculta-cad/nurbs.rs` | [src/ops.cl](src/ops.cl) | `tx/ty/tz`, `rx/ry/rz`, `scale`, `cut`/`union`/`intersect` CSG booleans, `bevel`, `shell`, `subsurf`, `decimate`, `mirror`, linear/radial patterns, `on`/`align`/`clearance`/`section`, `twist`/`taper`/`wave`, Bezier curves |
| `sculta-core/features.rs` + `sculta-cad/{cnc_dfm.rs,fits.rs}` | [src/cad_dfm.cl](src/cad_dfm.cl) | Feature extraction (planar faces, wall estimate, overhangs, symmetry), print/mech DFM lint, contact pairs, ISO H7/g6 fit classification |
| `sculta-core/{export.rs,import.rs}` + `sculta-print/export_3mf.rs` | [src/export_import.cl](src/export_import.cl) | `.stl` binary import/export, `.obj` import/export, `.glb` glTF 2.0 binary PBR export, `.step` ISO 10303-21 AP214 export, `.3mf` XML model export |
| `sculta-core/render.rs`, `draw` | [src/render_draw.cl](src/render_draw.cl) | Zero-GPU software rasterizer -> zlib PNG (`quad|front|back|right|left|top|iso`) + 1200×900 4-view dimensioned SVG blueprints |
| `sculta-lang/{lib.rs,pipeline.rs,compact.rs}` | [src/dsl.cl](src/dsl.cl) | Transactional `Sculta-Pipe` evaluator (`|`, `at=[...]`, auto-rollback) + `SPEC_PIPE` & GBNF grammar |
| `sculta-mcp` + `sculta-server` | [src/server_mcp.cl](src/server_mcp.cl) | Stdio JSON-RPC 2.0 MCP server (`eval`, `inspect`, `tx`, `export` + inline PNG base64) & HTTP/1.1 API (`/health`, `/eval`, `/lint`) |
| Package barrel & CLI | [src/forma.cl](src/forma.cl), [src/main.cl](src/main.cl) | Importable `cl-forma` library + standalone `bin/cluster-forma` CLI |

## Build & Verify

```sh
cl check src/main.cl
cl check tests/test_forma.cl
cl build src/main.cl -O2 -o bin/cluster-forma
cl build tests/test_forma.cl -o /tmp/test_forma.out && /tmp/test_forma.out
```

Licensed under `GPL-3.0-or-later` matching upstream `wrong-nebula/forma`. See [CONVERT_REPORT.md](CONVERT_REPORT.md) for migration details.
