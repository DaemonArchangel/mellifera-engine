#!/usr/bin/env python3
"""Extract the literal pinned Waf source/include lists without executing upstream Waf."""
import ast
import pathlib
import sys

TARGETS = {
    "hk_base": "ivp/havana/havok/hk_base",
    "hk_math": "ivp/havana/havok/hk_math",
    "havana_constraints": "ivp/havana",
    "ivp_compactbuilder": "ivp/ivp_compact_builder",
    "ivp_physics": "ivp/ivp_physics",
    "vphysics": "vphysics",
}

def main():
    root = pathlib.Path(sys.argv[1]).resolve()
    target = sys.argv[2]
    out = pathlib.Path(sys.argv[3])
    base = root / TARGETS[target]
    tree = ast.parse((base / "wscript").read_text(encoding="utf-8"))
    build, = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == "build"]
    def extract(name):
        nodes = [node.value for node in build.body if isinstance(node, ast.Assign)
                 and any(isinstance(t, ast.Name) and t.id == name for t in node.targets)]
        node, = nodes
        value = ast.literal_eval(node)
        if not isinstance(value, list) or not value or not all(isinstance(s, str) and s and "\n" not in s for s in value):
            raise ValueError("Unexpected Waf manifest: " + name)
        paths = [(base / s).resolve().relative_to(root).as_posix() for s in value]
        if name == "source":
            if len(set(paths)) != len(paths):
                raise ValueError("Duplicate source path")
            for path in paths:
                if not (root / path).is_file():
                    raise FileNotFoundError(path)
        return paths
    sources = extract("source")
    includes = extract("includes")
    out.mkdir(parents=True, exist_ok=True)
    (out / "sources.txt").write_text("\n".join(sources) + "\n", encoding="utf-8")
    (out / "includes.txt").write_text("\n".join(includes) + "\n", encoding="utf-8")
    print(f"{target}: {len(sources)} pinned Waf compilation targets")

if __name__ == "__main__":
    main()
