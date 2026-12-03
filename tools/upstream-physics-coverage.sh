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
python3 "$repo_root/tools/apply-horizon-tier1.py" "$src" > "$out/foundation-overlay.txt"
python3 "$repo_root/tools/apply-horizon-physics.py" "$src" > "$out/physics-overlay.txt"
: "${DEVKITPRO:?DEVKITPRO not set}"
prefix="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${prefix}g++" --version > "$out/compiler.txt"
printf 'engine\t%s\nivp\t%s\n' "$engine_pin" "$ivp_pin" > "$out/revisions.tsv"
source "$repo_root/tools/compile-physics-target.sh"
compile_physics_target "$target" "$out" "$tmp"
