# Module factory registry

Original XOF platform code, testing explicit module-scoped factory dispatch and C++ virtual calls. The two test factories implement invented XofProbe001 interfaces, not Valve interfaces. This is not a dynamic loader, a Waf engine target, or an ABI compatibility test for actual Source modules.

Once both Actions jobs pass, place xof-module-probe.nro at sdmc:/switch/xof-module-probe/xof-module-probe.nro. Launch in full-memory mode, expect 10 PASS checks and zero failures, press +, return xof-module-probe.log. The registry is intended for startup registration; concurrent mutation and real module lifecycle are not yet supported.
