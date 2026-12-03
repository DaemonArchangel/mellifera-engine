# Upstream compilation and runtime diagnostics

**Current policy (2026-12-03):** Mellifera Engine is public. Public CI continues all compilation, linkage and temporary packaging checks, but upstream-linked test NRO uploads are skipped by existing private-repository guards. The private CI hardware instructions below are historical and apply only to an authorized private build environment. Earlier artifacts may still be accessible following the visibility change; review and remove retained upstream-linked runtime artifacts before treating them as private. No new private test repository has been created. A private authorized build runner/repository or an authorized local build is needed for the next hardware-test binary unless a redistribution decision is made.

Use a legally authorized checkout of the pinned upstream revision 9f9a2053b7a449ec8389c3eeaad693aa113396ec. The diagnostic scripts apply narrow adaptations in place; always use a fresh disposable checkout, never your working source tree. CI runs the original 20-unit gate, complete Tier0/Tier1 coverage, combined links and temporary NRO packaging; only logs are uploaded. No upstream binary is distributed.

## Local runtime probe (authorized use only)

Requires devkitPro devkitA64, libnx, switch-sdl2, Python 3, Git and Bash with realpath, and elf2nro on PATH. On Windows use the devkitPro MSYS2 environment; compatibility with that environment is not yet tested. From the Mellifera Engine repository root, with a fresh authorized pinned checkout at /path/to/source:

```bash
MELLIFERA_ENGINE_AUTHORIZED_LOCAL_NRO=1 bash tools/upstream-tier-coverage.sh /path/to/source ./local-diagnostics combined /path/to/private/mellifera-engine-foundation-runtime.nro
```

Choose a local output path outside the repository; the script rejects upstream-linked exports in public GitHub Actions and copies only after all link checks succeed. Do not redistribute the resulting binary without permission. The log-only CI packaging gate does not execute the NRO. If authorized to run it, place it at sdmc:/switch/mellifera-engine-foundation-runtime/mellifera-engine-foundation-runtime.nro, run through title override at stock clocks, press + after results, and retain mellifera-engine-foundation-runtime.log in that directory. Each stage is flushed before execution to narrow crashes. Eight tests exercise actual linked upstream atomic APIs, CRC, CUtlBuffer, command line, timer/sleep, UTC, local interfaces and static module lifecycle. Thread creation, full engine initialization and other subsystems are not covered. If no authorized checkout is available, keep using the original Mellifera Engine services probe instead.

## Private CI hardware testing

The owner requests centralized builds in the private Mellifera Engine repository. On successful combined builds the workflow retains the foundation runtime NRO as the private artifact `mellifera-engine-foundation-runtime` for seven days; no local toolchain needed. Export is gated on repository privacy. Extract `mellifera-engine-foundation-runtime.nro` into sdmc:/switch/mellifera-engine-foundation-runtime/, run at stock clocks via title override, press + after results, and return `mellifera-engine-foundation-runtime.log`. Existing local build instructions remain optional. Licensing review is deferred, not resolved; do not publish public release assets.

## Filesystem runtime test

After a successful filesystem-combined job, download the private artifact mellifera-engine-filesystem-runtime. Place NRO in sdmc:/switch/mellifera-engine-filesystem-runtime/ and launch via title override at stock clocks. Return mellifera-engine-filesystem-runtime.log even if a crash occurs. If a crash leaves mellifera-engine-fs-fixture.bin in that directory, remove just that generated test fixture before retrying. Synchronous -noasync first; no game assets, no async/VPK claims.

Revision 2: delete only the old generated mellifera-engine-fs-fixture.bin in the test directory before retrying. The probe now checks exact path resolution, absolute reads and empty search lists, and logs removal and post-removal lookups separately. Return the log even on crash; if possible retain the crash screen or Atmosphere report.

## Async and VPK hardware tests

From successful filesystem-combined job, download private artifact mellifera-engine-asset-runtime. Extract mellifera-engine-async-runtime.nro to sdmc:/switch/mellifera-engine-async-runtime/ and mellifera-engine-vpk-runtime.nro to sdmc:/switch/mellifera-engine-vpk-runtime/. Launch separately via title override at stock clocks, VPK first to isolate archive behavior. Press + to exit after each; return both same-named .log files even on failure. On retry after crash remove only generated mellifera-vpk-fixture_dir.vpk, mellifera-vpk-fixture_000.vpk or mellifera-async-fixture.bin in their respective test folders. No game assets needed.

## BSP pack-lump hardware test

Download private artifact mellifera-engine-bsp-runtime from successful filesystem-combined CI. Place mellifera-engine-bsp-runtime.nro in sdmc:/switch/mellifera-engine-bsp-runtime/. Run at stock clocks via title override, press + at completion and return mellifera-engine-bsp-runtime.log. If it crashes, retain crash report and delete only generated mellifera-bsp-a.bsp and mellifera-bsp-b.bsp from that directory before retry. No actual game maps needed. These are intentionally non-playable BSP pack-lump containers.
