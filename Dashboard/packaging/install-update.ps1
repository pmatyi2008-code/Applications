param([int]$ParentPid,[string]$Target,[string]$Staged,[string]$ExpectedHash,[string]$Version,[string]$ResultPath)
$ErrorActionPreference='Stop'
$backup=$Target+'.previous.exe'
$new=$Target+'.new.exe'
$installed=$false
function Result($status,$message) {
  @{status=$status;message=$message;version=$Version;time=(Get-Date).ToString('o')} | ConvertTo-Json | Set-Content -LiteralPath $ResultPath -Encoding UTF8
}
try {
 if((Get-FileHash -LiteralPath $Staged -Algorithm SHA256).Hash.ToLowerInvariant() -ne $ExpectedHash) {throw 'Update verification failed.'}
 Copy-Item -LiteralPath $Staged -Destination $new -Force
 try {$parent=Get-Process -Id $ParentPid -ErrorAction Stop; if(!$parent.WaitForExit(120000)) {throw 'Dashboard did not exit in time.'}} catch [Microsoft.PowerShell.Commands.ProcessCommandException] {}
 $moved=$false
 for($i=0;$i -lt 30;$i++) {
  try {if(Test-Path -LiteralPath $backup){Remove-Item -LiteralPath $backup -Force}; Move-Item -LiteralPath $Target -Destination $backup -Force; $moved=$true;break} catch {Start-Sleep -Seconds 1}
 }
 if(!$moved){throw 'The old executable is still in use.'}
 Move-Item -LiteralPath $new -Destination $Target -Force
 $installed=$true
 $env:PYINSTALLER_RESET_ENVIRONMENT='1'
 Get-ChildItem Env: | Where-Object {$_.Name -like '_PYI_*'} | ForEach-Object {Remove-Item ('Env:'+$_.Name)}
 $process=Start-Process -FilePath $Target -ArgumentList '--after-update' -PassThru
 $ready=$false
 for($i=0;$i -lt 60;$i++) {
  Start-Sleep -Seconds 1
  try {$health=Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 2;if($health.app -eq 'private-dashboard-windows-v1' -and $health.version -eq $Version -and $health.ready){$ready=$true;break}} catch {}
 }
 if(!$ready) {
  if(Get-Process -Id $process.Id -ErrorAction SilentlyContinue) { & taskkill.exe /PID $process.Id /T /F 2>$null | Out-Null }
  Start-Sleep -Seconds 2
  Move-Item -LiteralPath $backup -Destination $Target -Force
  Start-Process -FilePath $Target -ArgumentList '--rollback'
  Result 'rollback' 'The update could not start. The previous version has been restored.'
 } else {Result 'ok' 'Update installed.'}
} catch {
 if($installed -and (Test-Path -LiteralPath $backup)) {
  try {Move-Item -LiteralPath $backup -Destination $Target -Force; Start-Process -FilePath $Target -ArgumentList '--rollback'} catch {}
 } elseif(!(Test-Path -LiteralPath $Target) -and (Test-Path -LiteralPath $backup)) {
  Move-Item -LiteralPath $backup -Destination $Target -Force
  Start-Process -FilePath $Target -ArgumentList '--rollback'
 }
 Result 'error' $_.Exception.Message
}
