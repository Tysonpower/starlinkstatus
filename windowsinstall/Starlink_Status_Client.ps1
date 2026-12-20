# Starlink Status Windows Client 1.3.1 - PowerShell 7
param([Alias('key')][string]$k,[Alias('dishy')][switch]$d,[Alias('speedtest')][switch]$s,[Alias('interval')][ValidateRange(15,86400)][int]$i=900,[Alias('once')][switch]$o,[Alias('verbose')][switch]$v)
$Version='1.31'; $Api='https://starlinkstatus.space/api/v1'; $Folder=$PSScriptRoot
$env:PATH="$Folder;$env:PATH"; $LogDir=Join-Path $Folder 'logs'; $ErrorActionPreference='Stop'
$script:Key=''; $script:Rejected=$false; $script:Servers=@(); $script:ServersAt=[datetime]::MinValue
$script:Mutex=$null; $script:OwnsMutex=$false
function Log([string]$Text,[string]$Level='INFO') {
 if ($script:Key) { $Text=$Text.Replace($script:Key,'[REDACTED]') }
 $line='[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Text
 $color=switch($Level){'OK'{'Green'} 'WARN'{'Yellow'} 'ERROR'{'Red'} default{'Cyan'}}
 Write-Host $line -ForegroundColor $color
 try { if (!(Test-Path $LogDir)) { $null=New-Item -ItemType Directory -Path $LogDir -Force }
 Add-Content -LiteralPath (Join-Path $LogDir ('starlinkstatus_{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))) -Value $line }
 catch { Write-Warning 'Could not write log.' }
}
function Read-Key([string]$Arg) {
 if ([string]::IsNullOrWhiteSpace($Arg)) { throw 'Provide -k TheKey.txt' }
 $path=$Arg; if (![IO.Path]::IsPathRooted($path)) { $path=Join-Path $Folder $path }
 if (Test-Path -LiteralPath $path -PathType Leaf) { $key=(Get-Content -LiteralPath $path -Raw).Trim(); Log 'API key loaded from file.' }
 else { if ($Arg -match '[\\/]' -or $Arg -match '\.txt$') { throw "Key file missing: $path" }; $key=$Arg.Trim(); Log 'Using command-line key; file recommended.' 'WARN' }
 if (!$key -or $key -match '[\r\n]') { throw 'Key must contain one nonempty line.' }
 return $key
}
function Servers {
 if ($script:Servers.Count -and ((Get-Date)-$script:ServersAt).TotalMinutes -lt 15) { return $script:Servers }
 try { $content=(Invoke-WebRequest -Uri "$Api/getservers" -TimeoutSec 8).Content
 $names=@($content -split '\s+' | Where-Object { $_ } | Select-Object -Unique)
 if (!$names.Count) { throw 'Empty server list.' }; $script:Servers=$names; $script:ServersAt=Get-Date; Log "Loaded $($names.Count) ping servers." 'OK' }
 catch { if (!$script:Servers.Count) { throw }; Log 'Server refresh failed, using cached list.' 'WARN' }
 return $script:Servers
}
function Pings([string[]]$Names) {
 $result=@{}; $clock=[Diagnostics.Stopwatch]::StartNew()
 $rows=@($Names | ForEach-Object -Parallel {
  $name=$_; $ping=[Net.NetworkInformation.Ping]::new(); $samples=[Collections.Generic.List[double]]::new()
  try { for($j=0;$j -lt 3;$j++) { try { $reply=$ping.Send($name,1000); if($reply.Status -eq [Net.NetworkInformation.IPStatus]::Success) { $samples.Add([double]$reply.RoundtripTime) } } catch {} } }
  finally { $ping.Dispose() }
  $avg=-1; if($samples.Count) { $avg=[math]::Round(($samples | Measure-Object -Average).Average,2) }
  [pscustomobject]@{Name=$name;Avg=$avg;Replies=$samples.Count}
 } -ThrottleLimit 5)
 foreach($row in $rows) { $result[$row.Name]=$row.Avg; $level=if($row.Replies){'OK'}else{'WARN'}
 Log "Ping $($row.Name): $($row.Avg) ms; replies $($row.Replies)/3; loss $([math]::Round(100*(3-$row.Replies)/3))%" $level }
 $clock.Stop(); Log "Ping batch duration: $([math]::Round($clock.Elapsed.TotalSeconds,2)) s"
 return $result
}
function Dishy {
 if(!$d){return @{}}; if(!(Get-Command grpcurl -ErrorAction SilentlyContinue)){Log 'grpcurl missing.' 'WARN';return @{}}
 try { $raw='{"getStatus":{}}' | & grpcurl -plaintext -emit-defaults -max-time 5 -d '@' 192.168.100.1:9200 SpaceX.API.Device.Device/Handle 2>&1
 if($LASTEXITCODE -ne 0){throw "grpcurl exit $LASTEXITCODE"}; $data=($raw -join "`n") | ConvertFrom-Json
 $status=$data.dishGetStatus; if($status){ Log "Dishy: POP ping=$($status.popPingLatencyMs) ms, obstructed=$($status.obstructionStats.currentlyObstructed), uptime=$($status.deviceState.uptimeS) s" 'OK' }
 else {Log 'Dishy status collected.' 'OK'}; return $data }
 catch {Log "Dishy collection failed: $($_.Exception.Message)" 'WARN';return @{}}
}
function Geo {
 try { $data=Invoke-RestMethod -Uri 'http://ip-api.com/json/' -TimeoutSec 8; Log 'Geolocation collected.' 'OK';return $data }
 catch {Log 'Geolocation unavailable.' 'WARN';return @{}}
}
function Speed {
 if(!$s){return @{}};if(!(Get-Command speedtest -ErrorAction SilentlyContinue)){Log 'Ookla speedtest missing.' 'WARN';return @{}}
 # A child process with an explicit wall-clock timeout; avoid hanging the scheduler.
 $stdout=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()+'.json')
 $stderr=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()+'.err')
 try {Log 'Running Ookla Speedtest (60-second limit)...'
 $proc=Start-Process -FilePath (Get-Command speedtest).Source -ArgumentList @('--accept-license','--accept-gdpr','-f','json') -PassThru -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr
 if(!$proc.WaitForExit(60000)){ $proc.Kill();$proc.WaitForExit();throw 'Speedtest exceeded 60 seconds.' }
 if($proc.ExitCode -ne 0){throw "Speedtest exited $($proc.ExitCode)"}
 $data=(Get-Content -LiteralPath $stdout -Raw) | ConvertFrom-Json
 Log 'Speedtest collected.' 'OK';return $data }
 catch {Log "Speedtest unavailable: $($_.Exception.Message)" 'WARN';return @{}}
 finally {Remove-Item -LiteralPath $stdout,$stderr -Force -ErrorAction SilentlyContinue}
}
function Upload([string]$Kind,[hashtable]$Payload) {
 $json=$Payload | ConvertTo-Json -Depth 60 -Compress; $null=$json | ConvertFrom-Json
 Log "Submitting $Kind ($([Text.Encoding]::UTF8.GetByteCount($json)) bytes)..."
 if($v){Log "Payload summary: pingServers=$($Payload.ping.Count), Dishy=$($Payload.dishyStatus.Count -gt 0), Geo=$($null -ne $Payload.geo), Speed=$($null -ne $Payload.speed)"}
 try { $r=Invoke-WebRequest -Uri "$Api/$Kind" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 10
 Log "HTTP $([int]$r.StatusCode): $($r.Content)" 'OK';return $true }
 catch { $status='';$msg=$_.Exception.Message
 if($_.Exception.Response){try{$status=[int]$_.Exception.Response.StatusCode}catch{};try{$msg=$_.ErrorDetails.Message}catch{}}
 Log "Upload failed HTTP $status : $msg" 'ERROR'
 if($status -in @(401,403) -or $msg -match 'API Key NOT VALID'){$script:Rejected=$true};return $false }
}
function Collect([string]$Kind) {
 $timer=[Diagnostics.Stopwatch]::StartNew();Log "Starting $Kind collection."
 try { $names=@(Servers);$ping=Pings $names;$dish=Dishy
 $payload=@{key=$script:Key;ping=$ping;dishyStatus=$dish;version=$Version}
 if($Kind -eq 'lowres'){$payload.geo=Geo;$payload.speed=Speed}
 $ok=Upload $Kind $payload;return $ok }
 catch {Log "$Kind collection failed: $($_.Exception.Message)" 'ERROR';return $false}
 finally {$timer.Stop();Log "$Kind collection duration: $([math]::Round($timer.Elapsed.TotalSeconds,2)) s"}
}
$exitCode=0
try {
 if($PSVersionTable.PSVersion.Major -lt 7){throw 'PowerShell 7 or later required.'}
 $script:Mutex=[Threading.Mutex]::new($false,'Local\StarlinkStatusClient131')
 try{$script:OwnsMutex=$script:Mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$script:OwnsMutex=$true}
 if(!$script:OwnsMutex){throw 'Another client instance is already running.'}
 if(!(Test-Path $LogDir)){$null=New-Item -ItemType Directory -Path $LogDir -Force}
 Get-ChildItem $LogDir -Filter 'starlinkstatus_*.log' | Where-Object {$_.LastWriteTime -lt (Get-Date).AddDays(-14)} | Remove-Item -Force
 $script:Key=Read-Key $k
 Log "Client $Version started; PowerShell $($PSVersionTable.PSVersion); $([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)"
 Log "Once=$o Dishy=$d Speedtest=$s LowresInterval=$i seconds"
 if($o){if(!(Collect 'lowres')){$exitCode=1}}
 else {
  # Fixed cadence from scheduled starts, no overlapping requests. Skip missed slots rather than burst uploads.
  $nextHigh=Get-Date;$nextLow=Get-Date
  while($true){$now=Get-Date
   if($now -ge $nextLow){$null=Collect 'lowres';$now=Get-Date
    do{$nextLow=$nextLow.AddSeconds($i)}while($nextLow -le $now)
    do{$nextHigh=$nextHigh.AddSeconds(15)}while($nextHigh -le $now)
   } elseif($now -ge $nextHigh){$null=Collect 'highres';$now=Get-Date
    do{$nextHigh=$nextHigh.AddSeconds(15)}while($nextHigh -le $now)
   }
   if($script:Rejected){throw 'API credentials rejected; monitoring stopped.'}
   Start-Sleep -Milliseconds 500
  }
 }
} catch {Log "Fatal: $($_.Exception.Message)" 'ERROR';$exitCode=1}
finally {if($script:OwnsMutex -and $script:Mutex){$script:Mutex.ReleaseMutex()};if($script:Mutex){$script:Mutex.Dispose()}}
exit $exitCode
