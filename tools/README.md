# Upstream compilation and runtime diagnostics

Use a legally authorized checkout of the pinned upstream revision 9f9a2053b7a449ec8389c3eeaad693aa113396ec. The diagnostic scripts apply narrow adaptations in place; always use a fresh disposable checkout, never your working source tree. CI runs the original 20-unit gate, complete Tier0/Tier1 coverage, combined links and temporary NRO packaging; only logs are uploaded. No upstream binary is distributed.

## Local runtime probe (authorized use only)

Requires devkitPro devkitA64, libnx, switch-sdl2, Python 3, Git and Bash with realpath, and elf2nro on PATH. On Windows use the devkitPro MSYS2 environment; compatibility with that environment is not yet tested. From the Hidden-Engine repository root, with a fresh authorized pinned checkout at /path/to/source:

```bash
HIDDEN_ENGINE_AUTHORIZED_LOCAL_NRO=1 bash tools/upstream-tier-coverage.sh /path/to/source ./local-diagnostics combined /path/to/private/hidden-engine-foundation-runtime.nro
```

Choose a local output path outside the repository; the script rejects export inside GitHub Actions and copies only after all link checks succeed. Do not redistribute the resulting binary without permission. The log-only CI packaging gate does not execute the NRO. If authorized to run it, place it at sdmc:/switch/hidden-engine-foundation-runtime/hidden-engine-foundation-runtime.nro, run through title override at stock clocks, press + after results, and retain hidden-engine-foundation-runtime.log in that directory. Each stage is flushed before execution to narrow crashes. Eight tests exercise actual linked upstream atomic APIs, CRC, CUtlBuffer, command line, timer/sleep, UTC, local interfaces and static module lifecycle. Thread creation, full engine initialization and other subsystems are not covered. If no authorized checkout is available, keep using the original Hidden-Engine services probe instead.

## Private CI hardware testing

The owner requests centralized builds in the private Hidden-Engine repository. On successful combined builds the workflow retains the foundation runtime NRO as the private artifact `hidden-engine-foundation-runtime` for seven days; no local toolchain needed. Export is gated on repository privacy. Extract `hidden-engine-foundation-runtime.nro` into sdmc:/switch/hidden-engine-foundation-runtime/, run at stock clocks via title override, press + after results, and return `hidden-engine-foundation-runtime.log`. Existing local build instructions remain optional. Licensing review is deferred, not resolved; do not publish public release assets.

## Filesystem runtime test

After a successful filesystem-combined job, download the private artifact hidden-engine-filesystem-runtime. Place NRO in sdmc:/switch/hidden-engine-filesystem-runtime/ and launch via title override at stock clocks. Return hidden-engine-filesystem-runtime.log even if a crash occurs. If a crash leaves hidden-engine-fs-fixture.bin in that directory, remove just that generated test fixture before retrying. Synchronous -noasync first; no game assets, no async/VPK claims.

Revision 2: delete only the old generated hidden-engine-fs-fixture.bin in the test directory before retrying. The probe now checks exact path resolution, absolute reads and empty search lists, and logs removal and post-removal lookups separately. Return the log even on crash; if possible retain the crash screen or Atmosphere report.
