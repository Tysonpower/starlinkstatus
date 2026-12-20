# Read-only checks: does not upload or run a speed test.
$env:PATH="$PSScriptRoot;$env:PATH"
Write-Host "PowerShell: $($PSVersionTable.PSVersion)"
Write-Host "Architecture: $([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)"
Write-Host "PowerShell 7+: $($PSVersionTable.PSVersion.Major -ge 7)"
Write-Host "Key file exists: $(Test-Path (Join-Path $PSScriptRoot 'TheKey.txt')) (contents not read)"
foreach($name in @('grpcurl','speedtest')){$tool=Get-Command $name -ErrorAction SilentlyContinue;if($tool){Write-Host "$name found: $($tool.Source)"}else{Write-Warning "$name missing (optional)"}}
foreach($url in @('https://starlinkstatus.space/api/v1/getservers','http://ip-api.com/json/')){
 try{$r=Invoke-WebRequest -Uri $url -TimeoutSec 8;Write-Host "${url}: HTTP $([int]$r.StatusCode)"}
 catch{Write-Warning "${url}: $($_.Exception.Message)"}
}
try{$client=[Net.Sockets.TcpClient]::new();$task=$client.ConnectAsync('192.168.100.1',9200);$connected=$task.Wait(3000) -and $client.Connected;$client.Dispose();Write-Host "Dishy TCP 9200 reachable: $connected"}
catch{Write-Warning 'Dishy TCP check failed.'}
Write-Host 'No API submissions or speed tests were performed.'
