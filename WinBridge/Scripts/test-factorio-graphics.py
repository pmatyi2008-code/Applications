#!/usr/bin/env python3
"""Test Factorio graphics in a disposable copy of its Wine prefix."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--opengl", action="store_true")
    parser.add_argument("--patch-shader", action="store_true")
    args = parser.parse_args()
    home = Path.home()
    root = home / "Library/Application Support/WinBridge"
    data = json.loads((root / "Library.json").read_text())
    entry = next(e for e in data["entries"] if Path(e.get("managedPath") or e["path"]).name.lower() == "factorio.exe")
    environment = next(e for e in data["environments"] if e["id"] == entry["environmentID"])
    prefix = root / "Environments" / environment["id"] / (environment.get("prefixFolder") or "Prefix")
    resources = home / "Applications/WinBridge.app/Contents/Resources"
    runtime = resources / "Runtime/wswine.bundle"
    frameworks = resources.parent / "Frameworks"
    gst = frameworks / "GStreamer.framework/Versions/1.0"
    paths = ":".join(map(str, [runtime / "lib/wine/x86_64-unix", frameworks, gst / "lib"]))
    with tempfile.TemporaryDirectory(prefix="winbridge-factorio-", dir="/private/tmp") as tmp:
        clone = Path(tmp) / "prefix"
        subprocess.run(["/bin/cp", "-cR", str(prefix), str(clone)], check=True)
        for log in (clone / "drive_c/users").glob("*/AppData/Roaming/Factorio/factorio-current.log"):
            log.unlink()
        if args.patch_shader:
            project = Path(__file__).resolve().parent.parent
            tool = Path(tmp) / "shader-test"
            subprocess.run(["xcrun", "swiftc", "-parse-as-library",
                            str(project / "Sources/FactorioGraphics.swift"),
                            str(project / "Tests/FactorioGraphicsTests.swift"), "-o", str(tool)], check=True)
            subprocess.run([str(tool), "--apply", str(clone), str(Path(tmp) / "backups")], check=True)
        env = os.environ.copy()
        env.update(WINEPREFIX=str(clone), WINEARCH="win64",
                   WINESERVER=str(runtime / "bin/wineserver"), WINELOADER=str(runtime / "bin/wine"),
                   WINEDEBUG="-all,err+all", WINEDLLOVERRIDES="winecoreaudio.drv=d", DYLD_LIBRARY_PATH=paths,
                   DYLD_FALLBACK_LIBRARY_PATH=paths + ":/usr/lib", DYLD_FRAMEWORK_PATH=str(frameworks),
                   GST_PLUGIN_SYSTEM_PATH_1_0=str(gst / "lib/gstreamer-1.0"),
                   GST_PLUGIN_SCANNER=str(gst / "libexec/gstreamer-1.0/gst-plugin-scanner"),
                   GST_REGISTRY_1_0=str(Path(tmp) / "registry.bin"),
                   VK_DRIVER_FILES=str(resources / "Vulkan/MoltenVK.json"))
        executable = r"C:\Program Files\Factorio\bin\x64\factorio.exe"
        loaded = False
        try:
            with (Path(tmp) / "wine.log").open("wb") as log:
                command = [str(runtime / "bin/wine"), executable, "--fullscreen=false"]
                if args.opengl:
                    command.append("--force-opengl")
                process = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)
                deadline = time.monotonic() + 60
                while process.poll() is None and time.monotonic() < deadline:
                    logs = list((clone / "drive_c/users").glob("*/AppData/Roaming/Factorio/factorio-current.log"))
                    contents = logs[0].read_text(errors="replace") if logs else ""
                    if "Failed to compile shader" in contents or "Failed to create OpenGL context" in contents:
                        print("Graphics error detected.", flush=True)
                        break
                    if "Factorio initialised" in contents or "Loading finished" in contents:
                        loaded = True
                        print("Loading finished.", flush=True)
                        break
                    time.sleep(1)
                print("Wine status:", process.poll(), flush=True)
        finally:
            subprocess.run([str(runtime / "bin/wineserver"), "-k"], env=env, timeout=15, check=False)
            subprocess.run([str(runtime / "bin/wineserver"), "-w"], env=env, timeout=15, check=False)
        for log in (clone / "drive_c/users").glob("*/AppData/Roaming/Factorio/factorio-current.log"):
            lines = log.read_text(errors="replace").splitlines()
            print("\n".join(line for line in lines if any(word in line.lower()
                            for word in ("opengl", "shader", "error", "goodbye", "initialised", "loading finished"))))
        if not loaded:
            raise SystemExit("Factorio did not finish loading.")


if __name__ == "__main__":
    main()
