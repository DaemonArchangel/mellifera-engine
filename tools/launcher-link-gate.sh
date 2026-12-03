# Sourced only by the separate launcher link workflow, after baseline material gates.
launcher_link_gate() {
  local p obj check
  python3 "$repo_root/tools/apply-horizon-launcher.py" "$src" > "$base_out/launcher-overlay.txt" || return 1
  local -a launcher_objects=()
  for p in appframework/sdlmgr.cpp togl/linuxwin/glentrypoints.cpp; do
    obj="$tmp/$(basename "$p").o"
    check="$(basename "$p" .cpp)"
    if "$prefix"g++ "${linkflags[@]}" -DUSE_SDL=1 -DDX_TO_GL_ABSTRACTION -DGL_GLEXT_PROTOTYPES -DTOGL_DLL_EXPORT=1 -DMATHLIB_LIB=1 \
       -I"$src" -I"$src/public/tier2" -I"$src/public/vstdlib" -I"$src/appframework" -I"$src/togl" \
       -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2" \
       -c "$src/$p" -o "$obj" > "$base_out/launcher-$check.log" 2>&1 &&
       "$prefix"readelf -h "$obj" >> "$base_out/launcher-$check.log" &&
       grep -q AArch64 "$base_out/launcher-$check.log"; then
      "$prefix"nm -C -u "$obj" > "$base_out/launcher-$check-undefined.txt"
      launcher_objects+=("$obj")
      printf 'launcher-%s\tPASS\n' "$check" >> "$base_out/link-summary.tsv"
    else
      printf 'launcher-%s\tFAIL\n' "$check" >> "$base_out/link-summary.tsv"
      tail -n 100 "$base_out/launcher-$check.log"
      return 1
    fi
  done
  if "$prefix"ld -r "${launcher_objects[@]}" --whole-archive "${material[@]}" "${empty[@]}" "${foundation[@]}" --no-whole-archive \
      -o "$tmp/launcher-joint.o" > "$base_out/launcher-joint-relocatable.log" 2>&1; then
    "$prefix"nm -C -u "$tmp/launcher-joint.o" > "$base_out/launcher-joint-undefined.txt"
    printf 'launcher-joint-relocatable\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'launcher-joint-relocatable\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 100 "$base_out/launcher-joint-relocatable.log"
    return 1
  fi
  if "$prefix"g++ "${linkflags[@]}" -DUSE_SDL=1 -DDX_TO_GL_ABSTRACTION -DMATHLIB_LIB=1 \
      -I"$src" -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2" \
      -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/launcher_material_link.cpp" "$repo_root/tests/material_exit_trace.cpp" \
      "${launcher_objects[@]}" -Wl,--gc-sections -Wl,--start-group \
      -Wl,--whole-archive "${material[@]}" "${empty[@]}" -Wl,--no-whole-archive "${foundation[@]}" "${sdl[@]}" \
      -lnx -lm -Wl,--end-group -Wl,--no-undefined -Wl,-Map,"$base_out/launcher-material.map" \
      -o "$tmp/launcher-material.elf" > "$base_out/launcher-material-link.log" 2>&1 &&
      "$prefix"readelf -h "$tmp/launcher-material.elf" >> "$base_out/launcher-material-link.log" &&
      grep -q AArch64 "$base_out/launcher-material-link.log"; then
    "$prefix"nm -n -C "$tmp/launcher-material.elf" > "$base_out/launcher-material-symbols.txt"
    if grep -Fq 'CreateSDLMgr()' "$base_out/launcher-material-symbols.txt" &&
       grep -Fq 'GetOpenGLEntryPoints' "$base_out/launcher-material-symbols.txt" &&
       grep -Fq 'CMaterialSystem::Connect(' "$base_out/launcher-material-symbols.txt" &&
       grep -Eq '[[:space:]]T[[:space:]]+VStdLib_GetICVarFactory$' "$base_out/launcher-material-symbols.txt" &&
       grep -Fq 'CCvar::QueryInterface(' "$base_out/launcher-material-symbols.txt"; then
      printf 'launcher-material-link\tPASS\n' >> "$base_out/link-summary.tsv"
    else
      printf 'launcher-material-link\tFAIL (missing retained implementations)\n' >> "$base_out/link-summary.tsv"
      return 1
    fi
  else
    printf 'launcher-material-link\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 120 "$base_out/launcher-material-link.log"
    return 1
  fi
  # Preserve the successful ELF gate; package a separate instrumented cold lifecycle probe.
  local output="$GITHUB_WORKSPACE/runtime-test/mellifera-engine-launcher-runtime.nro"
  if "$prefix"g++ "${linkflags[@]}" -DUSE_SDL=1 -DDX_TO_GL_ABSTRACTION -DMATHLIB_LIB=1 \
      -I"$src" -I"$src/public/vstdlib" -I"$DEVKITPRO/portlibs/switch/include" -I"$DEVKITPRO/portlibs/switch/include/SDL2" \
      "-DXOF_REVISION=\"$revision\"" -DMELLIFERA_TRACE_ATEXIT=1 \
      '-DMELLIFERA_EXIT_TRACE_PATH="sdmc:/switch/mellifera-engine-launcher-runtime/mellifera-engine-launcher-exit.log"' \
      -Wl,-u,g_FileSystem_Stdio "$repo_root/tests/launcher_material_runtime.cpp" "$repo_root/tests/material_exit_trace.cpp" \
      "${launcher_objects[@]}" -Wl,--wrap=atexit -Wl,--gc-sections -Wl,--start-group \
      -Wl,--whole-archive "${material[@]}" "${empty[@]}" -Wl,--no-whole-archive "${foundation[@]}" "${sdl[@]}" \
      -lnx -lm -Wl,--end-group -Wl,--no-undefined -Wl,-Map,"$base_out/launcher-runtime.map" \
      -o "$tmp/launcher-runtime.elf" > "$base_out/launcher-runtime-package.log" 2>&1 &&
      "$prefix"readelf -h "$tmp/launcher-runtime.elf" >> "$base_out/launcher-runtime-package.log" &&
      grep -q AArch64 "$base_out/launcher-runtime-package.log" &&
      "$prefix"nm -n -C "$tmp/launcher-runtime.elf" > "$base_out/launcher-runtime-symbols.txt" &&
      verify_material_trace_symbols "$base_out/launcher-runtime-symbols.txt" "$base_out/launcher-runtime-package.log" &&
      grep -Eq '[[:space:]]T[[:space:]]+VStdLib_GetICVarFactory$' "$base_out/launcher-runtime-symbols.txt" &&
      grep -Fq 'CCvar::QueryInterface(' "$base_out/launcher-runtime-symbols.txt" &&
      elf2nro "$tmp/launcher-runtime.elf" "$tmp/launcher-runtime.nro" >> "$base_out/launcher-runtime-package.log" 2>&1 &&
      test -s "$tmp/launcher-runtime.nro"; then
    mkdir -p "$(dirname "$output")"
    cp "$tmp/launcher-runtime.nro" "$output"
    printf 'launcher-runtime-package\tPASS\n' >> "$base_out/link-summary.tsv"
  else
    printf 'launcher-runtime-package\tFAIL\n' >> "$base_out/link-summary.tsv"
    tail -n 120 "$base_out/launcher-runtime-package.log"
    return 1
  fi

}
