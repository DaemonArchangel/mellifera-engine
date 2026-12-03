#!/usr/bin/env bash
# Diagnostic compilation of a disposable pinned checkout. No engine objects retained.
set -euo pipefail
src="$(realpath "${1:?upstream checkout required}")"
out="$(realpath -m "${2:?diagnostic directory required}")"
mode="${3:?tier0, tier1, combined, filesystem-combined, math-combined, physics-combined texture-combined or material-combined required}"
case "$mode" in tier0|tier1|combined|filesystem-combined|math-combined|physics-combined|texture-combined|material-combined) ;; *) exit 2;; esac
base_out="$out"
local_nro=""
if [[ $# -gt 3 ]]; then
  [[ "$mode" == combined || "$mode" == filesystem-combined || "$mode" == math-combined || "$mode" == physics-combined || "$mode" == texture-combined || "$mode" == material-combined ]] || { echo "NRO export requires combined mode" >&2; exit 2; }
  if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
    [[ "${MELLIFERA_ENGINE_AUTHORIZED_LOCAL_NRO:-${HIDDEN_ENGINE_AUTHORIZED_LOCAL_NRO:-${XOF_AUTHORIZED_LOCAL_NRO:-0}}}" == 1 ]] || { echo "Local export requires explicit opt-in" >&2; exit 2; }
  fi
  local_nro="$(realpath -m "$4")"
  [[ "$local_nro" == *.nro ]] || { echo "Expected .nro output path" >&2; exit 2; }
fi
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
test "$(git -C "$src" rev-parse HEAD)" = 9f9a2053b7a449ec8389c3eeaad693aa113396ec
git -C "$src" diff --quiet && git -C "$src" diff --cached --quiet || { echo "Use a fresh disposable upstream checkout" >&2; exit 2; }
mkdir -p "$out"
if [[ "$mode" == physics-combined ]]; then
  test "$(git -C "$src/ivp" rev-parse HEAD)" = 47533475e01cbff05fbc3bbe8b4edc485f292cea
  git -C "$src/ivp" diff --quiet && git -C "$src/ivp" diff --cached --quiet || { echo "Use a fresh disposable IVP checkout" >&2; exit 2; }
fi
if [[ "$mode" == texture-combined || "$mode" == material-combined ]]; then
  test "$(git -C "$src/thirdparty" rev-parse HEAD)" = c5b901ecef515ea068fa8b8a19ca5cd5353905cb
  git -C "$src/thirdparty" diff --quiet && git -C "$src/thirdparty" diff --cached --quiet
  git -C "$src/thirdparty" rev-parse HEAD > "$out/thirdparty-revision.txt"
fi
python3 "$repo_root/tools/apply-horizon-tier1.py" "$src" > "$out/overlay.txt"
if [[ "$mode" == material-combined ]]; then
  python3 "$repo_root/tools/apply-horizon-material.py" "$src" > "$out/material-overlay.txt"
fi
if [[ "$mode" == physics-combined ]]; then
  python3 "$repo_root/tools/apply-horizon-physics.py" "$src" > "$out/physics-overlay.txt"
fi
: "${DEVKITPRO:?DEVKITPRO not set}"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${prefix}g++" --version > "$out/compiler.txt"
git -C "$src" rev-parse HEAD > "$out/revision.txt"
compile_tier() (
  tier="$1"
  out="$2"
  source_dir="$tier"
  case "$tier" in shaderlib|shaderapiempty) source_dir="materialsystem/$tier";; esac
  mkdir -p "$out" "$tmp/$tier"
  if [[ "$out" != "$base_out" ]]; then
    cp "$base_out/compiler.txt" "$base_out/revision.txt" "$base_out/overlay.txt" "$out/"
  fi
flags=(-O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DNDEBUG
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src" -I"$src/public"
  -I"$src/public/tier0" -I"$src/public/tier1" -I"$src/public/tier2" -I"$src/public/vstdlib" -I"$src/common" -I"$src/$source_dir"
  -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2")
if [[ "$tier" != tier0 ]]; then
  flags+=(-DTIER1_STATIC_LIB=1)
else
  flags+=(-DTIER0_DLL_EXPORT=1)
  # Preserve truthful build metadata in Source diagnostic logging.
  flags+=("-DWAF_CFLAGS=\"${flags[*]}\"" '-DWAF_LDFLAGS="compile-only diagnostic; no executable link flags"')
fi
case "$tier" in
  filesystem) flags+=(-DFILESYSTEM_STDIO_EXPORTS=1 -DDONT_PROTECT_FILEIO_FUNCTIONS=1 -DSUPPORT_PACKED_STORE=1);;
  vstdlib) flags+=(-DVSTDLIB_DLL_EXPORT=1);;
  mathlib) flags+=(-DMATHLIB_LIB=1 -I"$src/public/mathlib");;
  bitmap|vtf|materialsystem|shaderlib|shaderapiempty) flags+=(-DDX_TO_GL_ABSTRACTION -DGL_GLEXT_PROTOTYPES -DUSE_SDL=1 -DFAST_MATERIALVAR_ACCESS=1 -I"$src/materialsystem" -I"$src/thirdparty/stb");;
esac
case "$tier" in
  materialsystem) flags+=(-DDEFINE_MATERIALSYSTEM_INTERFACE -DMATERIALSYSTEM_EXPORTS -Dstrncpy=use_Q_strncpy_instead -D_snprintf=use_Q_snprintf_instead);;
  shaderapiempty) flags+=(-DSHADER_DLL_EXPORT -DPROTECTED_THINGS_ENABLE);;
esac
# devkitA64 emits static finalizers in .fini_array, not __cxa_atexit.
# Trace material-owned functions only; keep the original finalizer ABI/order.
if [[ "$mode" == material-combined ]]; then
  case "$tier" in
    materialsystem|shaderlib|shaderapiempty) flags+=(-finstrument-functions);;
  esac
fi
printf 'file\tresult\n' > "$out/summary.tsv"
failed=0
objects=()
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  # In a single executable the shared allocator shim must have exactly one owner.
  # Independent manifests still compile every original entry.
  if [[ ( "$mode" == filesystem-combined || "$mode" == physics-combined || "$mode" == texture-combined || "$mode" == material-combined ) && "$tier" == vstdlib && "$file" == ../public/tier0/memoverride.cpp ]]; then
    printf '%s\tSHARED (filesystem owner)\n' "$file" >> "$out/summary.tsv"
    continue
  fi
  if [[ "$mode" == material-combined && ( "$tier" == materialsystem || "$tier" == shaderapiempty ) && "${file##*/}" == memoverride.cpp ]]; then
    printf '%s\tSHARED (filesystem owner)\n' "$file" >> "$out/summary.tsv"
    continue
  fi
  name="${file##*/}"
  log="$out/$name.log"
  obj="$tmp/$tier/$name.o"
  if [[ "$file" == *.c ]]; then compiler="${prefix}gcc"; standard=-std=gnu11; else compiler="${prefix}g++"; standard=-std=gnu++11; fi
  extra=()
  if [[ "$tier/$file" == tier0/assert_dialog.cpp ]]; then
    extra+=(-DUSE_SDL=1 -D_snprintf=snprintf)
  fi
  echo "Compiling $source_dir/$file"
  if "$compiler" "$standard" "${flags[@]}" "${extra[@]}" -c "$src/$source_dir/$file" -o "$obj" > "$log" 2>&1 &&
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
  support_files=(static_symbols utc_time horizon_thread_services)
elif [[ "$tier" == tier1 ]]; then
  support_files=(module_registry source_module_adapter)
else
  support_files=()
fi
  for support in "${support_files[@]}"; do
    log="$out/mellifera-engine-$support.log"
    if "${prefix}g++" -std=gnu++11 "${flags[@]}" -c "$repo_root/platform/$support.cpp" -o "$tmp/$tier/mellifera-engine-$support.o" > "$log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$tier/mellifera-engine-$support.o" >> "$log" 2>&1 && grep -q AArch64 "$log"; then
      printf 'mellifera-engine-%s\tPASS\n' "$support" >> "$out/summary.tsv"
      objects+=("$tmp/$tier/mellifera-engine-$support.o")
    else
      printf 'mellifera-engine-%s\tFAIL\n' "$support" >> "$out/summary.tsv"
      cat "$log"
      failed=1
    fi
  done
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
)

if [[ "$mode" != combined && "$mode" != filesystem-combined && "$mode" != math-combined && "$mode" != physics-combined && "$mode" != texture-combined && "$mode" != material-combined ]]; then
  compile_tier "$mode" "$base_out"
  exit $?
fi

failed=0
compile_tier tier0 "$base_out/tier0" || failed=1
compile_tier tier1 "$base_out/tier1" || failed=1
if [[ "$mode" == filesystem-combined || "$mode" == physics-combined || "$mode" == texture-combined || "$mode" == material-combined ]]; then
  for lib in vpklib tier2 vstdlib filesystem; do
    compile_tier "$lib" "$base_out/$lib" || failed=1
  done
fi
if [[ "$mode" == math-combined || "$mode" == physics-combined || "$mode" == texture-combined || "$mode" == material-combined ]]; then
  compile_tier mathlib "$base_out/mathlib" || failed=1
fi
if [[ "$mode" == physics-combined ]]; then
  source "$repo_root/tools/compile-physics-target.sh"
  for lib in hk_base hk_math havana_constraints ivp_compactbuilder ivp_physics vphysics; do
    compile_physics_target "$lib" "$base_out/$lib" "$tmp" filesystem || failed=1
  done
fi
if [[ "$mode" == texture-combined || "$mode" == material-combined ]]; then
  for lib in bitmap vtf; do
    compile_tier "$lib" "$base_out/$lib" || failed=1
  done
fi
if [[ "$mode" == material-combined ]]; then
  for lib in shaderlib materialsystem shaderapiempty; do
    compile_tier "$lib" "$base_out/$lib" || failed=1
  done
fi
printf 'check\tresult\n' > "$base_out/link-summary.tsv"
if (( failed )); then
  printf 'combined-link\tBLOCKED (compile failure)\n' >> "$base_out/link-summary.tsv"
  exit 1
fi

# Relocatable whole-archive link resolves internal cross-library dependencies and
# surfaces duplicate strong definitions without pretending external symbols are resolved.
if "${prefix}ld" -r -o "$tmp/combined.o" --whole-archive "$tmp/libtier0.a" "$tmp/libtier1.a" --no-whole-archive > "$base_out/relocatable-link.log" 2>&1; then
  "${prefix}nm" -u -C "$tmp/combined.o" > "$base_out/combined-undefined.txt"
  "${prefix}readelf" -h "$tmp/combined.o" >> "$base_out/relocatable-link.log"
  printf 'whole-archive-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
else
  cat "$base_out/relocatable-link.log"
  printf 'whole-archive-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
  failed=1
fi

linkflags=(-std=gnu++11 -O0 -g -fsigned-char -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
  -ffunction-sections -fdata-sections -D__SWITCH__ -DXOF_HORIZON=1 -DPOSIX=1 -D_POSIX=1
  -DPLATFORM_POSIX=1 -DGNUC -DCOMPILER_GCC=1 -DNO_HOOK_MALLOC -DNO_MEMOVERRIDE_NEW_DELETE=1 -DNDEBUG -DTIER1_STATIC_LIB=1
  -I"$repo_root/platform" -I"$DEVKITPRO/libnx/include" -I"$src/public" -I"$src/public/tier0" -I"$src/public/tier1" -I"$src/common"
  -specs="$DEVKITPRO/libnx/switch.specs" -L"$DEVKITPRO/libnx/lib" -L"$DEVKITPRO/portlibs/switch/lib")
sdl=(-lSDL2)
if command -v pkg-config >/dev/null &&
   PKG_CONFIG_LIBDIR="$DEVKITPRO/portlibs/switch/lib/pkgconfig" pkg-config --exists sdl2; then
  read -r -a sdl <<< "$(PKG_CONFIG_LIBDIR="$DEVKITPRO/portlibs/switch/lib/pkgconfig" pkg-config --static --libs sdl2)"
fi
# Texture closure is scoped to CPU bitmap/VTF, not renderer dependencies.
if [[ "$mode" == texture-combined ]]; then
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid build revision" >&2; exit 2; }
  printf '%s\n' "$revision" > "$base_out/build-revision.txt"
  texture_archives=("$tmp/libvtf.a" "$tmp/libbitmap.a")
  archives=("${texture_archives[@]}" "$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/texture-combined.o" > "$base_out/texture-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/texture-combined.o" > "$base_out/texture-undefined.txt"
    printf 'texture-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'texture-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/texture-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${texture_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/texture-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/texture-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No texture symbol roots" >&2; exit 1; fi
  for check in texture-smoke texture-export-closure; do
    extra=()
    if [[ "$check" == texture-export-closure ]]; then extra=("${roots[@]}"); fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "-DXOF_REVISION=\"$revision\"" \
        "$repo_root/tests/texture_runtime.cpp" -Wl,--gc-sections "${extra[@]}" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -Wl,-Map,"$base_out/$check.map" -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == texture-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/texture-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/texture-required-symbols.txt" "$base_out/texture-linked-symbols.txt" > "$base_out/texture-missing-symbols.txt"
        if [[ -s "$base_out/texture-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing roots)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/texture-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if (( failed == 0 )); then
    if elf2nro "$tmp/texture-smoke.elf" "$tmp/texture-runtime.nro" > "$base_out/texture-package.log" 2>&1 && test -s "$tmp/texture-runtime.nro"; then
      printf 'texture-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/texture-runtime.nro" "$local_nro"
      fi
    else
      printf 'texture-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      cat "$base_out/texture-package.log"
      failed=1
    fi
  else
    printf 'texture-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Keep the headless shader module logically separate from MaterialSystem.
# A joint relocatable audit is deliberately strict; it exposes shared globals.
if [[ "$mode" == material-combined ]]; then
  foundation=("$tmp/libvtf.a" "$tmp/libbitmap.a" "$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  material=("$tmp/libmaterialsystem.a" "$tmp/libshaderlib.a")
  empty=("$tmp/libshaderapiempty.a")
  for check in material-relocatable empty-relocatable material-joint-relocatable; do
    case "$check" in
      material-relocatable) inputs=("${material[@]}" "${foundation[@]}");;
      empty-relocatable) inputs=("${empty[@]}" "${foundation[@]}");;
      material-joint-relocatable) inputs=("${material[@]}" "${empty[@]}" "${foundation[@]}");;
    esac
    if "${prefix}ld" -r --whole-archive "${inputs[@]}" --no-whole-archive -o "$tmp/$check.o" > "$base_out/$check.log" 2>&1; then
      "${prefix}nm" -u -C "$tmp/$check.o" > "$base_out/$check-undefined.txt"
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Two independent executables intentionally avoid duplicate factory registrations.
  # This roots real interface constructors and vtables, not fake dependency stubs.
  for check in material-factory-link empty-factory-link material-joint-factory-link; do
    if [[ "$check" == material-factory-link ]]; then
      inputs=("${material[@]}"); define=-DMELLIFERA_EMPTY_FACTORY=0
    elif [[ "$check" == empty-factory-link ]]; then
      inputs=("${empty[@]}"); define=-DMELLIFERA_EMPTY_FACTORY=1
    else
      inputs=("${material[@]}" "${empty[@]}"); define=-DMELLIFERA_EMPTY_FACTORY=2
    fi
    if "${prefix}g++" "${linkflags[@]}" -DDX_TO_GL_ABSTRACTION -DMATHLIB_LIB=1 "$define" -Wl,-u,g_FileSystem_Stdio \
        "$repo_root/tests/material_factory_link.cpp" "$repo_root/tests/material_exit_trace.cpp" -Wl,--gc-sections -Wl,--start-group \
        -Wl,--whole-archive "${inputs[@]}" -Wl,--no-whole-archive "${foundation[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -Wl,-Map,"$base_out/$check.map" -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # Only package after all existing gates pass; run actual factory/lifecycle on hardware.
  if (( failed == 0 )); then
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
      revision="${GITHUB_SHA:?missing Actions checkout revision}"
    else
      revision="$(git -C "$repo_root" rev-parse HEAD)"
    fi
    [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid build revision" >&2; exit 2; }
    printf '%s\n' "$revision" > "$base_out/build-revision.txt"
    if "${prefix}g++" "${linkflags[@]}" -DDX_TO_GL_ABSTRACTION -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
        "$repo_root/tests/material_runtime.cpp" "$repo_root/tests/material_exit_trace.cpp" -Wl,--gc-sections -Wl,--start-group \
        -Wl,--whole-archive "${material[@]}" "${empty[@]}" -Wl,--no-whole-archive "${foundation[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -Wl,-Map,"$base_out/material-runtime.map" -o "$tmp/material-runtime.elf" > "$base_out/material-runtime-package.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/material-runtime.elf" >> "$base_out/material-runtime-package.log" && grep -q AArch64 "$base_out/material-runtime-package.log" &&
        "${prefix}nm" -n -C "$tmp/material-runtime.elf" > "$base_out/material-runtime-symbols.txt" &&
        grep -E ' (__cyg_profile_func_enter|__cyg_profile_func_exit|__fini_array_start|__fini_array_end)
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      if [[ -f "$base_out/material-runtime-symbols.txt" ]]; then
        grep -E "cyg_profile|fini_array|mellifera_exit" "$base_out/material-runtime-symbols.txt" || true
      fi
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
 "$base_out/material-runtime-symbols.txt" >> "$base_out/material-runtime-package.log" &&
        grep -q ' __cyg_profile_func_enter
        grep -q '_GLOBAL__sub_D_' "$base_out/material-runtime-symbols.txt" &&
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
 "$base_out/material-runtime-symbols.txt" &&
        grep -q ' __cyg_profile_func_exit
        grep -q '_GLOBAL__sub_D_' "$base_out/material-runtime-symbols.txt" &&
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
 "$base_out/material-runtime-symbols.txt" &&
        grep -q ' __fini_array_start
        grep -q '_GLOBAL__sub_D_' "$base_out/material-runtime-symbols.txt" &&
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
 "$base_out/material-runtime-symbols.txt" &&
        grep -q ' __fini_array_end
        grep -q '_GLOBAL__sub_D_' "$base_out/material-runtime-symbols.txt" &&
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
 "$base_out/material-runtime-symbols.txt" &&
        grep -q '_GLOBAL__sub_D_' "$base_out/material-runtime-symbols.txt" &&
        elf2nro "$tmp/material-runtime.elf" "$tmp/material-runtime.nro" >> "$base_out/material-runtime-package.log" 2>&1 &&
        test -s "$tmp/material-runtime.nro"; then
      printf 'material-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
      if [[ -n "$local_nro" ]]; then
        mkdir -p "$(dirname "$local_nro")"
        cp "$tmp/material-runtime.nro" "$local_nro"
      fi
    else
      printf 'material-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/material-runtime-package.log"
      failed=1
    fi
  else
    printf 'material-runtime-package\tBLOCKED\n' >> "$base_out/link-summary.tsv"
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Combined physics closure: six physics archives plus all seven validated
# foundation/math archives. Never suppress unresolved references.
if [[ "$mode" == physics-combined ]]; then
  physics_archives=("$tmp/libvphysics.a" "$tmp/libhavana_constraints.a" "$tmp/libivp_compactbuilder.a" "$tmp/libivp_physics.a" "$tmp/libhk_math.a" "$tmp/libhk_base.a")
  foundation_archives=("$tmp/libmathlib.a" "$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  archives=("${physics_archives[@]}" "${foundation_archives[@]}")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/physics-combined.o" > "$base_out/physics-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/physics-combined.o" > "$base_out/physics-undefined.txt"
    printf 'physics-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'physics-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/physics-relocatable.log"
    failed=1
  fi
  "${prefix}nm" -g --defined-only -P "${physics_archives[@]}" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/physics-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then echo "No physics exported symbols found" >&2; exit 1; fi
  echo "Physics strong symbol roots: ${#roots[@]}"
  for check in physics-smoke physics-export-closure; do
    if [[ "$check" == physics-smoke ]]; then
      keep=()
      inputs=(-Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive "${physics_archives[@]:1}" "${foundation_archives[@]}")
    else
      keep=("${roots[@]}")
      inputs=(-Wl,--whole-archive "${physics_archives[@]}" -Wl,--no-whole-archive "${foundation_archives[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/physics_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == physics-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/physics-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/physics-required-symbols.txt" "$base_out/physics-linked-symbols.txt" > "$base_out/physics-missing-symbols.txt"
        if [[ -s "$base_out/physics-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          head -n 100 "$base_out/physics-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 "-DXOF_REVISION=\"$revision\"" -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/physics_runtime.cpp" -Wl,--gc-sections -Wl,--start-group -Wl,--whole-archive "$tmp/libvphysics.a" -Wl,--no-whole-archive \
      "${physics_archives[@]:1}" "${foundation_archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/physics-runtime.elf" > "$base_out/physics-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/physics-runtime.elf" "$tmp/physics-runtime.nro" >> "$base_out/physics-runtime-package.log" 2>&1 &&
      test -s "$tmp/physics-runtime.nro"; then
    printf 'physics-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/physics-runtime.nro" "$local_nro"
    fi
  else
    printf 'physics-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/physics-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Mathlib has independent full-archive and selective link gates against Tier0/1.
if [[ "$mode" == math-combined ]]; then
  archives=("$tmp/libmathlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r --whole-archive "${archives[@]}" --no-whole-archive -o "$tmp/math-combined.o" > "$base_out/math-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/math-combined.o" > "$base_out/math-undefined.txt"
    printf 'math-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/math-relocatable.log"
    failed=1
  fi
  # Root every strong exported MathLib definition, rather than disabling
  # section collection globally (which also retains unrelated Mesa code).
  # This is a math-library closure gate, not a complete engine link.
  "${prefix}nm" -g --defined-only -P "$tmp/libmathlib.a" |
    awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-required-symbols.txt"
  roots=()
  while IFS= read -r symbol; do roots+=("-Wl,--undefined=$symbol"); done < "$base_out/math-required-symbols.txt"
  if (( ${#roots[@]} == 0 )); then
    echo "No MathLib exported definitions found" >&2
    exit 1
  fi
  echo "MathLib strong symbol roots: ${#roots[@]}"
  for check in math-smoke math-export-closure; do
    if [[ "$check" == math-smoke ]]; then
      inputs=("${archives[@]}")
      keep=()
    else
      inputs=(-Wl,--whole-archive "$tmp/libmathlib.a" -Wl,--no-whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a")
      keep=("${roots[@]}")
    fi
    if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
        -Wl,--gc-sections "${keep[@]}" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
        "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" && grep -q AArch64 "$base_out/$check.log"; then
      if [[ "$check" == math-export-closure ]]; then
        "${prefix}nm" -g --defined-only -P "$tmp/$check.elf" |
          awk '$2 ~ /^[TDBRSG]$/ {print $1}' | LC_ALL=C sort -u > "$base_out/math-linked-symbols.txt"
        LC_ALL=C comm -23 "$base_out/math-required-symbols.txt" "$base_out/math-linked-symbols.txt" > "$base_out/math-missing-symbols.txt"
        if [[ -s "$base_out/math-missing-symbols.txt" ]]; then
          printf '%s\tFAIL (missing exported definitions)\n' "$check" >> "$base_out/link-summary.tsv"
          cat "$base_out/math-missing-symbols.txt"
          failed=1
          continue
        fi
      fi
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  # Preserve the unrestricted no-GC diagnostic separately. It currently pulls
  # unrelated platform/SDL/Mesa dependencies into the link. Do not call it PASS
  # on failure; defer this broader gate to full engine integration.
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" "$repo_root/tests/mathlib_link.cpp" \
      -Wl,--start-group -Wl,--no-gc-sections -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/math-unpruned.elf" > "$base_out/math-unpruned.log" 2>&1; then
    printf 'math-unpruned-audit\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'math-unpruned-audit\tFAIL (non-gating full-platform audit)\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-unpruned.log"
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" -DMATHLIB_LIB=1 -I"$src/public/mathlib" -I"$src/mathlib" "-DXOF_REVISION=\"$revision\"" \
      "$repo_root/tests/mathlib_runtime.cpp" -Wl,--gc-sections -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
      -o "$tmp/math-runtime.elf" > "$base_out/math-runtime-package.log" 2>&1 &&
      elf2nro "$tmp/math-runtime.elf" "$tmp/math-runtime.nro" >> "$base_out/math-runtime-package.log" 2>&1 &&
      test -s "$tmp/math-runtime.nro"; then
    printf 'math-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/math-runtime.nro" "$local_nro"
    fi
  else
    printf 'math-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/math-runtime-package.log"
    failed=1
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi
# Filesystem dependency group: preserve the isolated Tier0/Tier1 regression.
# Strict whole archive audit is separate from selective executable linkage.
if [[ "$mode" == filesystem-combined ]]; then
  archives=("$tmp/libfilesystem.a" "$tmp/libvpklib.a" "$tmp/libtier2.a" "$tmp/libvstdlib.a" "$tmp/libtier1.a" "$tmp/libtier0.a")
  if "${prefix}ld" -r -o "$tmp/filesystem-combined.o" --whole-archive "${archives[@]}" --no-whole-archive > "$base_out/filesystem-relocatable.log" 2>&1; then
    "${prefix}nm" -u -C "$tmp/filesystem-combined.o" > "$base_out/filesystem-undefined.txt"
    printf 'filesystem-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'filesystem-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    cat "$base_out/filesystem-relocatable.log"
    failed=1
  fi
  for check in filesystem-smoke filesystem-full-archive; do
    if [[ "$check" == filesystem-smoke ]]; then
      inputs=(-Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio "${archives[@]}")
    else
      inputs=(-Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive)
    fi
    if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/filesystem_link.cpp" -Wl,--start-group "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
       "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
       grep -q AArch64 "$base_out/$check.log"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 120 "$base_out/$check.log"
      failed=1
    fi
  done
  # The runtime probe uses the real stdio filesystem singleton and CVar factory.
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    revision="${GITHUB_SHA:?missing Actions checkout revision}"
  else
    revision="$(git -C "$repo_root" rev-parse HEAD)"
  fi
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
  if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
      "$repo_root/tests/filesystem_runtime.cpp" -Wl,--start-group "${archives[@]}" \
      "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/filesystem-runtime.elf" > "$base_out/filesystem-runtime.log" 2>&1 &&
      elf2nro "$tmp/filesystem-runtime.elf" "$tmp/filesystem-runtime.nro" >> "$base_out/filesystem-runtime.log" 2>&1 &&
      test -s "$tmp/filesystem-runtime.nro"; then
    printf 'filesystem-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
    if [[ -n "$local_nro" && "$failed" == 0 ]]; then
      mkdir -p "$(dirname "$local_nro")"
      cp "$tmp/filesystem-runtime.nro" "$local_nro"
    fi
  else
    printf 'filesystem-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/filesystem-runtime.log"
    failed=1
  fi
  # Independent executables isolate asynchronous worker failures from VPK parsing.
  for asset_mode in async vpk bsp; do
    async_define=0
    [[ "$asset_mode" != async ]] || async_define=1
    check="$asset_mode-runtime-package"
    asset_source="$repo_root/tests/asset_runtime.cpp"
    [[ "$asset_mode" != bsp ]] || asset_source="$repo_root/tests/bsp_runtime.cpp"
    if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" "-DMELLIFERA_ASYNC_TEST=$async_define" -Wl,--gc-sections -Wl,-u,g_FileSystem_Stdio \
        "$asset_source" -Wl,--start-group "${archives[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
        -o "$tmp/$asset_mode-runtime.elf" > "$base_out/$check.log" 2>&1 &&
        elf2nro "$tmp/$asset_mode-runtime.elf" "$tmp/$asset_mode-runtime.nro" >> "$base_out/$check.log" 2>&1 &&
        test -s "$tmp/$asset_mode-runtime.nro"; then
      printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/$check.log"
      failed=1
    fi
  done
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    for asset_mode in async vpk bsp; do
      cp "$tmp/$asset_mode-runtime.nro" "$(dirname "$local_nro")/mellifera-engine-$asset_mode-runtime.nro"
    done
  fi
  cat "$base_out/link-summary.tsv"
  exit "$failed"
fi

# Both attempts use the same archives. No unresolved-symbol suppression or fake stubs.
for check in foundation-smoke full-archive; do
  if [[ "$check" == foundation-smoke ]]; then
    inputs=(-Wl,--gc-sections -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a")
  else
    inputs=(-Wl,--start-group -Wl,--whole-archive "$tmp/libtier1.a" "$tmp/libtier0.a" -Wl,--no-whole-archive)
  fi
  if "${prefix}g++" "${linkflags[@]}" "$repo_root/tests/foundation_link.cpp" "${inputs[@]}" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined -o "$tmp/$check.elf" > "$base_out/$check.log" 2>&1 &&
     "${prefix}readelf" -h "$tmp/$check.elf" >> "$base_out/$check.log" &&
     grep -q AArch64 "$base_out/$check.log"; then
    printf '%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
  else
    printf '%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
    tail -n 80 "$base_out/$check.log"
    failed=1
  fi
done
# Build a real runtime probe and package it in the temporary directory.
# Export only with explicit output path; CI export is limited to private repository runs.
# The Actions checkout is owned by the host runner, not the container UID.
# Use the trusted checkout revision provided by Actions rather than re-opening Git.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  revision="${GITHUB_SHA:?missing Actions checkout revision}"
else
  revision="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid checkout revision" >&2; exit 2; }
cat "$base_out/link-summary.tsv"
if "${prefix}g++" "${linkflags[@]}" "-DXOF_REVISION=\"$revision\"" -Wl,--gc-sections "$repo_root/tests/foundation_runtime.cpp" \
   -Wl,--start-group "$tmp/libtier1.a" "$tmp/libtier0.a" "${sdl[@]}" -lnx -lm -Wl,--end-group -Wl,--no-undefined \
   -o "$tmp/foundation-runtime.elf" > "$base_out/foundation-runtime.log" 2>&1 &&
   elf2nro "$tmp/foundation-runtime.elf" "$tmp/foundation-runtime.nro" >> "$base_out/foundation-runtime.log" 2>&1 &&
   test -s "$tmp/foundation-runtime.nro"; then
  printf 'foundation-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  if [[ -n "$local_nro" && "$failed" == 0 ]]; then
    mkdir -p "$(dirname "$local_nro")"
    cp "$tmp/foundation-runtime.nro" "$local_nro"
    echo "Test NRO: $local_nro"
  fi
else
  printf 'foundation-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
  tail -n 80 "$base_out/foundation-runtime.log"
  failed=1
fi
cat "$base_out/link-summary.tsv"
exit "$failed"
