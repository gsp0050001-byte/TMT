#Requires -RunAsAdministrator
$ErrorActionPreference='Stop'
$dir='C:\ProgramData\TMT-CIO'
$task='TMT-CIO-Backend'
if (!(Test-Path "$dir\public-read.enabled")) {throw 'Requires existing TMT public backend'}
if ((Get-ScheduledTask -TaskName $task).Actions.Execute -ne "$dir\node.exe") {throw 'Unexpected backend path'}
$files=@{'start.mjs'="$PSScriptRoot\..\..\backend\start.mjs";'market.mjs'="$PSScriptRoot\..\..\backend\market.mjs";'server.mjs'="$PSScriptRoot\..\..\backend\server.mjs";'stream.mjs'="$PSScriptRoot\..\..\backend\stream.mjs"}
foreach ($helper in @('TMT-Live-Check.mjs','TMT-Import.mjs')) {
    if (Test-Path "$dir\$helper") { $files[$helper]="$PSScriptRoot\..\..\backend\$helper" }
}
foreach ($file in $files.Values) {
    & "$dir\node.exe" --check $file
    if ($LASTEXITCODE) {throw 'Source check failed'}
}
if (!(Test-Path "$dir\private.json")) {throw 'Existing TMT installation required'}
$backup=Join-Path $dir ('backup-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($name in $files.Keys) {Copy-Item "$dir\$name" $backup}
function Stop-TmtService($name,$port) {
    Stop-ScheduledTask -TaskName $name
    for ($i=0; $i -lt 45; $i++) {
        if ((Get-ScheduledTask -TaskName $name).State -ne 'Running' -and
            !(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) {return}
        Start-Sleep -Seconds 1
    }
    throw "Port $port still busy. No process was forcibly terminated."
}
function Start-TmtService($name,$port,$exe) {
    for ($i=0; $i -lt 45; $i++) {
        if (($i % 10) -eq 0 -and (Get-ScheduledTask -TaskName $name).State -ne 'Running') {
            Start-ScheduledTask -TaskName $name
        }
        Start-Sleep -Seconds 1
        $listener=@(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
        if ($listener.Count -gt 0) {
            if ((Get-Process -Id $listener[0].OwningProcess).Path -ne $exe) {throw "Unexpected listener on $port"}
            Write-Host "$name listening on $port"
            return
        }
    }
    throw "$name startup timed out"
}

Write-Output "Backup $backup"
Stop-TmtService $task 17321
try {
    foreach ($name in $files.Keys) {Copy-Item -LiteralPath $files[$name] -Destination "$dir\$name" -Force}
    Start-TmtService $task 17321 "$dir\node.exe"
    & "$dir\node.exe" -e "fetch('http://127.0.0.1:17321/live?history=15&day=2026-12-24',{signal:AbortSignal.timeout(120000)}).then(r=>r.json()).then(d=>{if(d.items?.length!==2)process.exitCode=1})"
    if ($LASTEXITCODE) {throw 'Two-index response check failed'}
    Push-Location $dir
    try {
        & "$dir\node.exe" --input-type=module -e "import {indices} from './market.mjs'; console.log(indices); if(indices.length!==2 || indices.some(k=>!k.startsWith('NSE_INDEX|')))process.exitCode=1"
        if ($LASTEXITCODE) {throw 'Subscription list check failed'}
    } finally {Pop-Location}
    Write-Output 'NSE only: NIFTY and BANKNIFTY. Live 5 min / History 15 min IST.'
} catch {
    $failure=$_
    Stop-TmtService $task 17321
    foreach ($name in $files.Keys) {Copy-Item "$backup\$name" $dir -Force}
    Start-TmtService $task 17321 "$dir\node.exe"
    throw $failure
}
