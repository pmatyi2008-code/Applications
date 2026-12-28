"""Check the real packaged runtime in a temporary home. No login, network or game needed."""
from pathlib import Path
import tempfile, os, subprocess, sys, runpy, json
resources = (Path(sys.argv[1]) / 'Contents/Resources').resolve()
with tempfile.TemporaryDirectory(prefix='winbridge-bedrock-check-') as tmp:
    os.environ.update(HOME=tmp, BEDROCK_BUNDLE=str(resources), PYTHONDONTWRITEBYTECODE="1")
    script = resources / 'worker.py'
    command = ['/usr/bin/python3','-IBu',str(script),'--market','HU','--status']
    assert json.loads(subprocess.check_output(command))['state'] == 'new'
    setup = runpy.run_path(str(script))
    root = setup['ROOT']
    assert root == Path(tmp) / 'Library/Application Support/WinBridge/Bedrock'
    assert not root.exists()
    setup['initialize_bundle']()
    setup['validate_install']()
    runtime = setup['load']('dry_run_runtime', 'standalone.py')
    runtime.verify_unix_bridge()
    setup['load']('pickers', 'standalone-pickers.py').verify_runtime(runtime.WINE)
    assert os.access(runtime.HELPER,os.X_OK)
    assert runtime.HELPER.resolve() == resources / 'standalone_helper'
    subprocess.run([runtime.WINE/'bin/wine', '--version'], env=runtime.environment(), check=True, timeout=90)
    (root/'.minecraft-update').mkdir()
    assert json.loads(subprocess.check_output(command))['state'] == 'update'
    print('Offline OK: worker, separate user data, Rosetta, WineGDK, DXMT, helper, interrupted update.')
