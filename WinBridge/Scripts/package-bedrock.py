"""Package the WinBridge frontend with the locally prepared open source backend, never a game."""
import importlib.util
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
build = root / 'build'
source = build / 'bedrock-mac-0.3.0-source.10'
spec = importlib.util.spec_from_file_location('bedrock_resources', source/'tools/package-launcher.py')
kit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kit)
runtime = source / 'runtime/standalone'
wine, dxmt = runtime / 'wine', runtime / 'dxmt'
kit.validate_release_runtime(wine, dxmt)
bridge = kit.verify_source_bridge(wine, dxmt)
if not bridge:
    raise RuntimeError("Run the isolated graphics checks first")
destination = build / 'WinBridge Bedrock.app'
if destination.exists():
    raise SystemExit("Move the previous Bedrock build aside before packaging.")
with tempfile.TemporaryDirectory(dir=build) as temp:
    app = Path(temp)/destination.name
    contents = app/'Contents'
    resources = contents/'Resources'
    bin_dir = contents/'MacOS'
    bin_dir.mkdir(parents=True)
    shutil.copy2(build/'WinBridgeBedrock', bin_dir/'WinBridgeBedrock')
    with (contents/'Info.plist').open('wb') as out:
        plistlib.dump(dict(CFBundleName='WinBridge Bedrock', CFBundleDisplayName='WinBridge Bedrock',
            CFBundleIdentifier='local.winbridge.bedrock', CFBundleExecutable='WinBridgeBedrock',
            CFBundleIconFile='WinBridge.icns', CFBundleVersion='1', CFBundleShortVersionString='1.0',
            CFBundlePackageType='APPL', LSMinimumSystemVersion='15.0', NSHighResolutionCapable=True,
            CFBundleDevelopmentRegion='hu', LSApplicationCategoryType='public.app-category.utilities'),out)
    target = resources/'runtime/wine'
    (target/'bin').mkdir(parents=True)
    for name in ('wine','wine64','wineserver','wine-preloader','wine64-preloader'):
        if (wine/'bin'/name).exists():
            shutil.copy2(wine/'bin'/name,target/'bin'/name,follow_symlinks=False)
    shutil.copytree(wine/'lib',target/'lib',symlinks=True,ignore=shutil.ignore_patterns('*.a','*.o','*.def','*.debug'))
    for part in ('share/wine','notices'):
        shutil.copytree(wine/part,target/part,symlinks=True)
    for name in ('build-manifest.json','native-dependency-manifest.json','file-pickers-build.json','dxmt-unix-bridge.json'):
        shutil.copy2(wine/name,target/name)
    output = resources/'runtime/dxmt'
    for name in ('x86_64-windows','x86_64-unix','licenses'):
        shutil.copytree(dxmt/name,output/name,symlinks=True)
    shutil.copy2(dxmt/'manifest.json',output/'manifest.json')
    shutil.copy2(source/'sources/xodus/target/release/examples/standalone_helper',resources/'standalone_helper')
    shutil.copy2(build/'WinBridge.app/Contents/Resources/WinBridge.icns',resources/'WinBridge.icns')
    kit.copy_bundle_scripts(source,resources,include_bridge=True)
    shutil.copytree(source/'LICENSES',resources/'LICENSES',symlinks=True)
    shutil.copy2(source/'LICENSE',resources/'LICENSE')
    (resources/'ThirdParty.txt').write_text(
        'WinBridge Bedrock - own SwiftUI interface, for local use.\n'
        'Running environment and source of branch operations (GPLv3)\n'
        'https://github.com/1JRobertson/bedrock-mac/releases/tag/v0.3.0-source.10\n'
        'Worker.py uses a separate WinBridge / Bedrock folder.\n'
        'Minecraft and Microsoft game files are not part of the package.\n\n' +
        (source/'THIRD_PARTY.md').read_text())
    worker = (source/'launcher/setup.py').read_text()
    old = "'Library/Application Support/Bedrock for Mac'"
    assert worker.count(old) == 1
    (resources/'worker.py').write_text(worker.replace(old,"'Library/Application Support/WinBridge/Bedrock'"))
    kit.verify_bundle_links(resources)
    kit.verify_payload_content(resources)
    kit.validate_release_runtime(target,output)
    kit.verify_source_bridge(target,output)
    subprocess.run(['codesign','--force','--deep','--sign','-',app],check=True)
    kit.record_packaged_bridge(resources,bridge)
    subprocess.run(['codesign','--force','--sign','-',app],check=True)
    subprocess.run(['codesign','--verify','--deep','--strict',app],check=True)
    subprocess.run(['/usr/bin/python3','-IB',resources/'worker.py','--status','--market','HU'],
                   env=dict(os.environ,BEDROCK_BUNDLE=str(resources)),check=True)
    app.rename(destination)
print(destination)
