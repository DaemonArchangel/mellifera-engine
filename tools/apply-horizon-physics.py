#!/usr/bin/env python3
"""Anchor-checked IVP changes for the pinned Horizon diagnostic checkout."""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1]).resolve() / "ivp"

def edit(rel, transform):
    path = root / rel
    raw = path.read_bytes()
    # Preserve legacy byte encoding and CRLF line endings.
    text = raw.decode("latin-1")
    updated = transform(text)
    if updated == text:
        raise RuntimeError("No adaptation applied: " + rel)
    path.write_bytes(updated.encode("latin-1"))
    print("adapted", rel)

def pointer_width(text):
    pattern = r"(typedef unsigned int[ \t]+uintp;\r?\n#endif)"
    match = list(re.finditer(pattern, text))
    if len(match) != 1:
        raise RuntimeError("IVP pointer typedef anchor changed")
    nl = "\r\n" if "\r\n" in text else "\n"
    extra = nl.join([
        "", "#if defined(XOF_HORIZON)",
        'static_assert(PLATFORM_64BITS == 1, "Horizon must use IVP 64-bit branches");',
        'static_assert(sizeof(intp) == sizeof(void *), "IVP signed pointer width");',
        'static_assert(sizeof(uintp) == sizeof(void *), "IVP unsigned pointer width");',
        'static_assert(sizeof(IVP_INT32) == 4 && sizeof(IVP_UINT32) == 4, "IVP fixed-width fields");',
        "#endif",
    ])
    return text[:match[0].end()] + extra + text[match[0].end():]

def alignment_masks(text, expected):
    # Widen address masks only, not 32-bit element counts or serialized fields.
    # Select the native-width constant explicitly under Horizon. Preserve every
    # original alignment boundary, including the distinct 8/16/32-byte cases.
    pattern = re.compile(r"^([ \t]*#[ \t]*define[ \t]+(?:hk_VecFPU_MEM_MASK_(?:FLOAT|DOUBLE)|IVP_VECFPU_MEM_MASK)[ \t]+)(0xfffffff0|0xffffffe0|0xfffffff8)([ \t]*(?://[^\r\n]*)?)(\r?\n)", re.M)
    def replace(m):
        prefix, value, tail, nl = m.groups()
        full = {"0xfffffff0": "0xfffffffffffffff0ULL", "0xffffffe0": "0xffffffffffffffe0ULL", "0xfffffff8": "0xfffffffffffffff8ULL"}[value]
        return "#if defined(XOF_HORIZON)" + nl + prefix + full + tail + nl + "#else" + nl + m.group(0) + "#endif" + nl
    result, count = pattern.subn(replace, text)
    if count != expected:
        raise RuntimeError(f"Expected {expected} address masks, found {count}")
    return result

edit("ivp_utility/ivu_types.hxx", pointer_width)
edit("havana/havok/hk_math/vector_fpu/vector_fpu.h", lambda s: alignment_masks(s, 5))
edit("ivp_physics/ivp_great_matrix.hxx", lambda s: alignment_masks(s, 4))
