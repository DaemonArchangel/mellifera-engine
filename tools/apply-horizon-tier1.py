#!/usr/bin/env python3
"""Apply narrow Horizon edits to a disposable pinned upstream checkout."""
import pathlib
import sys

root = pathlib.Path(sys.argv[1])

def edit(path, old, new):
    p = root / path
    text = p.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"{path}: expected exactly one matching anchor")
    p.write_text(text.replace(old, new, 1))
    print(f"Applied Horizon adaptation: {path}")

# Newlib provides the allocator-size API through malloc.h; validate by compilation/link.
edit("public/tier0/platform.h",
     "#if defined(_LINUX) || defined(PLATFORM_BSD)\n\t#define mallocsize",
     "#if defined(_LINUX) || defined(PLATFORM_BSD) || defined(XOF_HORIZON)\n\t#define mallocsize")

# Return the previous value, with sequentially consistent ordering, matching exchange-add.
edit("public/tier0/threadtools.h",
     "#elif defined(POSIX)\n\ninline int64 ThreadInterlockedIncrement64",
     "#elif defined(POSIX)\n\n#if defined(XOF_HORIZON)\ninline int64 ThreadInterlockedExchangeAdd64(int64 volatile *p, int64 value)\n{\n    return __atomic_fetch_add(p, value, __ATOMIC_SEQ_CST);\n}\n#endif\n\ninline int64 ThreadInterlockedIncrement64")

# Use POSIX nanosleep, preserving interrupted sleeps and avoiding ms-to-us overflow.
edit("public/tier0/threadtools.h",
     "        usleep( nMilliseconds * 1000 );",
     "#if defined(XOF_HORIZON)\n        struct timespec req = { static_cast<time_t>(nMilliseconds / 1000), static_cast<long>(nMilliseconds % 1000) * 1000000L };\n        while (nanosleep(&req, &req) != 0 && errno == EINTR) {}\n#else\n        usleep( nMilliseconds * 1000 );\n#endif")

edit("tier1/NetAdr.cpp",
     "#include <netinet/in.h> // ntohs()",
     "#if defined(XOF_HORIZON)\n#include <arpa/inet.h>\n#endif\n#include <netinet/in.h> // ntohs()")

# Horizon newlib does not declare the GNU combined sincosf extension.
edit("public/mathlib/mathlib.h",
     "#elif defined( POSIX )\n\tsincosf(radians, sine, cosine);",
     "#elif defined(XOF_HORIZON)\n    *sine = sinf(radians);\n    *cosine = cosf(radians);\n#elif defined( POSIX )\n\tsincosf(radians, sine, cosine);")

# Retain the original desktop loader but select our real static adapter on Horizon.
edit("tier1/interface.cpp",
     "#elif POSIX\n#include <dlfcn.h>",
     "#elif defined(XOF_HORIZON)\n#include \"source_module_adapter.hpp\"\n#elif POSIX\n#include <dlfcn.h>")
edit("tier1/interface.cpp",
     "#ifdef POSIX\n// Linux doesn't have this function",
     "#if defined(XOF_HORIZON)\n#include \"source_interface_horizon.inc\"\n#else\n#ifdef POSIX\n// Linux doesn't have this function")
edit("tier1/interface.cpp", "bool Sys_LoadInterface(",
     "#endif // XOF_HORIZON static loader selection\n\nbool Sys_LoadInterface(")


# Select upstream's standards-compatible specialization branch for Horizon GCC.
# The primary template retains internal linkage; verify multiple TUs can link.
edit("public/tier1/utlbuffer.h",
     "#if defined( LINUX ) || defined( __clang__ ) || ( defined( _MSC_VER ) && _MSC_VER >= 1900 )\n",
     "#if defined( XOF_HORIZON ) || defined( LINUX ) || defined( __clang__ ) || ( defined( _MSC_VER ) && _MSC_VER >= 1900 )\n")

# The existing non-Windows qsort_s implementation already compiles for AArch64.
edit("tier1/strtools.cpp",
     "#if defined( LINUX ) || defined( _PS3 )\nextern \"C\" void qsort_s",
     "#if defined(XOF_HORIZON) || defined( LINUX ) || defined( _PS3 )\nextern \"C\" void qsort_s")

# Enable the upstream pthread-key TLS implementation, not a process-global substitute.
edit("public/tier0/threadtools.h",
     "#if defined(WIN32) || defined(OSX) ||  defined( _PS3 ) || ( defined (_LINUX) ) || defined(PLATFORM_BSD)",
     "#if defined(XOF_HORIZON) || defined(WIN32) || defined(OSX) ||  defined( _PS3 ) || ( defined (_LINUX) ) || defined(PLATFORM_BSD)")
edit("tier0/threadtools.cpp",
     "#if defined( WIN32 ) || defined( _PS3 ) || defined( _OSX ) || defined (_LINUX) || defined(PLATFORM_BSD)",
     "#if defined(XOF_HORIZON) || defined( WIN32 ) || defined( _PS3 ) || defined( _OSX ) || defined (_LINUX) || defined(PLATFORM_BSD)")
edit("tier0/threadtools.cpp",
     "#define OS_TO_PTHREAD(x) (x)",
     "#if defined(XOF_HORIZON)\n    #define OS_TO_PTHREAD(x) reinterpret_cast<pthread_t>(static_cast<uintptr_t>(x))\n#else\n    #define OS_TO_PTHREAD(x) (x)\n#endif")

# The client build already links SDL2, so use its actual entry point.
edit("tier0/assert_dialog.cpp",
     "#if defined( POSIX )\n#include <dlfcn.h>",
     "#if defined( POSIX ) && !defined(XOF_HORIZON)\n#include <dlfcn.h>")
edit("tier0/assert_dialog.cpp",
     "static FUNC_SDL_ShowMessageBox *pfnSDLShowMessageBox = NULL;",
     "#if defined(XOF_HORIZON)\n    static FUNC_SDL_ShowMessageBox *pfnSDLShowMessageBox = &SDL_ShowMessageBox;\n#else\n    static FUNC_SDL_ShowMessageBox *pfnSDLShowMessageBox = NULL;")
edit("tier0/assert_dialog.cpp",
     "\n\tif( pfnSDLShowMessageBox )",
     "\n#endif // XOF_HORIZON linked SDL2\n\tif( pfnSDLShowMessageBox )")

# Replace Tier0 generic dynamic lookup with the explicit resident symbol registry.
edit("tier0/dynfunction.cpp",
     "#elif defined(POSIX)\n#include <dlfcn.h>",
     "#elif defined(XOF_HORIZON)\n#include \"static_symbols.hpp\"\n#elif defined(POSIX)\n#include <dlfcn.h>")
# Close the desktop loader guard before the native implementation. Windows retains
# its original definitions, so explicitly guard the legacy cache as well.
edit("tier0/dynfunction.cpp", "#if 1\nstatic inline void dbgdynfn",
     "#if defined(XOF_HORIZON)\nvoid *VoidFnPtrLookup_Tier0(const char *libname, const char *fn, void *fallback)\n{\n    return xof::static_symbols::lookup(libname, fn, fallback);\n}\n#else\n#if 1\nstatic inline void dbgdynfn")
p = root / "tier0/dynfunction.cpp"
with p.open("a") as f:
    f.write("\n#endif // XOF_HORIZON static symbol lookup\n")

# Use native debugger detection and existing logging instead of the unsupported macro.
edit("public/tier0/platform.h",
     "#if defined(_WIN32) || defined(LINUX) || defined(OSX) || defined(PLATFORM_BSD)\nPLATFORM_INTERFACE bool Plat_IsInDebugSession();",
     "#if defined(XOF_HORIZON) || defined(_WIN32) || defined(LINUX) || defined(OSX) || defined(PLATFORM_BSD)\nPLATFORM_INTERFACE bool Plat_IsInDebugSession();")
edit("tier0/platform_posix.cpp",
     '#include "tier0/platform.h"',
     '#if defined(XOF_HORIZON)\n#include <switch.h>\n#include "utc_time.hpp"\n#endif\n#include "tier0/platform.h"')
edit("tier0/platform_posix.cpp",
     "\treturn timegm( timeptr );",
     "#if defined(XOF_HORIZON)\n    return xof::utc_time(timeptr);\n#else\n\treturn timegm( timeptr );\n#endif")
edit("tier0/platform_posix.cpp",
     "void Plat_DebugString( const char * psz )",
     "#if defined(XOF_HORIZON)\nbool Plat_IsInDebugSession()\n{\n    u64 attached = 0;\n    return R_SUCCEEDED(svcGetInfo(&attached, InfoType_DebuggerAttached, CUR_PROCESS_HANDLE, 0)) && attached != 0;\n}\n#endif\n\nvoid Plat_DebugString( const char * psz )")
edit("tier0/platform_posix.cpp",
     "#if defined( LINUX ) || defined( OSX ) || defined(PLATFORM_BSD)\n\t\treturn false;",
     "#if defined(XOF_HORIZON)\n        // Process memory is not equivalent to system-wide physical/virtual RAM.\n        // The API explicitly supports an unavailable result.\n        return false;\n#elif defined( LINUX ) || defined( OSX ) || defined(PLATFORM_BSD)\n\t\treturn false;")
edit("tier0/platform_posix.cpp",
     "#if defined OSX\n\treturn true;",
     "#if defined(XOF_HORIZON) || defined OSX\n\treturn true;")

# Use kernel-backed priorities, never interpret opaque pthread_t as a kernel handle.
edit("tier0/threadtools.cpp",
     '#include "tier0/platform.h"',
     '#if defined(XOF_HORIZON)\n#include "horizon_thread_services.hpp"\n#endif\n#include "tier0/platform.h"')
edit("tier0/threadtools.cpp",
     "#else\nstatic void* ThreadProcConvert( void *pParam )\n{",
     "#else\nstatic void* ThreadProcConvert( void *pParam )\n{\n#if defined(XOF_HORIZON)\n    xof::horizon::ThreadScope native_scope;\n#endif")
edit("public/tier0/threadtools.inl",
     "// #if defined( POSIX ) || defined( _PS3 )\n\tThreadInit_t *pInit",
     "#if defined(XOF_HORIZON)\n    xof::horizon::ThreadScope native_scope;\n#endif\n// #if defined( POSIX ) || defined( _PS3 )\n\tThreadInit_t *pInit")
edit("tier0/threadtools.cpp",
     "\treturn iPri;\n#else\n\treturn 0;",
     "\treturn iPri;\n#elif defined(XOF_HORIZON)\n    return xof::horizon::get_priority(reinterpret_cast<void*>(hThread));\n#else\n\treturn 0;")
edit("tier0/threadtools.cpp",
     "\treturn retval >= CELL_OK;\n#elif defined(POSIX)\n\tstruct sched_param",
     "\treturn retval >= CELL_OK;\n#elif defined(XOF_HORIZON)\n    return xof::horizon::set_priority(reinterpret_cast<void*>(hThread), priority);\n#elif defined(POSIX)\n\tstruct sched_param")
edit("public/tier0/threadtools.inl",
     "#elif defined(POSIX)\n\tstruct sched_param thread_param;\n\tint policy;",
     "#elif defined(XOF_HORIZON)\n    return m_threadId ? ThreadGetPriority((ThreadHandle_t)m_threadId) : INT_MIN;\n#elif defined(POSIX)\n\tstruct sched_param thread_param;\n\tint policy;")
edit("tier0/cpu_usage.cpp",
     "#ifdef POSIX\n#include <stdlib.h>",
     "#ifdef POSIX\n#include <stdlib.h>\n#if defined(XOF_HORIZON)\n#include \"horizon_thread_services.hpp\"\n#endif")
edit("tier0/cpu_usage.cpp",
     "#ifdef ANDROID\n\treturn 0;",
     "#if defined(XOF_HORIZON)\n    return xof::horizon::current_core_usage();\n#elif defined(ANDROID)\n\treturn 0;")

# LP64 GNU long is 64-bit, while Source declares these interlocked operands as int32.
# Use an explicit fixed-width Horizon implementation for all external atomic primitives.
edit("tier0/threadtools.cpp",
     '#include "horizon_thread_services.hpp"',
     '#include "horizon_thread_services.hpp"\n#include "atomic_ops.hpp"')
edit("tier0/threadtools.cpp",
     "#elif defined(GNUC)\n\n#ifdef OSX\n#include <libkern/OSAtomic.h>",
     "#elif defined(XOF_HORIZON)\n#include \"source_atomics_horizon.inc\"\n#elif defined(GNUC)\n\n#ifdef OSX\n#include <libkern/OSAtomic.h>")
edit("tier0/threadtools.cpp",
     "int64 ThreadInterlockedExchange64( int64 volatile *pDest, int64 value )\n{",
     "int64 ThreadInterlockedExchange64( int64 volatile *pDest, int64 value )\n{\n#if defined(XOF_HORIZON)\n    return xof::atomics::exchange(pDest,value);\n#endif")
# Compiler-only barriers suitable for x86 are insufficient for ARM's memory model.
edit("public/tier0/threadtools.h",
     "#elif defined(COMPILER_GCC)\n// Prevent compiler reordering across this barrier.",
     "#elif defined(XOF_HORIZON)\n#define ThreadMemoryBarrier() __atomic_thread_fence(__ATOMIC_SEQ_CST)\n#elif defined(COMPILER_GCC)\n// Prevent compiler reordering across this barrier.")

# Horizon has no pthread_kill implementation. Query the live worker registry
# rather than dereferencing opaque or already freed pthread identities.
edit("tier0/threadtools.cpp",
     "#elif defined(POSIX)\n\tint iResult = pthread_kill( OS_TO_PTHREAD(uThreadId), 0 );",
     "#elif defined(XOF_HORIZON)\n    return xof::horizon::is_registered_thread_running(reinterpret_cast<void*>(static_cast<uintptr_t>(uThreadId)));\n#elif defined(POSIX)\n\tint iResult = pthread_kill( OS_TO_PTHREAD(uThreadId), 0 );")

# Horizon mount paths are absolute even though their prefix is longer than a
# Windows drive letter. Use the same predicate everywhere through strtools.
edit("tier1/strtools.cpp",
     "bool V_IsAbsolutePath( const char *pStr )\n{",
     "#if defined(XOF_HORIZON)\n#include \"horizon_paths.hpp\"\n#endif\nbool V_IsAbsolutePath( const char *pStr )\n{\n#if defined(XOF_HORIZON)\n    if (xof::horizon::is_device_absolute(pStr)) return true;\n#endif")
# Only the absolute-path iterator constructor initializes the synthetic entry.
# Relative lookups and enumeration with no search paths must return no match.
edit("filesystem/basefilesystem.cpp",
     "\treturn &m_EmptySearchPath;\n}\n\n\n//-----------------------------------------------------------------------------\n// Purpose: \n//-----------------------------------------------------------------------------\nCBaseFileSystem::CSearchPath *CBaseFileSystem::CSearchPathsIterator::GetNext()",
     "#if defined(XOF_HORIZON)\n    return m_EmptySearchPath.m_pPathIDInfo ? &m_EmptySearchPath : NULL;\n#else\n\treturn &m_EmptySearchPath;\n#endif\n}\n\n\n//-----------------------------------------------------------------------------\n// Purpose: \n//-----------------------------------------------------------------------------\nCBaseFileSystem::CSearchPath *CBaseFileSystem::CSearchPathsIterator::GetNext()")

# AMD 3DNow is an x86 instruction set, not an ARM dispatch candidate.
# Keep the Waf translation unit in coverage, but exclude its x86-only implementation.
edit("mathlib/3dnow.cpp",
     "#if !defined(COMPILER_MSVC64) && !defined(LINUX) && !defined(COMPILER_CLANG)",
     "#if !defined(XOF_HORIZON) && !defined(COMPILER_MSVC64) && !defined(LINUX) && !defined(COMPILER_CLANG)")
edit("mathlib/mathlib_base.cpp",
     "#if !defined( OSX ) && !defined( PLATFORM_WINDOWS_PC64 ) && !defined(LINUX) && !defined(PLATFORM_BSD)",
     "#if !defined(XOF_HORIZON) && !defined( OSX ) && !defined( PLATFORM_WINDOWS_PC64 ) && !defined(LINUX) && !defined(PLATFORM_BSD)")

# The ARM SSE compatibility implementation independently calls the GNU
# sincosf extension. Keep the same portable scalar fallback as mathlib.h.
edit("mathlib/sse.cpp",
     "#elif defined( POSIX )\n        sincosf(x, s, c);",
     "#elif defined(XOF_HORIZON)\n    *s = sinf(x);\n    *c = cosf(x);\n#elif defined( POSIX )\n        sincosf(x, s, c);")

# mathlib_base.cpp owns the const vec3_origin declared in mathlib.h.
# vector.cpp supplies a conflicting writable global in upstream's Waf list.
# Retain the translation unit, but do not emit a second definition on Horizon.
edit("mathlib/vector.cpp",
     "Vector vec3_origin(0,0,0);",
     "#if !defined(XOF_HORIZON)\nVector vec3_origin(0,0,0);\n#endif")
