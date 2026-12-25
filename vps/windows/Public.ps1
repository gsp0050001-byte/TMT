#Requires -RunAsAdministrator
param([switch]$PublishMarketData)
$ErrorActionPreference='Stop'
if (!$PublishMarketData) {throw 'Use -PublishMarketData only with permission to distribute live and historical market data publicly.'}
$proxy='C:\ProgramData\TMT-CIO-HTTPS'
$https='TMT-CIO-HTTPS'
$source="$PSScriptRoot\Public.Caddyfile"
$rule=Get-NetFirewallRule -Name $https
if (($rule | Get-NetFirewallPortFilter).LocalPort -ne '8000') {throw 'Unexpected firewall port'}
$oldAddress=($rule | Get-NetFirewallAddressFilter).RemoteAddress
& "$proxy\caddy.exe" validate --config $source --adapter caddyfile
if ($LASTEXITCODE) {throw 'Caddy validation failed'}
$dir='C:\ProgramData\TMT-CIO'
$task='TMT-CIO-Backend'
$files=@{ 'start.mjs'="$PSScriptRoot\..\..\backend\start.mjs"; 'server.mjs'="$PSScriptRoot\..\..\backend\server.mjs"; 'local.mjs'="$PSScriptRoot\local.mjs" }
foreach ($file in $files.Values) {
    & "$dir\node.exe" --check $file
    if ($LASTEXITCODE) {throw 'Source check failed'}
}
if (!(Test-Path "$dir\private.json")) {throw 'Existing TMT installation required'}
$backup=Join-Path $dir ('backup-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($name in $files.Keys) {Copy-Item "$dir\$name" $backup}
Copy-Item "$proxy\Caddyfile" $backup
Write-Output "Backup $backup"
$marker="$dir\public-read.enabled"
$prior=Test-Path $marker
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
$changed=$false
& "$dir\node.exe" --check "$PSScriptRoot\check-public.mjs"
if ($LASTEXITCODE) {throw 'Missing verification script'}
Stop-TmtService $task 17321
try {
    foreach ($name in $files.Keys) {Copy-Item -LiteralPath $files[$name] -Destination "$dir\$name" -Force}
    if (!$prior) {New-Item -ItemType File -Path $marker | Out-Null}
    Start-TmtService $task 17321 "$dir\node.exe"
    & "$dir\node.exe" "$PSScriptRoot\check-public.mjs"
    if ($LASTEXITCODE) {throw 'Local market checks failed. See HTTP results above.'}
    $changed=$true
    Stop-TmtService $https 8000
    Copy-Item $source "$proxy\Caddyfile" -Force
    Start-TmtService $https 8000 "$proxy\caddy.exe"
    Set-NetFirewallRule -Name $https -RemoteAddress Any
    Write-Output 'Public read enabled. Check HTTPS from mobile after AWS rule update.'
} catch {
    $failure=$_
    Write-Warning "Update failed. Restoring from $backup"
    if ($changed) {
        Set-NetFirewallRule -Name $https -RemoteAddress $oldAddress
        Stop-TmtService $https 8000
        Copy-Item "$backup\Caddyfile" $proxy -Force
    }
    Stop-TmtService $task 17321
    foreach ($name in $files.Keys) {Copy-Item "$backup\$name" $dir -Force}
    if (!$prior -and (Test-Path $marker)) {Remove-Item -LiteralPath $marker}
    try {Start-TmtService $task 17321 "$dir\node.exe"}
    finally {if ($changed) {Start-TmtService $https 8000 "$proxy\caddy.exe"}}
    throw $failure
}
