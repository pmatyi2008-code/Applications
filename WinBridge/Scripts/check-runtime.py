#!/usr/bin/env python3
"""Check that the packaged Wine and its immediate library dependencies are present."""

import json
import subprocess
import sys
from pathlib import Path


def main():
    contents = Path(sys.argv[1]).resolve() / "Contents"
    wine = contents / "Resources/Runtime/wswine.bundle"
    unix = wine / "lib/wine/x86_64-unix"
    frameworks = contents / "Frameworks"
    gst = frameworks / "GStreamer.framework/Versions/1.0"
    search = [unix, wine / "lib", frameworks, gst / "lib"]
    pending = list((wine / "bin").glob("*")) + list(unix.glob("*.so"))
    pending.append(gst / "libexec/gstreamer-1.0/gst-plugin-scanner")
    seen = set()
    missing = []
    resources = contents / "Resources"
    manifest = resources / "Vulkan/MoltenVK.json"
    try:
        driver = json.loads(manifest.read_text())["ICD"]["library_path"]
        if not (manifest.parent / driver).is_file():
            missing.append(f"Missing MoltenVK driver: {driver}")
    except (OSError, ValueError, KeyError) as error:
        missing.append(f"Invalid MoltenVK manifest: {error}")
    for path in ["Graphics/DXVK/x64/d3d11.dll", "Graphics/DXVK/x64/d3d10core.dll",
                 "Graphics/DXVK/x32/d3d11.dll", "Graphics/DXVK/x32/d3d10core.dll",
                 "Graphics/DXVK/Wine/x86_64-windows/d3d11.dll",
                 "Graphics/DXVK/Wine/x86_64-windows/d3d10core.dll",
                 "Graphics/DXVK/Wine/i386-windows/d3d11.dll",
                 "Graphics/DXVK/Wine/i386-windows/d3d10core.dll",
                 "Runtime/SteamWine/bin/wine", "Runtime/SteamWine/bin/wineserver",
                 "Runtime/SteamWine/lib/wine/x86_64-unix/ntdll.so",
                 "Runtime/SteamWine/lib/wine/x86_64-windows/dxgi.dll"]:
        if not (resources / path).is_file():
            missing.append(f"Missing runtime component: {path}")

    while pending:
        path = pending.pop().resolve()
        if path in seen:
            continue
        seen.add(path)
        if not path.is_file():
            missing.append(f"Missing file: {path}")
            continue
        result = subprocess.run(
            ["/usr/bin/otool", "-L", str(path)], capture_output=True, text=True
        )
        if result.returncode:
            missing.append(f"Cannot read {path}: {result.stderr.strip()}")
            continue
        for line in result.stdout.splitlines()[1:]:
            dep = line.strip().split(" (compatibility", 1)[0]
            if dep.startswith(("/System/Library/", "/usr/lib/")):
                continue
            name = dep.rsplit("/", 1)[-1]
            candidates = [folder / name for folder in search + [path.parent]]
            target = next((candidate for candidate in candidates if candidate.is_file()), None)
            if target is None:
                missing.append(f"{path.name} requires {dep}")
            else:
                pending.append(target)
    if missing:
        print("\n".join(sorted(set(missing))), file=sys.stderr)
        return 1
    print(f"Wine library dependencies present ({len(seen)} files).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
