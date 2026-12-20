# Starlink Status Windows Client v1.3.1
# Requires PowerShell 7. Supports Windows x64 and ARM64.
param(
    [Alias('key')][string]$k,
    [Alias('dishy')][switch]$d,
    [Alias('speedtest')][switch]$s,
    [ValidateRange(0,86400)][int]$hr = 0,
    [Alias('i','interval')][ValidateRange(15,86400)][int]$lr = 900,
    [Alias('once')][switch]$o,
    [Alias('verbose')][switch]$v
)

$Version = '1.31'
$BaseUrl = 'https://starlinkstatus.space/api/v1'
$Folder = $PSScriptRoot
$LogDir = Join-Path $Folder 'logs'
$ErrorActionPreference = 'Stop'
$env:PATH = "$Folder;$env:PATH"
$script:ApiKey = ''
$script:ApiRejected = $false
$script:Servers = @()
$script:LastServers = [datetime]::MinValue
$script:Mutex = $null
$script:MutexOwned = $false
$exitCode = 0

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    if ($script:ApiKey) { $Message = $Message.Replace($script:ApiKey, '[REDACTED]') }
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    $color = switch ($Level) { 'ERROR' {'Red'} 'WARN' {'Yellow'} 'OK' {'Green'} default {'Cyan'} }
    Write-Host $line -ForegroundColor $color
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) {
            New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
        }
        Add-Content -LiteralPath (Join-Path $LogDir ('starlinkstatus_{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))) -Value $line -Encoding utf8
    } catch { Write-Warning 'Could not write to log file.' }
}

function Read-Key {
    param([string]$InputKey)
    if ([string]::IsNullOrWhiteSpace($InputKey)) { throw 'Provide -k TheKey.txt.' }
    $candidate = $InputKey
    if (-not [IO.Path]::IsPathRooted($candidate)) { $candidate = Join-Path $Folder $candidate }
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
        $value = (Get-Content -LiteralPath $candidate -Raw).Trim()
        Write-Log 'API key loaded from file.' 'OK'
    } else {
        if ($InputKey -match '[\/]' -or $InputKey -match '\.txt$') { throw "Key file not found: $candidate" }
        $value = $InputKey.Trim()
        Write-Log 'API key provided on command line; using a file is safer.' 'WARN'
    }
    if (-not $value -or $value -match '[\r\n]') { throw 'API key must be one nonempty line.' }
    return $value
}

function Get-Servers {
    if ($script:Servers.Count -gt 0 -and ((Get-Date) - $script:LastServers).TotalMinutes -lt 15) {
        return $script:Servers
    }
    try {
        $raw = (Invoke-WebRequest -Uri "$BaseUrl/getservers" -TimeoutSec 8).Content
        $names = @($raw -split '\s+' | Where-Object { $_ } | Select-Object -Unique)
        if ($names.Count -eq 0) { throw 'Empty server list.' }
        $script:Servers = $names
        $script:LastServers = Get-Date
        Write-Log "Loaded $($names.Count) ping servers." 'OK'
    } catch {
        if ($script:Servers.Count -eq 0) { throw "Server lookup failed: $($_.Exception.Message)" }
        Write-Log "Server refresh failed; using cached list: $($_.Exception.Message)" 'WARN'
    }
    return $script:Servers
}

function Get-Pings {
    param([string[]]$Servers)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $result = @{}
    $measurements = @($Servers | ForEach-Object -Parallel {
        $server = $_
        $samples = [Collections.Generic.List[double]]::new()
        $ping = [Net.NetworkInformation.Ping]::new()
        try {
            for ($n = 0; $n -lt 3; $n++) {
                try {
                    $reply = $ping.Send($server, 1000)
                    if ($reply.Status -eq [Net.NetworkInformation.IPStatus]::Success) {
                        $samples.Add([double]$reply.RoundtripTime)
                    }
                } catch { }
            }
        } finally { $ping.Dispose() }
        $average = -1
        if ($samples.Count -gt 0) {
            $average = [math]::Round(($samples | Measure-Object -Average).Average, 2)
        }
        [pscustomobject]@{ Server = $server; Average = $average; Replies = $samples.Count }
    } -ThrottleLimit 5)
    foreach ($entry in $measurements) {
        $result[$entry.Server] = $entry.Average
        $loss = [math]::Round(100 * (3 - $entry.Replies) / 3)
        $level = if ($entry.Replies -eq 0) { 'WARN' } else { 'OK' }
        Write-Log "Ping $($entry.Server): $($entry.Average) ms ($($entry.Replies)/3 replies, $loss% loss)" $level
    }
    $timer.Stop()
    Write-Log "Ping batch completed in $([math]::Round($timer.Elapsed.TotalSeconds,2)) seconds."
    return $result
}

function Get-Dishy {
    if (-not $d) { return @{} }
    if (-not (Get-Command grpcurl -ErrorAction SilentlyContinue)) {
        Write-Log 'grpcurl not found; Dishy skipped.' 'WARN'
        return @{}
    }
    try {
        Write-Log 'Requesting Dishy status...'
        # stdin avoids Windows command-line JSON quote escaping issues.
        $raw = '{"getStatus":{}}' | & grpcurl -plaintext -emit-defaults -max-time 5 -d '@' 192.168.100.1:9200 SpaceX.API.Device.Device/Handle 2>&1
        if ($LASTEXITCODE -ne 0) { throw "grpcurl exited with code $LASTEXITCODE" }
        $data = ($raw -join "`n") | ConvertFrom-Json
        $status = $data.dishGetStatus
        if ($null -ne $status) {
            Write-Log "Dishy: POP latency=$($status.popPingLatencyMs) ms; obstructed=$($status.obstructionStats.currentlyObstructed); uptime=$($status.deviceState.uptimeS) s" 'OK'
        } else { Write-Log 'Dishy status collected.' 'OK' }
        return $data
    } catch {
        Write-Log "Dishy failed: $($_.Exception.Message)" 'WARN'
        return @{}
    }
}

function Get-Geo {
    try {
        $geo = Invoke-RestMethod -Uri 'http://ip-api.com/json/' -TimeoutSec 8
        Write-Log 'Geolocation collected.' 'OK'
        return $geo
    } catch {
        Write-Log "Geolocation failed: $($_.Exception.Message)" 'WARN'
        return @{}
    }
}

function Get-Speed {
    if (-not $s) { return @{} }
    $command = Get-Command speedtest -ErrorAction SilentlyContinue
    if (-not $command) { Write-Log 'Ookla Speedtest not found; skipped.' 'WARN'; return @{} }
    # Launch as a child process so a stuck speedtest cannot block indefinitely.
    $outFile = Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString()) + '.json')
    $errFile = Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString()) + '.err')
    try {
        Write-Log 'Starting Ookla Speedtest (60-second limit)...'
        $process = Start-Process -FilePath $command.Source -ArgumentList @('--accept-license','--accept-gdpr','-f','json') -PassThru -NoNewWindow -RedirectStandardOutput $outFile -RedirectStandardError $errFile
        if (-not $process.WaitForExit(60000)) {
            $process.Kill()
            $process.WaitForExit()
            throw 'Speedtest exceeded 60 seconds.'
        }
        if ($process.ExitCode -ne 0) { throw "Speedtest exited with code $($process.ExitCode)" }
        $data = (Get-Content -LiteralPath $outFile -Raw) | ConvertFrom-Json
        Write-Log 'Speedtest collected.' 'OK'
        return $data
    } catch {
        Write-Log "Speedtest failed: $($_.Exception.Message)" 'WARN'
        return @{}
    } finally {
        Remove-Item -LiteralPath $outFile,$errFile -Force -ErrorAction SilentlyContinue
    }
}

function Send-Result {
    param([ValidateSet('lowres','highres')][string]$Kind, [hashtable]$Payload)
    $url = "$BaseUrl/$Kind"
    $json = $Payload | ConvertTo-Json -Depth 60 -Compress
    $null = $json | ConvertFrom-Json
    Write-Log "Submitting $Kind ($([Text.Encoding]::UTF8.GetByteCount($json)) bytes) to $url..."
    if ($v) {
        Write-Log "Payload summary: pingServers=$($Payload.ping.Count), DishyEnabled=$d, SpeedtestEnabled=$s, Type=$Kind"
    }
    try {
        $response = Invoke-WebRequest -Uri $url -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 10
        Write-Log "HTTP $([int]$response.StatusCode): $($response.Content)" 'OK'
        return $true
    } catch {
        $status = ''
        $body = $_.Exception.Message
        if ($_.Exception.Response) {
            try { $status = [int]$_.Exception.Response.StatusCode } catch { }
            if ($_.ErrorDetails.Message) { $body = $_.ErrorDetails.Message }
        }
        Write-Log "Upload failed (HTTP $status): $body" 'ERROR'
        if ($status -in @(401,403) -or $body -match 'API Key NOT VALID') { $script:ApiRejected = $true }
        return $false
    }
}

function Collect {
    param([ValidateSet('lowres','highres')][string]$Kind)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    Write-Log "Starting $Kind collection."
    try {
        $hosts = @(Get-Servers)
        $pings = Get-Pings -Servers $hosts
        $dish = Get-Dishy
        $payload = @{ key=$script:ApiKey; ping=$pings; dishyStatus=$dish; version=$Version }
        if ($Kind -eq 'lowres') {
            $payload.geo = Get-Geo
            $payload.speed = Get-Speed
        }
        $ok = Send-Result -Kind $Kind -Payload $payload
        if ($ok) { Write-Log "$Kind completed." 'OK' }
        return $ok
    } catch {
        Write-Log "$Kind failed: $($_.Exception.Message)" 'ERROR'
        return $false
    } finally {
        $timer.Stop()
        Write-Log "$Kind collection duration: $([math]::Round($timer.Elapsed.TotalSeconds,2)) seconds."
    }
}

try {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 or newer is required.' }
    $script:Mutex = [Threading.Mutex]::new($false, 'Local\StarlinkStatusClient131')
    try { $script:MutexOwned = $script:Mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $script:MutexOwned = $true }
    if (-not $script:MutexOwned) { throw 'Another Starlink Status client is already running.' }
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    Get-ChildItem -LiteralPath $LogDir -Filter 'starlinkstatus_*.log' |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-14) } |
        Remove-Item -Force -ErrorAction SilentlyContinue

    $script:ApiKey = Read-Key $k
    Write-Log "Client $Version started; PowerShell $($PSVersionTable.PSVersion); architecture $([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)"
    Write-Log "Run once=$o; Dishy=$d; Speedtest=$s; lowres interval=$lr seconds"
    if ($hr -eq 0) { Write-Log 'High-resolution monitoring DISABLED.' }
    else { Write-Log "High-resolution interval=$hr seconds." }

    if ($o) {
        if (-not (Collect 'lowres')) { $exitCode = 1 }
    } else {
        $nextLow = Get-Date
        $nextHigh = Get-Date
        Write-Log 'Continuous monitoring started. Press Ctrl+C to stop.'
        while ($true) {
            $now = Get-Date
            if ($now -ge $nextLow) {
                $null = Collect 'lowres'
                $now = Get-Date
                do { $nextLow = $nextLow.AddSeconds($lr) } while ($nextLow -le $now)
                # A lowres sample includes ping and Dishy; skip highres slots due during it.
                if ($hr -gt 0) {
                    do { $nextHigh = $nextHigh.AddSeconds($hr) } while ($nextHigh -le $now)
                }
                Write-Log "Next low-resolution collection: $nextLow"
            } elseif ($hr -gt 0 -and $now -ge $nextHigh) {
                $null = Collect 'highres'
                $now = Get-Date
                do { $nextHigh = $nextHigh.AddSeconds($hr) } while ($nextHigh -le $now)
            }
            if ($script:ApiRejected) { throw 'API rejected credentials; stopping monitoring.' }
            Start-Sleep -Milliseconds 500
        }
    }
} catch {
    Write-Log "Fatal: $($_.Exception.Message)" 'ERROR'
    $exitCode = 1
} finally {
    if ($script:MutexOwned -and $script:Mutex) { $script:Mutex.ReleaseMutex() }
    if ($script:Mutex) { $script:Mutex.Dispose() }
}
exit $exitCode
