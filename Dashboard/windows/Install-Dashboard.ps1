$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
$python = $null
foreach ($candidate in @('py', 'python', 'python3')) {
    if (Get-Command $candidate -ErrorAction SilentlyContinue) {
        & $candidate -c 'import sys; assert sys.version_info >= (3, 11)'
        if ($LASTEXITCODE -eq 0) { $python = $candidate; break }
    }
}
if (!$python) { throw 'Python 3.11 vagy ujabb szukseges. Telepitsd, majd inditsd ujra ezt a telepitot.' }
if (!(Test-Path '.\.calendar-venv\Scripts\python.exe')) {
    & $python -m venv .calendar-venv
    if ($LASTEXITCODE -ne 0) { throw 'Nem sikerult letrehozni a Python kornyezetet.' }
}
& '.\.calendar-venv\Scripts\python.exe' -m pip install -r calendar/requirements.txt
if ($LASTEXITCODE -ne 0) { throw 'A naptar fuggosegeinek telepitese sikertelen.' }
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Dashboard.lnk'))
$link.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$link.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSScriptRoot\Start-Dashboard.ps1`""
$link.WorkingDirectory = $root
$link.Description = 'Dashboard teljes kepernyon, ejjeli kijelzovezerlessel'
$link.Save()
Write-Host 'Kesz. Az asztalon levo Dashboard parancsikonnal indithato.'
Write-Host 'Az iCloud-naptarhoz futtasd a SetupCalendar.cmd fajlt.'
