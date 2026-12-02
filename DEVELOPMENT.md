# Hidden-Engine — development and handoff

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


## 2026-12-02 — Native graphics/audio validated and upstream link audit

- Hardware test revision 928fffda2ddc1c8a8e9def6606b3b3a00f309de5: 12 checks passed, zero failures. User saw red/green and heard the tone. Nouveau NV120, GLES 3.2 Mesa 20.1.0-rc3, 1280x720, 363 frames, mean 16.562 ms/max 23.592 ms, 48 kHz stereo S16, successful swap interval request. This is not an engine performance benchmark.
- Upstream candidate observed at 9f9a2053b7a449ec8389c3eeaad693aa113396ec (master), gitlinks: ivp 47533475e01cbff05fbc3bbe8b4edc485f292cea; lib 86a66ee92d9fda0a09f54a435e850faa7ab5d0fa; thirdparty c5b901ecef515ea068fa8b8a19ca5cd5353905cb. These pins identify a candidate, not an authorized or compiled checkout.
- Waf declares shared libraries for tier0, filesystem, vphysics, launcher, togles and engine; tier1 is static. Linux shared-object loading cannot simply be reused on Horizon. Tier0 links DL/M/LOG on its non-Windows path, launcher uses steam_api, SDL2, togl, UNWIND, and engine includes SDL2, BZ2, JPEG, ZLIB, OPENAL, CURL and steam_api. IVP/Havok dependencies must be built and verified. Upstream NO_STEAM/stub_steam behavior needs audit, not assumed sufficient.
- Proposed first link strategy: explicit module-local factory registration into one NRO. Avoid duplicate CreateInterface exports and accidental symbol/global coalescing; this registry is only the dispatch layer. Actual upstream module adaptation, allocator ownership, init/shutdown and ABI validation remain pending. If static linkage proves impractical, reassess native NRO loading.
- Added independent module registry and host/native test, not actual engine linkage. Next: obtain permitted engine source input, then adapt Waf and tier0/tier1 with real compile/link diagnostics. No engine code has been imported.

## 2026-12-02 — Native module registry validated

- Owner supplied xof-module-probe.log at 2c8cdaa4b1c3b507253f82345093fe9e7f23c84e. Ten checks passed, zero failures. This validates module-scoped synthetic factories and C++ virtual dispatch on the device, not Source ABI or actual module linking.
- End generic probe phase. Next milestone is real upstream Tier1 translation-unit compilation, not another standalone NRO.
- Added a manual, opt-in diagnostics-only CI workflow for an authorized use of the pinned nillerusr checkout. The workflow obtains a temporary checkout, compiles representative Tier1 files using the native devkitA64 compiler and records per-file errors. It deliberately avoids defining LINUX/_LINUX or claiming an existing Linux ABI. No source, object or engine binaries are uploaded as artifacts. This is a first compile experiment, not a native Waf target or engine build. The user must be authorized to use the upstream material; no rights are implied by private CI. No run completed yet.

## Tier1 first real compile — run 46975298105

Runner, checkout, devkitA64 initialization and diagnostic upload passed. Six translation units failed: platform.h:573 rejects unrecognized allocator platform; threadtools.h lacks usleep declaration and 64-bit exchange-add; interface.cpp requires dlfcn.h; NetAdr.cpp missing byte-order and legacy DNS declarations. Applied a narrow temporary-checkout overlay: Horizon allocator branch, seq-cst atomic fetch-add64, nanosleep with EINTR retry, arpa/inet.h, GNU C++11 feature visibility. Dynamic loader deliberately remains a visible failure. No Linux impersonation, no dummy loader, no imported engine source. This is compile-only; allocator/atomic/network linking and runtime semantics need real validation. Expanded CI error excerpt to 24 errors per file. Next run pending.

## Tier1 second compile — run 46975855553

Three of six translation units compiled to verified AArch64 objects: checksum_crc.cpp, checksum_md5.cpp, NetAdr.cpp. bitbuf.cpp and byteswap.cpp fail only on reported missing sincosf declaration, interface.cpp still requires dlfcn.h. Added explicit Horizon sinf/cosf path, not a dummy implementation. Extended original registry with stable handles, acquire/release, SYS_NOLOAD-like borrowed lookups and per-module factory access; host assertions cover distinct modules, refcounts, invalid/foreign handles and reload. Registry remains startup/single-threaded; no unloading of code, no path aliasing, and callers must not use stale/borrowed handles as owned refs. Source's interface.h explicitly describes static subsystem separation; real factory isolation and integration into interface.cpp remain pending. No runtime or link claims. Next run pending.

## Tier1 third compile — run 46976266035

Five of six AArch64 units passed: bitbuf, byteswap, CRC, MD5, NetAdr. Only interface.cpp failed (dlfcn.h). Host handle lifecycle passed; native module registry workflow 46976266023 passed host and cross-compile, not a new hardware run.

Next batch integrates the actual upstream interface.cpp with an explicit static module adapter through a guarded overlay, preserving desktop loader and local CreateInterface implementation. Host adapter test plus a real AArch64 executable link check against upstream interface.cpp (not executed, no binary artifact). Expanded to 20 actual Tier1 translation units. The link test uses section GC and synthetic factory registrations; it does not prove whole-engine linkage. No actual engine subsystem registrations or separate InterfaceReg instances yet; explicit canonical module names only, no automatic path aliases, no code unloading, single-threaded lifecycle, debug status recorded but desktop debug-module policy not yet implemented. Waf target and source permissions remain unresolved. CI expected to report additional dependencies.

## Tier1 fourth compile — run 46977093879

16/20 units compiled, including the actual interface.cpp for the first time. AArch64 source-interface-link passed. Host adapter/registry tests and native module registry build 46977093864 passed. The four failures (commandbuffer, lzss, utlbuffer, utlsymbol) share an invalid explicit specialization storage-class error in utlbuffer.h:121–127. Added Horizon to the existing standards-compatible specialization branch without changing formatting behavior or global Linux defines. Added a two-translation-unit AArch64 format header link regression; compile/link only, not executed. Kept the same 20-unit batch to isolate the fix. Full Tier1, actual subsystem isolation, runtime validation and licensing remain unresolved.

## Tier1 fifth compile — run 46977563271

20/20 AArch64 objects passed; source-interface-link and utlformat-link both passed. Host regression job passed. This is compile/link validation, not runtime validation.

Next: preserve the existing 20-unit and two-link gate unchanged, add independent matrix jobs for the complete upstream non-Windows Waf source lists (Tier1 43 units including LzmaDec.c, Tier0 29 units). POSIX/Linux-selected files are diagnostic candidates, not approved Horizon implementations. Compile all files even on failures, create temporary static archives of successful objects and record member and undefined-symbol lists; no objects, archives or executables retained. Undefined symbols in individual archive members are not necessarily unresolved at final link. SDL2 headers installed for Tier0. No submodule fetch or full Waf invocation yet, so missing external inputs remain visible. This expands compile coverage, not proof of a complete linked engine; new jobs unverified. No hardware test until a useful linked runtime is available.

## Full coverage first run — 46978414285

Existing regression gate passed. Tier1 42/43, Tier0 23/29, combined 65/72. Both partial archives generated. Tier1 sole failure strtools.cpp missing qsort_s declaration (implementation already compiled). Tier0 failures: assert_dialog and dynfunction missing dlfcn.h; cpu_usage missing getloadavg; dbg missing WAF_CFLAGS/WAF_LDFLAGS and TLS type; threadtools missing TLS, mismatched integer/pthread_t conversion and pthread_getschedparam; platform_posix missing memory info, timegm, debugger API compatibility. This batch exposes the existing qsort_s declaration on Horizon, enables both header and implementation of existing pthread-key TLS, adapts the integer-to-pthread handle cast, supplies accurate compile-only metadata, and selects directly linked SDL_ShowMessageBox for the assertion dialog (SDL path explicitly compiled). None are runtime-validated. Thread priority, CPU load, dynamic generic symbol loading, UTC and memory/debugger APIs deliberately remain visible unresolved work. No engine components are linked or run as a whole. Next CI pending.

## Full coverage second run — 46979065388

Tier1 43/43, complete diagnostic archive; Tier0 25/29, partial archive; 68/72 combined. All baseline checks passed. assert_dialog and dbg now compile. Remaining: cpu_usage (getloadavg), dynfunction (dlfcn), threadtools (pthread_getschedparam), platform_posix (timegm, memory info, debug macro).

New batch: explicit static symbol table preserving caller fallback on lookup failure; generic Tier0 dynamic function lookup uses this table on Horizon, no automatic registrations or filesystem dynamic loading. Portable UTC conversion independent of TZ with normalized calendar fields and overflow handling, tested in CI against host timegm. Native debugger query through svcGetInfo; actual logging function retained. MemoryInformation explicitly reports unavailable (false) because process limits are not system-wide memory statistics. Is64BitOS returns true on Horizon. Original support files included in temporary Tier0 archive and separately logged. CPU load and native thread priority remain unresolved. New tests not yet verified; no runtime claims. Source permissions still unresolved.

## Full coverage third run — 46979985400

Tier0 27/29; native static-symbol and UTC support objects compiled, host tests passed. Tier1 coverage failed before compiler due to devkitPro repository HTTP 403 (SDL2 package install); last complete Tier1 run remains 43/43, current 20-unit/two-link regression passed. Remove SDL install from Tier1 coverage and skip reinstall for Tier0 if headers already present.

Final two upstream source blockers addressed by Horizon thread services: use svcGetThreadPriority / svcSetThreadPriority with a live worker registry populated by scope at both engine pthread entrypoints, not a cast of pthread identity to kernel handle. Current thread uses its pseudo-handle; unknown/exited/foreign threads return INT_MIN or false. Map Source relative -2..2 to ordinary Horizon priorities around 0x2c; permissions and lifecycle require hardware validation. GetCPUUsage now returns sampled busy fraction for the calling core (not Linux load average, not aggregate utilization), using explicit core idle ticks and monotonic counter; invalid/first samples return NaN, caller handling must be audited before gameplay. Sampling is per thread/per core; migration checks and 10 ms minimum interval, no clock changes. API reference: https://switchbrew.github.io/libnx/svc_8h_source.html and https://switchbrew.org/wiki/SVC. New support object included in diagnostics; no runtime or full link claim. Unregistered main/foreign threads cannot be remotely prioritized. No source permission resolution. Next CI pending.

## Full coverage fourth run — 46981307400

72/72 selected upstream translation units compiled: Tier0 29/29 and Tier1 43/43. All three original Tier0 support objects compiled; complete diagnostic archives, original compile/link gate, host and native module registry workflows passed. No runtime proof. Next introduces same-job combined coverage mode, adds original module registry/adapter objects to the Tier1 archive, then performs (1) relocatable whole-archive link and combined undefined symbol inventory, (2) selective executable link against real CRC, CUtlBuffer, platform time, thread sleep and interface APIs, (3) strict full-archive executable link without section GC to expose unresolved dependencies. Both executable links disallow unresolved symbols. All objects, archives and executables remain in a temporary directory and are deleted on exit; only logs uploaded. No hardware execution, no engine subsystem registration, no Waf integration and no distribution rights resolution. Full-archive link may expose optional and cross-platform symbols; failures are not masked. Next CI pending.

## First combined linkage — 46982166211

Both complete archives and baseline passed. Relocatable whole-archive link and selective foundation executable link passed. Strict whole-archive executable failed on missing ThreadInterlockedExchange and ThreadInterlockedDecrement from tslist.cpp. Root issue: existing GNU implementation uses long, while Source's declaration uses int32 and Horizon is LP64. Added dedicated Horizon implementations of 32-bit, pointer and 64-bit external interlocked operations using GCC sequentially consistent atomics, preserving old/new-value and compare-exchange semantics. Also replace x86-style compiler-only ThreadMemoryBarrier with full ARM-appropriate fence. Existing 64-bit increment/decrement/add remain compiler builtins; exchange64 selects native atomic exchange. New host contention and return-value tests; foundation link now directly calls atomic APIs. None executed on Switch. No binary distribution. Strict link still pending next CI, rights unresolved.

## Strict combined link passed — 46983132062

All 72 upstream translation units, all portability support objects, both complete archives, relocatable link, selective executable and strict whole-archive executable linked successfully. Host atomics and module tests passed, native module registry workflow passed. The foundation executable remains unexecuted. New standalone services-probe NRO exercises original XOF code only (atomics, TLS, native thread priority and handle lifecycle, per-core CPU sampling, UTC, static symbol and module APIs) with per-test SD logs and bounded worker waits. This is the next hardware checkpoint; it does not exercise Source internals. Upstream rights remain unresolved, so no upstream-containing NRO is published. No clock changes. Build and hardware results pending.

## Services probe hardware run — 4376150 (2026-12-02)

User-provided xof-services-probe.log: 18/19 checks passed on Switch. ARM64 pointer width, 32/64-bit and pointer atomics, 100,000 concurrent increments, pthread TLS isolation, live worker lookup, joins and cleanup, UTC leap day, static symbols and module lifecycle passed. CPU counter 19/20 valid samples (all reported 0.0001 at four decimal places); sampling works but response to load not established. Only priority lower/restore failed: main relative 0, worker relative -15 means raw priorities 0x2c and 0x3b respectively under old fixed-baseline mapping. The probe skipped the syscall because the worker was outside its test range. New mapping captures each registered worker's actual kernel priority at entry; unregistered current threads capture their own baseline lazily. Query returns the relative delta, setter validates enum and native bounds, propagates raw kernel result to optional diagnostics. Probe verifies raw native lower/restore and logs both syscall results, adds bounded busy-vs-idle sampling. Kernel permissions and busy counter accuracy still need hardware validation. No Source-containing binary uploaded. The baseline-relative mapping is a deliberate initial policy, not a fully calibrated engine scheduler.

## Services probe revision 2 hardware result — f64ffc5

User log: 19/20 checks. Native main priority 44, worker 59, both relative zero. svcSetThreadPriority(60) returned 0xE001 (kernel InvalidPriority, module 1 description 112); unchanged priority 59, restoration not attempted. CPU sampling responded to controlled load: 19/20 valid idle samples, max 0.0001; 8/8 valid busy samples, max 1.0000. This validates the bounded calling-core test, not full engine utilization. Native scheduler policy now reads InfoType_PriorityMask; preserves libnx special preemptive priorities 0x3b/0x3f; rejects changes outside permitted ordinary range or where baseline cannot be restored. Requests already satisfied return success without syscall. Revision 3 tests unchanged special worker priority and actual ordinary main-thread lowering/restoration when permitted. If no permitted ordinary lower candidate, log SKIP explicitly; no fake success or capability modifications. References: https://switchbrew.org/wiki/Error_codes and https://switchbrew.github.io/libnx/thread_8h.html. Runtime validation pending; source rights unresolved.

## Services probe revision 3 hardware result — 5a5e72a

User log xof-services-probe(2).log: 22/22 PASS, Failures: 0. Both worker threads preserve native priority 59. Mask 0x0ffffffff0000000, ordinary main priority changed 44 -> 45 -> 44, both kernel results zero. CPU samples 19/20 idle, max 0.0001, 8/8 busy, max 1.0000. All atomic, TLS, lifecycle, UTC and module/symbol tests passed. All CI workflows for this revision passed (services 46986720969, registry 46986720838, upstream diagnostics 46986720767). Original XOF platform baseline validated on user's Switch; actual upstream runtime remains untested. New foundation_runtime.cpp adds eight stage-logged real upstream API tests and ephemeral NRO packaging to combined CI; artifacts remain logs only. Explicit authorized local export option, refused in GitHub Actions, documented for devkitPro Bash; Windows shell not yet verified. No upstream rights resolution or distribution. Real Source thread creation and full engine startup remain separate work.

## Project rename and CI revision metadata fix

The owner renamed XOF-Engine to Hidden-Engine (https://github.com/DaemonArchangel/Hidden-Engine) and updated README.md. Historical entries retain original XOF naming, artifact filenames, commit hashes, and test results. Active CI workflow display names, artifact filenames, probe NROs, and SD log directories use hidden-engine-*; existing internal xof namespace and XOF_* compiler defines are intentionally preserved for source compatibility. Authorized local NRO export now accepts HIDDEN_ENGINE_AUTHORIZED_LOCAL_NRO=1 (legacy XOF_AUTHORIZED_LOCAL_NRO remains supported).

Run 46987296315 at 408371f: both complete compilation coverage jobs and the original regression job passed. Combined job stopped during revision lookup with Git exit 128 (dubious ownership in runner checkout mounted inside devkitPro container), before runtime NRO packaging. Use GITHUB_SHA in Actions and git rev-parse HEAD for local use; validate SHA format and retain all actual compile/link checks. No global safe.directory bypass. The new build remains unverified. Existing 22/22 native services hardware result remains valid for the previously tested revision; upstream Source runtime execution remains unverified, and upstream redistribution permissions unresolved.

## Renamed CI and foundation packaging validated — bfa848e

All five renamed workflows passed: platform 46988829857, module 46988829844, upstream foundation 46988829709, AV 46988829597, services 46988829539. Combined job reports whole-archive-relocatable PASS, foundation-smoke PASS, full-archive PASS and foundation-runtime-package PASS. NRO conversion succeeded, not runtime execution. No upstream-containing artifact published. Previous 22/22 services result remains the last hardware test.

## Filesystem dependency coverage — next phase

Verified pinned filesystem/wscript: filesystem_stdio depends on tier0, tier1, vpklib, tier2 and vstdlib. Added independent diagnostic matrix for filesystem (10), vpklib (2), tier2 (18), vstdlib (7) = 37 translation-unit compilation attempts (36 unique paths because memoverride.cpp occurs in two manifests). Preserve upstream non-Windows source selections, including linux_support.cpp, coroutine.cpp, memoverride and SUPPORT_PACKED_STORE; these are diagnostic candidates, not confirmed Horizon implementations. Use same pinned revision and foundation overlay, per-library Waf defines, and temporary partial/complete archives; no external submodules fetched or libraries linked yet. Linux-specific dependencies and missing headers may fail, and duplicate allocator exports must be audited before combined linkage. No Source binaries distributed. Next CI unverified; no repeat of validated services probe needed. Actual foundation hardware execution requires authorized local input and build environment (see tools/README.md); not a condition for continuing compile diagnostics.

## First filesystem dependency coverage — aec1219

Run 46989450719: all 37 additional compilation attempts passed (filesystem 10/10, VPKLib 2/2, Tier2 18/18, VStdLib 7/7), four complete diagnostic archives. Foundation run 46989450743 also green. Total 109 attempts, 108 unique paths. New filesystem-combined matrix mode compiles all six libraries in one temporary checkout and attempts strict relocatable whole-archive link plus selective/full executable links using real VFileSystem022 and VBaseFileSystem011 interface registration. Static archive extraction may omit the registering object; that is a runtime concern even if the selective executable links. Strict whole-archive link deliberately preserves potential duplicated memoverride exports and unresolved dependency symbols for diagnosis; not masked. No actual filesystem initialization, file I/O, VPK access, engine boot or hardware execution yet. Only logs uploaded, no upstream binary distributed. Next CI unverified.
