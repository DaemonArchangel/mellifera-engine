#!/usr/bin/env bash
# Shared implementation. Caller verifies pinned checkouts and applies overlays once.
compile_physics_target() (
  set -euo pipefail
  target="$1"
  out="$2"
  archive_dir="$3"
  shared_allocator="${4:-none}"
  tmp="$archive_dir/physics-$target"
  mkdir -p "$out" "$tmp"
  python3 "$repo_root/tools/physics-waf-manifest.py" "$src" "$target" "$out"
  "${prefix}g++" --version > "$out/compiler.txt"
  printf 'engine\t%s\nivp\t%s\n' "$(git -C "$src" rev-parse HEAD)" "$(git -C "$src/ivp" rev-parse HEAD)" > "$out/revisions.tsv"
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
  # The legacy IVP raycast-airboat unit targets an older IVP_Car_System
  # interface and defines the same helper constructor as CPhysics_Airboat.
  # The actual Source vehicle factory selects CPhysics_Airboat. Preserve
  # standalone compile diagnostics but omit the obsolete implementation
  # from the integrated Source physics archive; no unresolved symbol stubs.
  if [[ "$shared_allocator" == filesystem && "$target" == ivp_physics && "$file" == ivp/ivp_controller/ivp_controller_airboat.cpp ]]; then
    printf '%s\tEXCLUDED (legacy airboat; Source vehicle factory uses CPhysics_Airboat)\n' "$file" >> "$out/summary.tsv"
    continue
  fi
  if [[ "$shared_allocator" == filesystem && "$file" == public/tier0/memoverride.cpp ]]; then
    printf '%s\tSHARED (filesystem owner)\n' "$file" >> "$out/summary.tsv"
    continue
  fi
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
if (( failed == 0 && index > 0 )); then
  cp "$tmp/lib$target.a" "$archive_dir/lib$target.a"
else
  exit 1
fi

)
