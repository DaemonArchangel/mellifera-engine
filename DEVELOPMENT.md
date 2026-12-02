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

## 2026-12-02 — Native platform probe validated

- Probe and CI: ad9cb21d5ba02d213494928b121efddd10755f94.
- Initial CI failed at main.c:69: implicit declaration of htonl. Fixed by including arpa/inet.h in 0180fb0ffee39f95d79f2eb052dada9754bd01b7.
- Owner supplied xof-probe.log for that corrected revision. All eight checks passed: SD log, 64-bit pointers, SD read/write, monotonic clock, pthread create/join, BSD socket initialization (0x00000000), UDP loopback bind, A input. Core failures 0; exit requested; failures 0.
- This validates basic native services only; no packet exchange, graphics, audio, engine or gameplay validated. Clock settings are not recorded by the probe.
- Next step: native platform graphics/audio probe and upstream dependency audit. Upstream engine input/permission remains unresolved. No engine code imported.

