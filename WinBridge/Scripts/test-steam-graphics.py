#!/usr/bin/env python3
"""Test Steam graphics in a disposable prefix without copying account data."""
import argparse
import getpass
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def clone(source, destination):
    result = subprocess.run(["/bin/cp", "-cR", str(source), str(destination)], capture_output=True)
    if result.returncode:
        if source.is_dir():
            shutil.copytree(source, destination)
        else:
            shutil.copy2(source, destination)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seconds", type=int, default=40)
    parser.add_argument("--engine", type=Path, help="Optional unmodified Wine bundle to test")
    parser.add_argument("--force-gpu", action="store_true")
    args = parser.parse_args()
    project = Path(__file__).resolve().parent.parent
    app = Path.home() / "Applications/WinBridge.app"
    frameworks = app / "Contents/Frameworks"
    gstreamer = frameworks / "GStreamer.framework/Versions/1.0"
    runtime = app / "Contents/Resources/Runtime/wswine.bundle"
    dxvk = project / "Vendor/dxvk-macOS-async-v1.10.3-20230507-repack/x64"
    original_dxgi = project / "Vendor/wswine.bundle/lib/wine/x86_64-windows/dxgi.dll"
    library = Path.home() / "Library/Application Support/WinBridge/Library.json"
    entries = json.loads(library.read_text())["entries"]
    source = Path(next(e["path"] for e in entries if e["name"] == "Steam")).parent
    base = Path(tempfile.mkdtemp(prefix="winbridge-graphics-test-"))
    if args.engine:
        runtime = base / "engine"
        clone(args.engine.resolve(), runtime)
        original_dxgi = runtime / "lib/wine/x86_64-windows/dxgi.dll"
    prefix = base / "prefix"
    for folder in ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos"]:
        (prefix / "drive_c/users" / getpass.getuser() / folder).mkdir(parents=True, exist_ok=True)
    builtin = base / "builtins/x86_64-windows"
    builtin.mkdir(parents=True)
    shutil.copy2(original_dxgi, builtin / "dxgi.dll")
    dxlogs = base / "dxvk-logs"
    dxlogs.mkdir()
    manifest = base / "MoltenVK.json"
    manifest.write_text(json.dumps({"file_format_version": "1.0.0",
                                    "ICD": {"library_path": str(frameworks / "libMVK.dylib"),
                                            "api_version": "1.2.0"}}))
    library_paths = [runtime / "lib/wine/x86_64-unix"]
    if args.engine:
        library_paths.append(runtime / "lib")
    library_paths.extend([frameworks, gstreamer / "lib"])
    paths = ":".join(map(str, library_paths))
    env = os.environ.copy()
    env.update(WINEPREFIX=str(prefix), WINEARCH="win64",
               WINESERVER=str(runtime / "bin/wineserver"), WINELOADER=str(runtime / "bin/wine"),
               WINEDEBUG="-all,err+all,+loaddll", DYLD_LIBRARY_PATH=paths,
               DYLD_FALLBACK_LIBRARY_PATH=paths + ":/usr/lib", DYLD_FRAMEWORK_PATH=str(frameworks),
               GST_PLUGIN_SYSTEM_PATH_1_0=str(gstreamer / "lib/gstreamer-1.0"),
               GST_PLUGIN_SCANNER=str(gstreamer / "libexec/gstreamer-1.0/gst-plugin-scanner"),
               GST_REGISTRY_1_0=str(base / "registry.bin"), WINEDLLPATH_PREPEND=str(builtin.parent),
               WINEDLLOVERRIDES="d3d11,d3d10core=n,b;dxgi=b",
               VK_DRIVER_FILES=str(manifest), VK_ICD_FILENAMES=str(manifest),
               DXVK_LOG_PATH="Z:" + str(dxlogs).replace("/", "\\"), DXVK_LOG_LEVEL="info")
    if args.engine:
        # This runtime carries its own @loader_path libraries. Mixing the
        # Sikarugir library search paths can replace system libiconv.
        for key in ["DYLD_LIBRARY_PATH", "DYLD_FALLBACK_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH",
                    "GST_PLUGIN_SYSTEM_PATH_1_0", "GST_PLUGIN_SCANNER"]:
            env.pop(key, None)
    try:
        with (base / "wine.log").open("wb") as log:
            subprocess.run([str(runtime / "bin/wine"), "cmd", "/c", "ver"], env=env,
                           stdout=log, stderr=subprocess.STDOUT, timeout=120, check=True)
            subprocess.run([str(runtime / "bin/wineserver"), "-w"], env=env, timeout=30, check=True)
            target = prefix / "drive_c/Program Files (x86)/Steam"
            target.mkdir(parents=True)
            # Only the client distribution is copied. Account and cache folders stay behind.
            for item in source.iterdir():
                if item.name in {"bin", "public", "steam", "clientui", "resource", "friends", "graphics", "package"} and item.is_dir():
                    clone(item, target / item.name)
                elif item.is_file() and item.suffix.lower() in {".dll", ".exe", ".json", ".signatures"}:
                    clone(item, target / item.name)
            cef = target / "bin/cef/cef.win64"
            for name in ["d3d11.dll", "d3d10core.dll"]:
                shutil.copy2(dxvk / name, cef / name)
            print("Isolated Steam client prepared.", flush=True)
            command = [str(runtime / "bin/wine"), r"C:\Program Files (x86)\Steam\steam.exe"]
            if args.force_gpu:
                command.append("-cef-force-gpu")
            process = subprocess.Popen(command,
                                       cwd=target, env=env, stdout=log, stderr=subprocess.STDOUT)
            time.sleep(args.seconds)
            print("Launcher status:", process.poll(), flush=True)
            print("DXVK logs:", [f.name for f in dxlogs.iterdir()], flush=True)
            wine_lines = (base / "wine.log").read_text(errors="replace").splitlines()
            graphics = [line for line in wine_lines if any(name in line.lower() for name in
                        ["d3d11.dll", "d3d10core.dll", "dxgi.dll", "winevulkan", "dxvk", "vulkan instance"])]
            print("Graphics module lines:", len(graphics), flush=True)
            for name in ["d3d11.dll", "d3d10core.dll", "dxgi.dll", "err:vulkan", "err:dxgi", "err:d3d"]:
                print(name, "matches:", sum(name in line.lower() for line in wine_lines), flush=True)
            for line in graphics[-18:]:
                print(" ", line[:220], flush=True)
            for name in ["webhelper.txt", "webhelper_gpu.txt", "cef_log.txt"]:
                file = target / "logs" / name
                if file.exists():
                    lines = file.read_text(errors="replace").splitlines()
                    markers = [line for line in lines if any(s in line.lower() for s in
                               ["desktoploginwindow", "gpu acceleration", "starting message loop", "fatal", "error:"])]
                    print(name, "lines:", len(lines), "markers:", len(markers), flush=True)
                    for line in markers[-5:]:
                        print(" ", line[:200], flush=True)
    except Exception:
        log_file = base / "wine.log"
        if log_file.exists():
            print("Wine log tail:", flush=True)
            for line in log_file.read_text(errors="replace").splitlines()[-12:]:
                print(" ", line[:220], flush=True)
        raise
    finally:
        for flag in ["-k", "-w"]:
            subprocess.run([str(runtime / "bin/wineserver"), flag], env=env, timeout=30,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(base)


if __name__ == "__main__":
    main()
