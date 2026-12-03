#!/usr/bin/env python3
"""Adapt only the launcher/ToGL units for the separate integrated link audit."""
import pathlib
import re
import sys
root = pathlib.Path(sys.argv[1])
edits = [["appframework/sdlmgr.cpp","COpenGLEntryPoints *gGL = NULL;","// ToGL owns the shared current-context entrypoint table."],["togl/linuxwin/glentrypoints.cpp","#if defined(OSX) || defined(LINUX) || (defined (WIN32) && defined( DX_TO_GL_ABSTRACTION )) || defined(PLATFORM_BSD)\n\t#include \"appframework/ilaunchermgr.h\"\n\tILauncherMgr *g_pLauncherMgr = NULL;\n#endif","#if defined(__SWITCH__)\n\t#include \"appframework/ilaunchermgr.h\"\n\t// The integrated MaterialSystem owns the exported dependency pointer.\n#elif defined(OSX) || defined(LINUX) || (defined (WIN32) && defined( DX_TO_GL_ABSTRACTION )) || defined(PLATFORM_BSD)\n\t#include \"appframework/ilaunchermgr.h\"\n\tILauncherMgr *g_pLauncherMgr = NULL;\n#endif"],["togl/linuxwin/glentrypoints.cpp","#elif !defined ( OSX ) && !defined( __ANDROID__ )","#elif !defined ( OSX ) && !defined( __ANDROID__ ) && !defined(__SWITCH__)"]]
# This translation unit does not use the desktop windowed application macro.
# Keep IAppSystemGroup and other direct dependencies; do not fake a Linux target.
edits.append(("togl/linuxwin/glentrypoints.cpp", "#include \"appframework/AppFramework.h\"", "// Horizon uses its own application entrypoint; no AppFramework macro needed here."))
for rel, old, new in edits:
    path = root / rel
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"{rel}: unexpected anchor {old[:80]!r}")
    path.write_text(text.replace(old, new))
path = root / "appframework/sdlmgr.cpp"
text = path.read_text()
for old, new, expected in [("g_pLauncherMgr", "s_MelliferaSDLMgr", 9), ("VoidFnPtrLookup_GlMgr", "MelliferaSDLGetProcAddress", 2)]:
    text, n = re.subn(r"\b" + old + r"\b", new, text)
    if n != expected:
        raise SystemExit(f"sdlmgr: unexpected {old} count {n}")
text = text.replace("ILauncherMgr *s_MelliferaSDLMgr = NULL;", "static ILauncherMgr *s_MelliferaSDLMgr = NULL;")
# Static storage zero-initializes cold fields, and explicit Init owns video/GL.
for before, after in [["CSDLMgr::CSDLMgr()\n{\n\tm_Window = NULL;\n\tInit();\n}","CSDLMgr::CSDLMgr()\n{\n\t// Factory construction must not claim display ownership. Init does that.\n\tm_Window = NULL;\n#if defined(DX_TO_GL_ABSTRACTION)\n\tm_GLContext = NULL;\n\tm_readFBO = 0;\n\tm_displayDB = NULL;\n#endif\n}"],["s_MelliferaSDLMgr = new CSDLMgr();","static CSDLMgr instance;\n\t\ts_MelliferaSDLMgr = &instance;"]]:
    if text.count(before) != 1:
        raise SystemExit(f"sdlmgr: unexpected lifecycle anchor {before[:80]!r}")
    text = text.replace(before, after)
path.write_text(text)
print("Isolated SDL singleton and proc callback; retained real ToGL table and disabled GLX-only fallback on Horizon")
