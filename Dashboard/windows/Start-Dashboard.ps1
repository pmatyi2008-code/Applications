$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$python = Join-Path $root '.calendar-venv\Scripts\python.exe'
if (!(Test-Path $python)) { throw 'Eloszor futtasd a InstallWindows.cmd fajlt.' }
$env:LOCAL_AI_URL = 'http://127.0.0.1:8770'
$url = 'http://127.0.0.1:8765/dashboard.html?windows=1'
$ready = $false
try {
    $r = Invoke-WebRequest 'http://127.0.0.1:8765/health' -UseBasicParsing -TimeoutSec 2
    $ready = ($r.Content | ConvertFrom-Json).app -eq 'private-dashboard-windows-v1'
} catch {}
if (!$ready) {
    $listener = Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue
    if ($listener) { throw 'A 8765 portot egy masik szerver foglalja. Allitsd le a korabbi dashboardot.' }
    Start-Process $python -ArgumentList '"train_server.py"' -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput "$PSScriptRoot\server.stdout.log" -RedirectStandardError "$PSScriptRoot\server.stderr.log"
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $r = Invoke-WebRequest 'http://127.0.0.1:8765/health' -UseBasicParsing -TimeoutSec 1
            if (($r.Content | ConvertFrom-Json).app -eq 'private-dashboard-windows-v1') { $ready = $true; break }
        } catch {}
    }
}
if (!$ready) { throw 'A dashboard szervere nem indult el. Lehet, hogy a 8765 port foglalt.' }
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (!$edge) { throw 'A Microsoft Edge nem talalhato.' }
# A normal, persistent profile retains alarms, reading progress and custom sounds.
$profile = Join-Path $env:LOCALAPPDATA 'PrivateDashboard\EdgeProfile'
Start-Process $edge -ArgumentList @("--user-data-dir=`"$profile`"", '--no-first-run', '--start-fullscreen', '--autoplay-policy=no-user-gesture-required', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', $url)
