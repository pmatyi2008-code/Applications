$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
if (-not $env:LOCAL_AI_URL) { $env:LOCAL_AI_URL = 'http://127.0.0.1:8770' }
python train_server.py
