#!/usr/bin/env bash
# Compile real pinned Source SDL launcher; no fake provider or runtime claim.
set -euo pipefail
src="$(realpath "$1")"
out="$(realpath -m "$2")"
root="$(cd "$(dirname "$0")/.." && pwd)"
test "$(git -C "$src" rev-parse HEAD)" = 9f9a2053b7a449ec8389c3eeaad693aa113396ec
test "$(git -C "$src/thirdparty" rev-parse HEAD)" = c5b901ecef515ea068fa8b8a19ca5cd5353905cb
git -C "$src" diff --quiet
git -C "$src" diff --cached --quiet
git -C "$src/thirdparty" diff --quiet
git -C "$src/thirdparty" diff --cached --quiet
mkdir -p "$out"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 "$root/tools/apply-horizon-tier1.py" "$src" > "$out/overlay.txt"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
"$prefix"g++ --version > "$out/compiler.txt"
git -C "$src" rev-parse HEAD > "$out/upstream-revision.txt"
git -C "$src/thirdparty" rev-parse HEAD > "$out/thirdparty-revision.txt"
set -- -std=gnu++11 -O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE \
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1 \
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DNDEBUG \
  -DTIER1_STATIC_LIB=1 -DUSE_SDL=1 -DDX_TO_GL_ABSTRACTION -DGL_GLEXT_PROTOTYPES \
  -I"$root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public" -I"$src/public/tier0" \
  -I"$src/public/tier1" -I"$src/common" -I"$src/appframework" -I"$DEVKITPRO/portlibs/switch/include" \
  -I"$DEVKITPRO/portlibs/switch/include/SDL2"
printf '%s\n' "$@" > "$out/flags.txt"
printf 'source\tresult\n' > "$out/summary.tsv"
if "$prefix"g++ "$@" -c "$src/appframework/sdlmgr.cpp" -o "$tmp/sdlmgr.o" > "$out/sdlmgr.log" 2>&1 &&
   "$prefix"readelf -h "$tmp/sdlmgr.o" >> "$out/sdlmgr.log" &&
   grep -q AArch64 "$out/sdlmgr.log"; then
    "$prefix"nm -C --defined-only "$tmp/sdlmgr.o" > "$out/sdlmgr-defined.txt"
    "$prefix"nm -C -u "$tmp/sdlmgr.o" > "$out/sdlmgr-undefined.txt"
    if grep -Fq 'CSDLMgr::Connect(' "$out/sdlmgr-defined.txt" &&
       grep -Fq 'CSDLMgr::Init()' "$out/sdlmgr-defined.txt" &&
       grep -Fq 'CSDLMgr::Shutdown()' "$out/sdlmgr-defined.txt"; then
        printf 'appframework/sdlmgr.cpp\tPASS\n' >> "$out/summary.tsv"
    else
        printf 'appframework/sdlmgr.cpp\tFAIL (missing lifecycle definitions)\n' >> "$out/summary.tsv"
        cat "$out/summary.tsv"
        exit 1
    fi
else
    printf 'appframework/sdlmgr.cpp\tFAIL\n' >> "$out/summary.tsv"
    tail -n 120 "$out/sdlmgr.log"
    cat "$out/summary.tsv"
    exit 1
fi
cat "$out/summary.tsv"
