# Native services probe

This NRO contains original Mellifera Engine portability support code only, not upstream Source engine code. It tests 32/64-bit and pointer atomics, pthread TLS, two workers and 100,000 increments, priority queries and temporary lower-priority adjustment/restoration, worker handle cleanup, current-core CPU sampling, UTC conversion, static symbols and module lifecycle. It does not test actual upstream Tier0/Tier1 runtime behavior.

Download the artifact mellifera-engine-services-probe from the successful Mellifera Engine native services probe workflow. Extract mellifera-engine-services-probe.nro to sdmc:/switch/mellifera-engine-services-probe/. Launch via full-memory title override, stock clocks. Wait for Failures count, press +, and return sdmc:/switch/mellifera-engine-services-probe/mellifera-engine-services-probe.log. Invalid/unavailable CPU telemetry or denied priority changes remain visible failures, not silently masked. No elevated clocks, networking or engine assets required.

Revision 2 checks priority against each thread's captured native baseline and records the raw before/after/restored values and syscall results. A bounded busy interval checks the CPU counter responds to work rather than merely returning valid-range samples.

Revision 3 queries the process priority mask and preserves special libnx pthread priorities. Ordinary priority adjustment is tested on the main thread only when the process mask permits a lower priority and restoration. A skipped ordinary priority test is inconclusive, not a pass; return the full log. No privilege or NPDM modifications are needed.
