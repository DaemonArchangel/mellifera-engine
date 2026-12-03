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
