# XOF Engine — development and handoff

## 2026-12-02 — Engine selection

The owner explicitly prefers nillerusr/source-engine. XOF is a port of that implementation, not a new engine written from scratch. SENX is retired. Hidden-NX remains first priority. Target Switch OLED, native Horizon/Atmosphere, AArch64, stock clocks. No Android compatibility layer as final target.

Upstream: https://github.com/nillerusr/source-engine (Waf, existing ARM/64-bit and OpenGL ES paths). Technical references: https://github.com/NaGaa95/hl2_nx and https://github.com/NaGaa95/css_nx. The upstream README acknowledges leaked Valve source; permission to use and redistribute engine code is not established. Keep XOF private; do not vendor or publish proprietary sources/assets without authorization. A private repository is not a license.

## Bring-up gates (pending)

1. Verify an authorized upstream source revision and its submodules; establish a reproducible desktop HL2MP baseline using the existing Waf configuration.
2. Add native Horizon Waf target with devkitA64/libnx, target CPU/OS defines, dependency audit and platform probes. Keep unmodified upstream build as regression reference.
3. Adapt tier0/tier1, filesystem, timers, threading, sockets, module registry; audit external libraries and ARM64 assumptions. Decide static registration vs NRO modules based on actual linking/ABI results.
4. Bring up SDL2 input/audio and Mesa GL/GLES, then verify shader translator support and real frame presentation. Retain ELF, linker map and startup logs.
5. Load a stock HL2MP map, spawn, test physics, audio, game logic, and LAN. Do not substitute permanent gameplay stubs for working implementations.
6. Integrate Hidden: Rebuild client/server, compare SDK interfaces and vtables, validate both roles, bots, camouflage and Beta 4b content. Use legitimately obtained assets externally.
7. Profile CPU/GPU frame timings and memory on stock clocks; 60 FPS is a goal, not a guarantee.

No engine code, CI build, or hardware test exists yet. Next milestone is an upstream dependency audit and native platform build probe. Keep all technical findings and exact failures recorded here.
