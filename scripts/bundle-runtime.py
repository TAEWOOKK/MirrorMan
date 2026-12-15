#!/usr/bin/env python3
"""Copy linked libraries and make their load paths relative to the app."""

import os
from pathlib import Path
import shutil
import subprocess
import sys

library_dir = Path(sys.argv[1])
contents = Path(sys.argv[2])
frameworks = contents / "Frameworks"
frameworks.mkdir()
engine = contents / "Resources" / "Engine" / "scrcpy"


def run(*args):
    return subprocess.check_output(args, text=True)


def dependencies(binary):
    lines = run("otool", "-L", str(binary)).splitlines()
    install_ids = run("otool", "-D", str(binary)).splitlines()[1:]
    for line in lines[1:]:
        path = line.strip().split(" (", 1)[0]
        if path not in install_ids:
            yield path


def bundle(binary):
    for path in list(dependencies(binary)):
        if path.startswith(("/usr/lib/", "/System/Library/")):
            continue
        name = Path(path).name
        original = library_dir / name
        if not original.is_file():
            raise SystemExit(f"{binary.name} uses an unexpected dependency: {path}")
        target = frameworks / name
        if not target.exists():
            shutil.copyfile(original, target)
            target.chmod(0o755)
            run("install_name_tool", "-id", f"@rpath/{name}", str(target))
            bundle(target)
        relative = os.path.relpath(target, binary.parent)
        run("install_name_tool", "-change", path, f"@loader_path/{relative}", str(binary))


bundle(engine)

for binary in [engine, *frameworks.glob("*.dylib")]:
    # Meson may add its build prefix as an rpath. All bundled links now use @loader_path.
    for line in run("otool", "-l", str(binary)).splitlines():
        if line.strip().startswith("path ") and "(offset" in line:
            path = line.strip().removeprefix("path ").split(" (offset", 1)[0]
            run("install_name_tool", "-delete_rpath", path, str(binary))
    for path in dependencies(binary):
        if path.startswith("@loader_path/"):
            target = binary.parent / path.removeprefix("@loader_path/")
            assert target.is_file(), path
        elif not path.startswith(("/usr/lib/", "/System/Library/")):
            raise SystemExit(f"Non-portable load path in {binary.name}: {path}")
