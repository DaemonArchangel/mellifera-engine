# Module factory registry

Original Mellifera Engine platform code, testing explicit module-scoped factory dispatch and C++ virtual calls. The two test factories implement invented XofProbe001 interfaces, not Valve interfaces. This is not a dynamic loader, a Waf engine target, or an ABI compatibility test for actual Source modules.

Once both Actions jobs pass, place mellifera-engine-module-probe.nro at sdmc:/switch/mellifera-engine-module-probe/mellifera-engine-module-probe.nro. Launch in full-memory mode, expect 10 PASS checks and zero failures, press +, return mellifera-engine-module-probe.log. The registry is intended for startup registration; concurrent mutation and real module lifecycle are not yet supported.
