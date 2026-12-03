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
path.write_text(text)
print("Isolated shaderapiempty utility pointer; MaterialSystem owner unchanged")
