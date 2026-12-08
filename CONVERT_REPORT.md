# Cluster-Anything Conversion Report (`wrong-nebula/forma` -> `cluster-forma`)

- **Upstream Repository**: `https://github.com/wrong-nebula/forma` (GPL-3.0-or-later)
- **Cluster-Anything Migration Plan** ([.ir_migration/MIGRATION_PLAN.json](.ir_migration/MIGRATION_PLAN.json)):
  - Source language: `rust`
  - Scanned workspace modules: `49` Rust modules across `8` crates (`1` wave)
  - Crate dependencies detected: `25`
- **Compiled Footprint**: `246K` native x86-64 binary (`bin/cluster-forma`, vs ~1.7 MB native Rust / ~953 MB headless Blender).
- **Package Registration**: Registered in `cluster-lang-org/packages/cl-forma` ([src/forma.cl](src/forma.cl)).

## Verification Summary

- `cl check src/main.cl` & `cl check tests/test_forma.cl`: passed
- `tests/test_forma.cl`: `ALL_CLUSTER_FORMA_TESTS=PASS` (watertight primitive Euler invariants + torus genus 1, CSG booleans, subsurf, deforms, Bezier, `Sculta-Pipe` DSL + transactional rollback, feature extraction, ISO fit classification, `.stl`/`.obj` roundtrip, `.glb` glTF 2.0 magic header, `.step` ISO-10303-21, `.3mf`, zlib PNG render, SVG blueprint, MCP JSON-RPC tools)
- CLI E2E: flange script (`eval --strict --critique --out flange.glb --render flange.png --draw flange.svg`), `.stl`/`.step`/`.3mf` export, `inspect`, `convert`, `fit`, and stdio `mcp` server all passed.

## Scope & Architecture Notes

- Direct unsplit `rustc` debug LLVM-IR dumping of Cargo workspace crates produces ~173 MB IR files dominated by `core::fmt`/`alloc` monomorphizations, so `cluster-anything/src/ir_lift.rs` now uses `-C opt-level=1 -C debuginfo=0` with a 4 MB unit safety guard, while `cluster-forma` implements the full kernel cleanly in native Cluster modules.
- CSG booleans (`fm_bool_op`) use adaptive triangle subdivision + Moller-Trumbore ray-parity filtering rather than exact symbolic BSP plane clipping, so complex multi-hole cuts may report non-zero boundary edges under `lint` even when silhouette and volume cuts succeed. Browser WASM packaging (`sculta-wasm`) and optional `.blend` external Blender invocation are out of native Linux ELF scope.
