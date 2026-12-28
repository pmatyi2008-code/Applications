param([string]$PythonVersion = '3.12')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
if ($env:OS -ne 'Windows_NT') { throw 'Az EXE-t Windows alatt kell elkesziteni.' }
$python = Join-Path $root '.exe-venv\Scripts\python.exe'
if (!(Test-Path $python)) {
    py "-$PythonVersion" -m venv .exe-venv
    if ($LASTEXITCODE -ne 0) { throw 'Telepitsd a 64 bites Python 3.12-t a forditashoz.' }
}
& $python -m pip install -r calendar/requirements.txt 'pyinstaller==6.22.0' pywin32
if ($LASTEXITCODE -ne 0) { throw 'A fuggosegek telepitese sikertelen.' }
& $python -m PyInstaller --noconfirm --clean windows/Dashboard.spec
if ($LASTEXITCODE -ne 0) { throw 'Az EXE forditasa sikertelen.' }
$result = Join-Path $root 'dist\self-test.txt'
Remove-Item $result -ErrorAction SilentlyContinue
$process = Start-Process -FilePath "$root\dist\Dashboard.exe" -ArgumentList @('--self-test', "`"$result`"") -Wait -PassThru
if ($process.ExitCode -ne 0 -or !(Test-Path $result) -or (Get-Content $result) -ne 'OK') {
    throw 'A becsomagolt EXE onellenorzese sikertelen.'
}
Remove-Item $result
Get-FileHash dist/Dashboard.exe -Algorithm SHA256 | Format-List
Write-Host 'Kesz: dist\Dashboard.exe. Ez az egyetlen fajl tovabbadhato.'
