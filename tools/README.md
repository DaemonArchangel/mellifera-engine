# Upstream compilation and runtime diagnostics

**Current policy (2026-12-03):** The repository is public. At the owner's explicit direction, successful CI runtime NROs are uploaded as ordinary downloadable artifacts with seven-day retention; no repository-visibility guard, encryption or local compilation requirement. Licensing remains unresolved. These artifacts are diagnostics, not a complete playable engine release.

Use a legally authorized checkout of the pinned upstream revision 9f9a2053b7a449ec8389c3eeaad693aa113396ec. The diagnostic scripts apply narrow adaptations in place; always use a fresh disposable checkout, never your working source tree. CI runs the original 20-unit gate, complete Tier0/Tier1 coverage, combined links, subsystem diagnostics and NRO packaging; successful runtime tests and diagnostic logs are uploaded.

## Local runtime probe (authorized use only)

Requires devkitPro devkitA64, libnx, switch-sdl2, Python 3, Git and Bash with realpath, and elf2nro on PATH. On Windows use the devkitPro MSYS2 environment; compatibility with that environment is not yet tested. From the Mellifera Engine repository root, with a fresh authorized pinned checkout at /path/to/source:

```bash
MELLIFERA_ENGINE_AUTHORIZED_LOCAL_NRO=1 bash tools/upstream-tier-coverage.sh /path/to/source ./local-diagnostics combined /path/to/private/mellifera-engine-foundation-runtime.nro
```

Choose a local output path outside the repository; the script copies only after successful gating checks. Do not redistribute the resulting binary without permission. The log-only CI packaging gate does not execute the NRO. If authorized to run it, place it at sdmc:/switch/mellifera-engine-foundation-runtime/mellifera-engine-foundation-runtime.nro, run through title override at stock clocks, press + after results, and retain mellifera-engine-foundation-runtime.log in that directory. Each stage is flushed before execution to narrow crashes. Eight tests exercise actual linked upstream atomic APIs, CRC, CUtlBuffer, command line, timer/sleep, UTC, local interfaces and static module lifecycle. Thread creation, full engine initialization and other subsystems are not covered. If no authorized checkout is available, keep using the original Mellifera Engine services probe instead.

## CI hardware testing

Centralized builds in Mellifera Engine retain runtime NROs as regular seven-day artifacts. No local toolchain is required. Extract the foundation NRO to its matching SD test directory and return the log.

## Filesystem runtime test

After a successful filesystem-combined job, download the artifact mellifera-engine-filesystem-runtime. Place NRO in sdmc:/switch/mellifera-engine-filesystem-runtime/ and launch via title override at stock clocks. Return mellifera-engine-filesystem-runtime.log even if a crash occurs. If a crash leaves mellifera-engine-fs-fixture.bin in that directory, remove just that generated test fixture before retrying. Synchronous -noasync first; no game assets, no async/VPK claims.

Revision 2: delete only the old generated mellifera-engine-fs-fixture.bin in the test directory before retrying. The probe now checks exact path resolution, absolute reads and empty search lists, and logs removal and post-removal lookups separately. Return the log even on crash; if possible retain the crash screen or Atmosphere report.

## Async and VPK hardware tests

From successful filesystem-combined job, download artifact mellifera-engine-asset-runtime. Extract mellifera-engine-async-runtime.nro to sdmc:/switch/mellifera-engine-async-runtime/ and mellifera-engine-vpk-runtime.nro to sdmc:/switch/mellifera-engine-vpk-runtime/. Launch separately via title override at stock clocks, VPK first to isolate archive behavior. Press + to exit after each; return both same-named .log files even on failure. On retry after crash remove only generated mellifera-vpk-fixture_dir.vpk, mellifera-vpk-fixture_000.vpk or mellifera-async-fixture.bin in their respective test folders. No game assets needed.

## BSP pack-lump hardware test

Download artifact mellifera-engine-bsp-runtime from successful filesystem-combined CI. Place mellifera-engine-bsp-runtime.nro in sdmc:/switch/mellifera-engine-bsp-runtime/. Run at stock clocks via title override, press + at completion and return mellifera-engine-bsp-runtime.log. If it crashes, retain crash report and delete only generated mellifera-bsp-a.bsp and mellifera-bsp-b.bsp from that directory before retry. No actual game maps needed. These are intentionally non-playable BSP pack-lump containers.

## MathLib numerical hardware test

After successful math-combined CI, download mellifera-engine-math-runtime. Extract mellifera-engine-math-runtime.nro into sdmc:/switch/mellifera-engine-math-runtime/. Launch via title override at stock clocks; press + and return mellifera-engine-math-runtime.log. The probe tests real scalar initialization, vector/matrix and quaternion operations, trigonometric reference sweep and four-lane SIMD arithmetic (16,384 repeated lane comparisons). Timings are unoptimized diagnostic observations, not a performance benchmark. No game assets needed.

## Physics compilation diagnostics

The physics workflow uses pinned engine and IVP submodule revisions and six independent Waf-derived compile targets: hk_base, hk_math, havana_constraints, ivp_compactbuilder, ivp_physics, vphysics. Logs include literal manifests, compiler flags, per-file results, archive membership and unresolved symbols. No physics NRO yet; archive compilation does not prove linkage or runtime. Existing runtime NRO uploads are unchanged.

The physics-combined matrix job builds the six physics archives together with the seven foundation/math archives, performs strict relocatable linkage and executable factory/export-closure checks. It does not yet produce a hardware NRO. Review link-summary.tsv and per-target diagnostics on failure.

Combined physics selects the current Source CPhysics_Airboat implementation used by the vehicle factory; the obsolete IVP raycast-airboat translation unit remains in standalone compilation coverage but is explicitly excluded in the combined archive. The active airboat behavior is not yet hardware-tested.

## Physics runtime hardware test

After successful physics-combined CI, download mellifera-engine-physics-runtime, extract mellifera-engine-physics-runtime.nro into sdmc:/switch/mellifera-engine-physics-runtime/. Launch via title override at stock clocks, press + after completion, return mellifera-engine-physics-runtime.log. If it crashes, retain the log and Atmosphere crash report; report if no log was created. The probe creates synthetic objects and floor geometry in memory, no game assets. Timing includes diagnostic logging and is not a performance benchmark.

Physics runtime revision 2 retains free fall and static-floor collision, then tests two dynamic spheres and a fixed constraint. Same artifact, SD path and log. Return partial logs on crash. Diagnostic thresholds are initial broad invariants rather than a cross-platform golden trace.

Physics runtime revision 3 adds generated compact collision asset serialize/deserialize round trip, ball socket and single ragdoll joint tests. Same artifact and log paths. Return crash report and partial log if execution stops. This does not test real game .PHY files or complete character ragdolls.

## Material and texture diagnostics

Five independent Waf-derived manifests (bitmap, vtf, shaderlib, materialsystem, shaderapiempty) compile against pinned engine and thirdparty checkouts. Logs only at this stage. Empty shader API is for headless material initialization tests, not a visible renderer. Subsequent linkage and actual GLES rendering are separate gates.
