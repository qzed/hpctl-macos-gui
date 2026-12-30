#!/usr/bin/env python3
"""Print the licenses of everything that is part of the app.

Most of them require to include their text when distributing it. Arguments are
passed to Cargo.
"""

import json
import pathlib
import subprocess
import sys

TARGET = "aarch64-apple-darwin"

ROOT = pathlib.Path(__file__).parent

# Texts of crates that do not include them, by repository.
EXTRA = {
    "https://github.com/madsmtm/objc2": "objc2.txt",
    "https://github.com/mozilla/uniffi-rs": "uniffi.txt",
    "https://github.com/rustaudio/sample.git": "dasp.txt",
}


def packages():
    """The app itself and all crates that are linked into it."""
    command = ["cargo", *sys.argv[1:], "metadata", "--format-version=1", f"--filter-platform={TARGET}"]
    metadata = json.loads(subprocess.run(command, check=True, capture_output=True).stdout)

    by_id = {package["id"]: package for package in metadata["packages"]}
    nodes = {node["id"]: node for node in metadata["resolve"]["nodes"]}

    found, pending = set(), [id for id, package in by_id.items() if package["name"] == "headphones-ffi"]
    while pending:
        id = pending.pop()
        # Macros and build scripts only run while building.
        kinds = {kind for target in by_id[id]["targets"] for kind in target["kind"]}
        if id in found or "proc-macro" in kinds:
            continue
        found.add(id)
        pending += [
            dependency["pkg"]
            for dependency in nodes[id]["deps"]
            if any(kind["kind"] is None for kind in dependency["dep_kinds"])
        ]

    return sorted((by_id[id] for id in found), key=lambda package: (package["name"], package["version"]))


def texts(package):
    """The license files of a crate, or of its repository."""
    folder = pathlib.Path(package["manifest_path"]).parent
    # Only crates from Git or a local checkout are still in their repository.
    is_published = (package["source"] or "").startswith("registry+")
    for folder in [folder, *folder.parents][:1 if is_published else 2]:
        files = [
            file
            for file in sorted(folder.iterdir())
            if file.is_file() and file.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "UNLICENSE"))
        ]
        if files:
            return [file.read_text(errors="replace").strip() for file in files]

    if package["repository"] in EXTRA:
        return [(ROOT / "licenses" / EXTRA[package["repository"]]).read_text().strip()]
    raise SystemExit(f"error: no license text for {package['name']}, add it to {pathlib.Path(__file__).name}")


def main():
    own = [(ROOT / name).read_text().strip() for name in ("LICENSE-MIT", "LICENSE-APACHE")]

    # Many crates have exactly the same text.
    by_text = {}
    for package in packages():
        name = f"{package['name']} {package['version']}"
        if package["name"] == "headphones-ffi":
            continue
        for text in texts(package):
            by_text.setdefault(text, []).append(f"{name} ({package['repository']})")

    line = "=" * 80
    print("Headphones is licensed under either of the MIT license or the Apache License 2.0, at your option.")
    for text in own:
        print(f"\n{line}\n\n{text}")
    print(f"\n{line}\n\nIt contains the following software.")
    for text, names in by_text.items():
        names = "\n".join(names)
        print(f"\n{line}\n{names}\n{line}\n\n{text}")


if __name__ == "__main__":
    main()
