#!/usr/bin/env bash
# Compile-only diagnostic for an externally supplied, authorized engine checkout.
set -euo pipefail
src="$(realpath "${1:?path to upstream checkout required}")"
out="$(realpath -m "${2:?output directory required}")"
pin=9f9a2053b7a449ec8389c3eeaad693aa113396ec
test "$(git -C "$src" rev-parse HEAD)" = "$pin"
mkdir -p "$out"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
python3 "$(dirname "$0")/apply-horizon-tier1.py" "$src" > "$out/overlay.txt"
: "${DEVKITPRO:?DEVKITPRO not set}"
cxx="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-g++"
readelf="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-readelf"
"$cxx" --version > "$out/compiler.txt"
git -C "$src" rev-parse HEAD > "$out/revision.txt"
# Deliberately no LINUX, _LINUX, Android or glibc flags. Horizon is not Linux.
flags=(-std=gnu++11 -O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE -ffunction-sections -fdata-sections
  -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1 -DPLATFORM_POSIX=1
  -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DTIER1_STATIC_LIB=1 -DNDEBUG
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public" -I"$src/public/tier0" -I"$src/public/tier1" -I"$src/common" -I"$src/tier1")
files=(bitbuf.cpp byteswap.cpp checksum_crc.cpp checksum_md5.cpp interface.cpp NetAdr.cpp
  characterset.cpp checksum_sha1.cpp commandbuffer.cpp diff.cpp generichash.cpp
  lzss.cpp newbitbuf.cpp reliabletimer.cpp splitstring.cpp tokenreader.cpp
  utlbinaryblock.cpp utlbuffer.cpp utlstring.cpp utlsymbol.cpp)
printf 'file\tresult\n' > "$out/summary.tsv"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failed=0
for file in "${files[@]}"; do
  log="$out/${file%.cpp}.log"
  echo "Compiling tier1/$file"
  if "$cxx" "${flags[@]}" -c "$src/tier1/$file" -o "$tmp/$file.o" > "$log" 2>&1 &&
     "$readelf" -h "$tmp/$file.o" >> "$log" 2>&1 &&
     grep -q 'AArch64' "$log"; then
    printf '%s\tPASS\n' "$file" >> "$out/summary.tsv"
  else
    printf '%s\tFAIL\n' "$file" >> "$out/summary.tsv"
    failed=1
    grep -m 24 -E 'error:|fatal error:' "$log" || true
  fi
done
# Link a minimal executable against the actual upstream interface translation unit.
# The linker must resolve real adapter calls; no proprietary binary is retained.
if [[ -s "$tmp/interface.cpp.o" ]]; then
  log="$out/source-interface-link.log"
  if "$cxx" "${flags[@]}" -specs="$DEVKITPRO/libnx/switch.specs" -Wl,--gc-sections \
      "$repo_root/tests/source_interface_link.cpp" "$repo_root/platform/module_registry.cpp" \
      "$repo_root/platform/source_module_adapter.cpp" "$tmp/interface.cpp.o" \
      -L"$DEVKITPRO/libnx/lib" -lnx -o "$tmp/source-interface.elf" > "$log" 2>&1 &&
      "$readelf" -h "$tmp/source-interface.elf" >> "$log" 2>&1 &&
      grep -q AArch64 "$log"; then
    printf 'source-interface-link\tPASS\n' >> "$out/summary.tsv"
  else
    printf 'source-interface-link\tFAIL\n' >> "$out/summary.tsv"
    tail -n 50 "$log"
    failed=1
  fi
else
  printf 'source-interface-link\tBLOCKED\n' >> "$out/summary.tsv"
  failed=1
fi
# Verify the formatting header is safe across independent translation units.
log="$out/utlformat-link.log"
if "$cxx" "${flags[@]}" -specs="$DEVKITPRO/libnx/switch.specs" -Wl,--gc-sections \
    "$repo_root/tests/utlformat_link_a.cpp" "$repo_root/tests/utlformat_link_b.cpp" \
    -L"$DEVKITPRO/libnx/lib" -lnx -o "$tmp/utlformat.elf" > "$log" 2>&1 &&
    "$readelf" -h "$tmp/utlformat.elf" >> "$log" 2>&1 &&
    grep -q AArch64 "$log"; then
  printf 'utlformat-link\tPASS\n' >> "$out/summary.tsv"
else
  printf 'utlformat-link\tFAIL\n' >> "$out/summary.tsv"
  tail -n 50 "$log"
  failed=1
fi
cat "$out/summary.tsv"
exit "$failed"
