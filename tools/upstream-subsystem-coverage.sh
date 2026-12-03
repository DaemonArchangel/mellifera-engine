#!/usr/bin/env bash
# Compile the pinned Waf manifests in isolation; diagnostic output only.
set -euo pipefail
src="$(realpath "${1:?fresh authorized upstream checkout}")"
out="$(realpath -m "${2:?diagnostic directory}")"
subsystem="${3:?subsystem}"
case "$subsystem" in filesystem|vpklib|tier2|vstdlib|mathlib) ;; *) exit 2;; esac
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
pin=9f9a2053b7a449ec8389c3eeaad693aa113396ec
test "$(git -C "$src" rev-parse HEAD)" = "$pin"
git -C "$src" diff --quiet && git -C "$src" diff --cached --quiet || { echo "Use a fresh disposable checkout" >&2; exit 2; }
mkdir -p "$out"
python3 "$repo_root/tools/apply-horizon-tier1.py" "$src" > "$out/overlay.txt"
: "${DEVKITPRO:?DEVKITPRO not set}"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${prefix}g++" --version > "$out/compiler.txt"
printf '%s\n' "$pin" > "$out/revision.txt"
flags=(-std=gnu++11 -O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DNDEBUG
  -DTIER1_STATIC_LIB=1
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public"
  -I"$src/public/tier0" -I"$src/public/tier1" -I"$src/public/tier2" -I"$src/public/vstdlib"
  -I"$src/common" -I"$src/$subsystem" -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2")
case "$subsystem" in
 filesystem) flags+=(-DFILESYSTEM_STDIO_EXPORTS=1 -DDONT_PROTECT_FILEIO_FUNCTIONS=1 -DSUPPORT_PACKED_STORE=1);;
 vstdlib) flags+=(-DVSTDLIB_DLL_EXPORT=1);;
 mathlib) flags+=(-DMATHLIB_LIB=1 -I"$src/public/mathlib");;
esac
printf '%s\n' "${flags[@]}" > "$out/compile-flags.txt"
printf 'file\tresult\n' > "$out/summary.tsv"
failed=0
objects=()
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  name="${file##*/}"
  log="$out/$name.log"
  obj="$tmp/$name.o"
  echo "Compiling $subsystem/$file"
  if "${prefix}g++" "${flags[@]}" -c "$src/$subsystem/$file" -o "$obj" > "$log" 2>&1 &&
     "${prefix}readelf" -h "$obj" >> "$log" 2>&1 && grep -q AArch64 "$log"; then
    printf '%s\tPASS\n' "$file" >> "$out/summary.tsv"
    objects+=("$obj")
  else
    printf '%s\tFAIL\n' "$file" >> "$out/summary.tsv"
    failed=1
    grep -m 20 -E 'error:|fatal error:' "$log" || true
  fi
done < "$repo_root/tools/manifests/$subsystem.txt"
if (( ${#objects[@]} )); then
  "${prefix}ar" rcs "$tmp/lib$subsystem.a" "${objects[@]}"
  "${prefix}ar" t "$tmp/lib$subsystem.a" > "$out/archive-members.txt"
  "${prefix}nm" -u -C "$tmp/lib$subsystem.a" > "$out/unresolved-symbols.txt"
  if (( failed )); then status=PARTIAL; else status=COMPLETE; fi
else
  status=BLOCKED
fi
printf 'archive\t%s\n' "$status" >> "$out/summary.tsv"
cat "$out/summary.tsv"
exit "$failed"
