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
    for ($i=0; $i -lt 120; $i++) {
        if ((Get-ScheduledTask -TaskName $name).State -ne 'Running' -and
            !(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) {return}
        Start-Sleep -Seconds 1
    }
    throw "Port $port still busy. No process was forcibly terminated."
}
function Start-TmtService($name,$port,$exe) {
    $deadline=(Get-Date).AddMinutes(3)
    $reason='no listener'
    $nextStart=Get-Date
    do {
        $listener=@(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
        if ($listener.Count -gt 0) {
            $proc=Get-Process -Id $listener[0].OwningProcess -ErrorAction SilentlyContinue
            if ($proc -and $proc.Path -ne $exe) {throw "Unexpected listener on $port"}
            if ($proc) {
                try {
                    $body = & curl.exe --noproxy '*' --max-time 8 -fsS "http://127.0.0.1:$port/health"
                    if ($LASTEXITCODE -eq 0 -and ($body | ConvertFrom-Json).ok -eq $true) {
                        Write-Host "$name healthy on $port"
                        return
                    }
                    $reason="health failed, curl exit $LASTEXITCODE"
                } catch { $reason=$_.Exception.Message }
            }
        } elseif ((Get-Date) -ge $nextStart) {
            if ((Get-ScheduledTask -TaskName $name).State -ne 'Running') {
                Start-ScheduledTask -TaskName $name
            }
            $nextStart=(Get-Date).AddSeconds(15)
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    $result=(Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
    throw "$name startup timed out ($reason, task result $result)"
}

Get-Command curl.exe -ErrorAction Stop | Out-Null
Write-Output "Backup $backup"
try { Stop-TmtService $task 17321 } catch {
    $stopFailure=$_.Exception.Message
    Write-Warning $stopFailure
    Start-TmtService $task 17321 "$dir\node.exe"
    throw $stopFailure
}
try {
    foreach ($name in $files.Keys) {Copy-Item -LiteralPath $files[$name] -Destination "$dir\$name" -Force}
    Start-TmtService $task 17321 "$dir\node.exe"
    # Validate the running process rather than relying on one historical date.
    $body = & curl.exe --noproxy '*' --max-time 20 -fsS 'http://127.0.0.1:17321/health?cadence=1'
    if ($LASTEXITCODE) {throw "Cadence check failed, curl exit $LASTEXITCODE"}
    $info = $body | ConvertFrom-Json
    if (!$info.ok -or !$info.historyEnabled -or $info.liveMinutes -ne 5 -or
        $info.historyMinutes -ne 15 -or ($info.indices -join ',') -ne 'NSE_INDEX|Nifty 50,NSE_INDEX|Nifty Bank') {
        throw 'Running configuration does not match the 5/15 NSE update'
    }
    Write-Output 'UPDATE OK - Live 5 min / History 15 min IST - NIFTY and BANKNIFTY'
} catch {
    $failure=$_.Exception.Message
    Write-Warning "Original update failure: $failure"
    try {
        Stop-TmtService $task 17321
        foreach ($name in $files.Keys) {Copy-Item "$backup\$name" $dir -Force}
        Start-TmtService $task 17321 "$dir\node.exe"
    } catch {
        throw "Update failed: $failure. Rollback error: $($_.Exception.Message). Backup $backup"
    }
    throw "Update failed: $failure. Previous backend restored."
}
