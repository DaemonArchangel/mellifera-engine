#!/usr/bin/env bash
# Diagnostic compilation of a disposable pinned checkout. No engine objects retained.
set -euo pipefail
src="$(realpath "${1:?upstream checkout required}")"
out="$(realpath -m "${2:?diagnostic directory required}")"
tier="${3:?tier0 or tier1 required}"
case "$tier" in tier0|tier1) ;; *) exit 2;; esac
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
test "$(git -C "$src" rev-parse HEAD)" = 9f9a2053b7a449ec8389c3eeaad693aa113396ec
mkdir -p "$out"
python3 "$repo_root/tools/apply-horizon-tier1.py" "$src" > "$out/overlay.txt"
: "${DEVKITPRO:?DEVKITPRO not set}"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${prefix}g++" --version > "$out/compiler.txt"
git -C "$src" rev-parse HEAD > "$out/revision.txt"
flags=(-O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DNDEBUG
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public"
  -I"$src/public/tier0" -I"$src/public/tier1" -I"$src/common" -I"$src/$tier"
  -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2")
if [[ "$tier" == tier1 ]]; then
  flags+=(-DTIER1_STATIC_LIB=1)
else
  flags+=(-DTIER0_DLL_EXPORT=1)
  # Preserve truthful build metadata in Source diagnostic logging.
  flags+=("-DWAF_CFLAGS=\"${flags[*]}\"" '-DWAF_LDFLAGS="compile-only diagnostic; no executable link flags"')
fi
printf 'file\tresult\n' > "$out/summary.tsv"
failed=0
objects=()
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  name="${file##*/}"
  log="$out/$name.log"
  obj="$tmp/$name.o"
  if [[ "$file" == *.c ]]; then compiler="${prefix}gcc"; standard=-std=gnu11; else compiler="${prefix}g++"; standard=-std=gnu++11; fi
  extra=()
  if [[ "$tier/$file" == tier0/assert_dialog.cpp ]]; then
    extra+=(-DUSE_SDL=1 -D_snprintf=snprintf)
  fi
  echo "Compiling $tier/$file"
  if "$compiler" "$standard" "${flags[@]}" "${extra[@]}" -c "$src/$tier/$file" -o "$obj" > "$log" 2>&1 &&
    "${prefix}readelf" -h "$obj" >> "$log" 2>&1 && grep -q AArch64 "$log"; then
    printf '%s\tPASS\n' "$file" >> "$out/summary.tsv"
    objects+=("$obj")
  else
    printf '%s\tFAIL\n' "$file" >> "$out/summary.tsv"
    failed=1
    grep -m 12 -E 'error:|fatal error:' "$log" || true
  fi
done < "$repo_root/tools/manifests/$tier.txt"
# Build the original portability support objects separately, for diagnostic linkage.
if [[ "$tier" == tier0 ]]; then
  for support in static_symbols utc_time horizon_thread_services; do
    log="$out/xof-$support.log"
    if "${prefix}g++" -std=gnu++11 "${flags[@]}" -c "$repo_root/platform/$support.cpp" -o "$tmp/xof-$support.o" > "$log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/xof-$support.o" >> "$log" 2>&1 && grep -q AArch64 "$log"; then
      printf 'xof-%s\tPASS\n' "$support" >> "$out/summary.tsv"
      objects+=("$tmp/xof-$support.o")
    else
      printf 'xof-%s\tFAIL\n' "$support" >> "$out/summary.tsv"
      cat "$log"
      failed=1
    fi
  done
fi
# Even a partial archive is useful for symbol diagnostics; never call it a complete library.
if (( ${#objects[@]} )); then
  "${prefix}ar" rcs "$tmp/lib$tier.a" "${objects[@]}"
  "${prefix}ar" t "$tmp/lib$tier.a" > "$out/archive-members.txt"
  "${prefix}nm" -u -C "$tmp/lib$tier.a" > "$out/unresolved-symbols.txt"
  printf 'archive\t%s\n' "$([[ "$failed" == 0 ]] && echo COMPLETE || echo PARTIAL)" >> "$out/summary.tsv"
else
  printf 'archive\tBLOCKED\n' >> "$out/summary.tsv"
fi
cat "$out/summary.tsv"
exit "$failed"
