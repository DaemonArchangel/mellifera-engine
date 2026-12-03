# Native SDL2 / GLES2 / audio test

Install artifact mellifera-engine-av-probe.nro at sdmc:/switch/mellifera-engine-av-probe/mellifera-engine-av-probe.nro. Launch in full-memory title mode at stock clocks. Expect red for ~3 seconds, green for ~3 seconds, a quiet two-second 440 Hz tone at startup, then auto-exit. Return mellifera-engine-av-probe.log from same directory; report colors and whether tone was audible. This is not an engine, shader, physics or GPU performance test. Frame timings include CPU, swap and readback. Audio queue drain is not proof of audible sound. Toolchain/packages float until validated and pinned.

Upstream audit: nillerusr wscript has Linux/Android/Windows/Darwin/BSD branches, TOGLES and SDL2 options, ARM/aarch64 flags. .gitmodules references source-thirdparty, source-physics (ivp), source-engine-libs. No Horizon branch was identified in root wscript; audit native link dependencies before an actual engine build. No proprietary source imported.
