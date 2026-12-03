# Mellifera Engine native platform probe

Independent libnx smoke test; no Source Engine code, shaders, assets or SENX involved.

Download mellifera-engine-probe from the successful Mellifera Engine native platform probe Actions run. Extract mellifera-engine-probe.nro to sdmc:/switch/mellifera-engine-probe/mellifera-engine-probe.nro. Launch through full-memory homebrew title override. Use stock clocks. Press A then +. Return sdmc:/switch/mellifera-engine-probe/mellifera-engine-probe.log and report any freeze or crash. No Internet connection needed for the UDP loopback bind check.

Tests: SD log and file round trip, 64-bit pointer width, monotonic timer, pthread create/join, BSD socket service, local UDP bind, A input. This does not validate Source Engine, Mesa, audio, gameplay or network traffic. The toolchain container is initially floating; CI records compiler and binary hash; pin a validated image digest later. CI and hardware tests pending.
