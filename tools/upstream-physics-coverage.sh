#!/usr/bin/env bash
# Compile real pinned physics translation units, independently of the validated foundation.
set -euo pipefail
src="$(realpath "${1:?pinned engine checkout}")"
out="$(realpath -m "${2:?diagnostic output}")"
target="${3:?physics target}"
case "$target" in hk_base|hk_math|havana_constraints|ivp_compactbuilder|ivp_physics|vphysics) ;; *) exit 2;; esac
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
engine_pin=9f9a2053b7a449ec8389c3eeaad693aa113396ec
ivp_pin=47533475e01cbff05fbc3bbe8b4edc485f292cea
test "$(git -C "$src" rev-parse HEAD)" = "$engine_pin"
test "$(git -C "$src/ivp" rev-parse HEAD)" = "$ivp_pin"
git -C "$src" diff --quiet && git -C "$src" diff --cached --quiet
git -C "$src/ivp" diff --quiet && git -C "$src/ivp" diff --cached --quiet
mkdir -p "$out"
python3 "$repo_root/tools/physics-waf-manifest.py" "$src" "$target" "$out"
python3 "$repo_root/tools/apply-horizon-tier1.py" "$src" > "$out/foundation-overlay.txt"
python3 "$repo_root/tools/apply-horizon-physics.py" "$src" > "$out/physics-overlay.txt"
: "${DEVKITPRO:?DEVKITPRO not set}"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${prefix}g++" --version > "$out/compiler.txt"
printf 'engine\t%s\nivp\t%s\n' "$engine_pin" "$ivp_pin" > "$out/revisions.tsv"
# Waf configure accumulates these physics definitions. Do not fake Linux
# or x86 architecture macros. No -fpermissive, unsafe FP flags or error suppression.
flags=(-std=gnu++11 -O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPLATFORM_64BITS=1 -DPOSIX=1 -D_POSIX=1
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNDEBUG
  -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DTIER1_STATIC_LIB=1 -DMATHLIB_LIB=1
  -DVPHYSICS_EXPORTS -DHAVANA_CONSTRAINTS -DHAVOK_MOPP -DIVP_VERSION_SDK
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public" -I"$src/public/tier0"
  -I"$src/public/tier1" -I"$src/public/tier2" -I"$src/public/vstdlib" -I"$src/public/mathlib"
  -I"$src/common" -I"$DEVKITPRO/portlibs/switch/include")
while IFS= read -r include; do flags+=("-I$src/$include"); done < "$out/includes.txt"
printf '%s\n' "${flags[@]}" > "$out/compile-flags.txt"
printf 'source\tresult\n' > "$out/summary.tsv"
failed=0
index=0
objects=()
while IFS= read -r file; do
  index=$((index+1))
  name="${file##*/}"
  log="$out/$index-$name.log"
  obj="$tmp/$index-$name.o"
  echo "Compiling $file"
  if "${prefix}g++" "${flags[@]}" -c "$src/$file" -o "$obj" > "$log" 2>&1 &&
     "${prefix}readelf" -h "$obj" >> "$log" 2>&1 && grep -q AArch64 "$log"; then
    printf '%s\tPASS\n' "$file" >> "$out/summary.tsv"
    objects+=("$obj")
  else
    printf '%s\tFAIL\n' "$file" >> "$out/summary.tsv"
    failed=$((failed+1))
    grep -m 15 -E 'error:|fatal error:' "$log" || tail -n 15 "$log"
  fi
done < "$out/sources.txt"
status=BLOCKED
if (( ${#objects[@]} )); then
  "${prefix}ar" rcs "$tmp/lib$target.a" "${objects[@]}"
  "${prefix}ar" t "$tmp/lib$target.a" > "$out/archive-members.txt"
  "${prefix}nm" -u -C "$tmp/lib$target.a" > "$out/unresolved-symbols.txt"
  if (( failed )); then status=PARTIAL; else status=COMPLETE; fi
fi
printf 'archive\t%s\n' "$status" >> "$out/summary.tsv"
printf 'coverage\t%d/%d\n' "${#objects[@]}" "$index" >> "$out/summary.tsv"
cat "$out/summary.tsv"
(( failed == 0 && index > 0 ))
