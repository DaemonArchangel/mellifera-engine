#!/usr/bin/env python3
"""Isolate the empty shader module's private utility pointer for static linkage."""
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1]) / "materialsystem/shaderapiempty/shaderapiempty.cpp"
text = path.read_text()
# Each original shared library owns an independent pointer. MaterialSystem's
# pointer is initialized to its singleton; the empty backend obtains and clears
# its own pointer during Connect/Disconnect. Merging them would corrupt state.
declaration = "IShaderUtil* g_pShaderUtil;"
if text.count(declaration) != 1 or len(re.findall(r"\bg_pShaderUtil\b", text)) != 4:
    raise SystemExit("shaderapiempty: unexpected utility pointer anchors")
text = text.replace(declaration, "static IShaderUtil* g_pShaderUtil;", 1)
text = re.sub(r"\bg_pShaderUtil\b", "g_pEmptyShaderUtil", text)
# The shared inline ShaderUtil() accessor references MaterialSystem's external
# global. Route every call in this translation unit to its private pointer.
if len(re.findall(r"\bShaderUtil\(\)", text)) != 26:
    raise SystemExit("shaderapiempty: unexpected ShaderUtil accessor count")
text = re.sub(r"\bShaderUtil\(\)", "g_pEmptyShaderUtil", text)

# Preserve all six original exported interfaces, but remove their registration
# in the global InterfaceReg list for this integrated build. A named module
# factory owns them instead, including the conflicting hardware config version.
exports = [
    ("CShaderDeviceEmpty", "IShaderDevice", "SHADER_DEVICE_INTERFACE_VERSION", "s_ShaderDeviceEmpty"),
    ("CShaderDeviceMgrEmpty", "IShaderDeviceMgr", "SHADER_DEVICE_MGR_INTERFACE_VERSION", "s_ShaderDeviceMgrEmpty"),
    ("CShaderAPIEmpty", "IShaderAPI", "SHADERAPI_INTERFACE_VERSION", "g_ShaderAPIEmpty"),
    ("CShaderShadowEmpty", "IShaderShadow", "SHADERSHADOW_INTERFACE_VERSION", "g_ShaderShadow"),
    ("CShaderAPIEmpty", "IMaterialSystemHardwareConfig", "MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION", "g_ShaderAPIEmpty"),
    ("CShaderAPIEmpty", "IDebugTextureInfo", "DEBUG_TEXTURE_INFO_VERSION", "g_ShaderAPIEmpty"),
]
for entry in exports:
    pattern = r"EXPOSE_SINGLE_INTERFACE_GLOBALVAR\s*\(\s*" + r"\s*,\s*".join(map(re.escape, entry)) + r"\s*\)"
    text, n = re.subn(pattern, "", text)
    if n != 1:
        raise SystemExit(f"shaderapiempty: expected one export {entry}")
if "EXPOSE_SINGLE_INTERFACE_GLOBALVAR(" in text:
    raise SystemExit("shaderapiempty: unexpected remaining export")
anchor = "static IShaderUtil* g_pEmptyShaderUtil;"
if text.count(anchor) != 1:
    raise SystemExit("shaderapiempty: missing factory anchor")
factory = ["", "void* MelliferaEmptyShaderFactory(const char* name, int* status)", "{",
           "    if (status) *status = IFACE_FAILED;", "    if (!name) return NULL;"]
for _, interface, version, instance in exports:
    factory += [f"    if (!Q_strcmp(name, {version})) {{",
                "        if (status) *status = IFACE_OK;",
                f"        return static_cast<{interface}*>(&{instance});", "    }"]
factory += ["    return NULL;", "}", ""]
text = text.replace(anchor, anchor + "\n".join(factory), 1)
path.write_text(text)
print("Isolated empty shader pointer, accessors and six named factory exports")


# Static linkage must not start texture workers before the material subsystem owns them.
path = pathlib.Path(sys.argv[1]) / "materialsystem/texturemanager.cpp"
text = path.read_text()
worker_edits = [["CTextureManager( void );","CTextureManager( void );\n\tbool StartWorkers();\n\tbool StopWorkers();\n\tunsigned WorkerCount() const;\n\tunsigned RunningWorkers() const;",1],["\tvolatile bool m_bQuit;","\tbool m_bQuit; // accessed using atomic builtins\n\tbool m_bStarted = false;",2],["while ( !m_bQuit )","while ( !__atomic_load_n( &m_bQuit, __ATOMIC_ACQUIRE ) )",2],["if ( m_bQuit )","if ( __atomic_load_n( &m_bQuit, __ATOMIC_ACQUIRE ) )",2],["\tvoid Shutdown()\n\t{\n\t\ttmZone( TELEMETRY_LEVEL0, TMZF_NONE, \"%s\", __FUNCTION__ );\n\n\t\tm_bQuit = true;\n\t\tThreadJoin( m_LoaderThread );\t\t\n\t}","\tbool HasWorker() const { return m_LoaderThread != 0; }\n\tbool Running() const { return __atomic_load_n( &m_bStarted, __ATOMIC_ACQUIRE ); }\n\tbool Shutdown()\n\t{\n\t\t__atomic_store_n( &m_bQuit, true, __ATOMIC_RELEASE );\n\t\tif ( !m_LoaderThread ) return true;\n\t\tif ( !ThreadJoin( m_LoaderThread ) ) return false;\n\t\tReleaseThreadHandle( m_LoaderThread );\n\t\tm_LoaderThread = 0;\n\t\treturn true;\n\t}",1],["\t\t( ( AsyncLoader* )_this )->ThreadLoader_Main();","\t\tAsyncLoader* self = static_cast<AsyncLoader*>( _this );\n\t\t__atomic_store_n( &self->m_bStarted, true, __ATOMIC_RELEASE );\n\t\tself->ThreadLoader_Main();\n\t\t__atomic_store_n( &self->m_bStarted, false, __ATOMIC_RELEASE );",1],["\tvoid Shutdown()\n\t{\n\t\ttmZone( TELEMETRY_LEVEL0, TMZF_NONE, \"%s\", __FUNCTION__ );\n\n\t\tm_bQuit = true;\n\t\tThreadJoin( m_HelperThread );\n\t}","\tbool HasWorker() const { return m_HelperThread != 0; }\n\tbool Running() const { return __atomic_load_n( &m_bStarted, __ATOMIC_ACQUIRE ); }\n\tbool Shutdown()\n\t{\n\t\t__atomic_store_n( &m_bQuit, true, __ATOMIC_RELEASE );\n\t\tif ( !m_HelperThread ) return true;\n\t\tif ( !ThreadJoin( m_HelperThread ) ) return false;\n\t\tReleaseThreadHandle( m_HelperThread );\n\t\tm_HelperThread = 0;\n\t\treturn true;\n\t}",1],["\t\t( ( AsyncReader* ) _this )->ThreadReader_Main();","\t\tAsyncReader* self = static_cast<AsyncReader*>( _this );\n\t\t__atomic_store_n( &self->m_bStarted, true, __ATOMIC_RELEASE );\n\t\tself->ThreadReader_Main();\n\t\t__atomic_store_n( &self->m_bStarted, false, __ATOMIC_RELEASE );",1],["\tm_pAsyncLoader = new AsyncLoader;\n\tm_pAsyncReader = new AsyncReader;","\tm_pAsyncLoader = NULL;\n\tm_pAsyncReader = NULL;",1],["void CTextureManager::Init( int nFlags )\n{","bool CTextureManager::StartWorkers()\n{\n    if ( m_pAsyncLoader || m_pAsyncReader ) return false;\n    m_pAsyncLoader = new AsyncLoader;\n    if ( !m_pAsyncLoader->HasWorker() ) { delete m_pAsyncLoader; m_pAsyncLoader = NULL; return false; }\n    m_pAsyncReader = new AsyncReader;\n    if ( !m_pAsyncReader->HasWorker() )\n    {\n        delete m_pAsyncReader; m_pAsyncReader = NULL;\n        if ( !StopWorkers() ) Error( \"Texture worker rollback failed\\n\" );\n        return false;\n    }\n    return true;\n}\n\nbool CTextureManager::StopWorkers()\n{\n    if ( m_pAsyncLoader )\n    {\n        if ( !m_pAsyncLoader->Shutdown() ) return false;\n        delete m_pAsyncLoader;\n        m_pAsyncLoader = NULL;\n    }\n    if ( m_pAsyncReader )\n    {\n        if ( !m_pAsyncReader->Shutdown() ) return false;\n        delete m_pAsyncReader;\n        m_pAsyncReader = NULL;\n    }\n    return true;\n}\n\nunsigned CTextureManager::WorkerCount() const\n{\n    return unsigned( m_pAsyncLoader && m_pAsyncLoader->HasWorker() ) +\n           unsigned( m_pAsyncReader && m_pAsyncReader->HasWorker() );\n}\n\nunsigned CTextureManager::RunningWorkers() const\n{\n    return unsigned( m_pAsyncLoader && m_pAsyncLoader->Running() ) +\n           unsigned( m_pAsyncReader && m_pAsyncReader->Running() );\n}\n\n// Diagnostic entrypoints exercise the real worker lifecycle independently of GPU resources.\nbool MelliferaStartTextureWorkers() { return s_TextureManager.StartWorkers(); }\nbool MelliferaStopTextureWorkers() { return s_TextureManager.StopWorkers(); }\nunsigned MelliferaTextureWorkerCount() { return s_TextureManager.WorkerCount(); }\nunsigned MelliferaRunningTextureWorkers() { return s_TextureManager.RunningWorkers(); }\n\nvoid CTextureManager::Init( int nFlags )\n{\n\tif ( !StartWorkers() ) Error( \"Texture worker initialization failed\\n\" );",1],["\tif ( m_pAsyncLoader )\n\t{\n\t\tm_pAsyncLoader->Shutdown();\n\t\tdelete m_pAsyncLoader;\n\t\tm_pAsyncLoader = NULL;\n\t}\n\n\tif ( m_pAsyncReader )\n\t{\n\t\tm_pAsyncReader->Shutdown();\n\t\tdelete m_pAsyncReader;\n\t\tm_pAsyncReader = NULL;\n\t}","\tif ( !StopWorkers() ) Error( \"Texture worker shutdown failed\\n\" );",1]]
for before, after, count in worker_edits:
    if text.count(before) != count:
        raise SystemExit(f"texturemanager: unexpected anchor {before[:80]!r}")
    text = text.replace(before, after)
path.write_text(text)
# Source POSIX wrapper must not return an uninitialized handle when creation fails.
path = pathlib.Path(sys.argv[1]) / "tier0/threadtools.cpp"
text = path.read_text()
before = "\tpthread_t tid;\n\tpthread_create( &tid, NULL, ThreadProcConvert, new ThreadProcInfo_t( pfnThread, pParam ) );"
after = "\tpthread_t tid = {};\n\tThreadProcInfo_t *info = new ThreadProcInfo_t( pfnThread, pParam );\n\tif ( pthread_create( &tid, NULL, ThreadProcConvert, info ) != 0 )\n\t{\n\t\tdelete info;\n\t\treturn (ThreadHandle_t)0;\n\t}"
if text.count(before) != 2:
    raise SystemExit("threadtools: unexpected POSIX thread creation anchors")
text = text.replace(before, after)
path.write_text(text)
print("Moved texture workers to explicit init/shutdown; checked thread creation")


# Disconnect must release all borrowed interfaces and permit a fresh selection.
path = pathlib.Path(sys.argv[1]) / "materialsystem/cmaterialsystem.cpp"
text = path.read_text()
before = "\t\t// Unload the DLL\n\t\tDestroyShaderAPI();\n\t}\n\tg_pShaderAPI = NULL;\n\tg_pHWConfig = NULL;\n\tg_pShaderShadow = NULL;\n\tg_pShaderDevice = NULL;\n\tBaseClass::Disconnect();"
after = "\t}\n\t// Release even a partially connected shader module; its code is resident.\n\tDestroyShaderAPI();\n\tm_ShaderAPIFactory = NULL;\n\tdelete[] m_pShaderDLL;\n\tm_pShaderDLL = NULL;\n\tg_pShaderAPI = NULL;\n\tg_pHWConfig = NULL;\n\tg_pShaderShadow = NULL;\n\tg_pShaderDevice = NULL;\n#if defined(USE_SDL)\n\tg_pLauncherMgr = NULL;\n#endif\n\tBaseClass::Disconnect();"
if text.count(before) != 1:
    raise SystemExit("cmaterialsystem: unexpected Disconnect anchor")
path.write_text(text.replace(before, after))
print("Clear shader factory, module name and launcher reference on MaterialSystem Disconnect")
