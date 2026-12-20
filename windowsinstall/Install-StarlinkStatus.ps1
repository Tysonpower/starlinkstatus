# Interactive prerequisite checker and local API key setup; no external downloads.
param([switch]$SkipKeyPrompt)
$folder=$PSScriptRoot; $env:PATH="$folder;$env:PATH"
Write-Host 'Starlink Status Windows setup' -ForegroundColor Cyan
Write-Host "PowerShell: $($PSVersionTable.PSVersion) / $([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)"
if($PSVersionTable.PSVersion.Major -lt 7){Write-Warning 'Install PowerShell 7 before running the client.'}
foreach($tool in @('grpcurl','speedtest')){$found=Get-Command $tool -ErrorAction SilentlyContinue;if($found){Write-Host "[OK] $tool : $($found.Source)"}else{Write-Warning "$tool missing (optional). Download from official links in README.md."}}
$keyfile=Join-Path $folder 'TheKey.txt'
if(!(Test-Path $keyfile) -and !$SkipKeyPrompt){
 if((Read-Host 'Create TheKey.txt now? (y/N)') -eq 'y'){
  $secret=Read-Host 'API key (hidden)' -AsSecureString
  $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
  try{$key=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}
  if($key -and $key -notmatch '[\r\n]'){
   [IO.File]::WriteAllText($keyfile,$key.Trim(),[Text.UTF8Encoding]::new($false))
   Write-Host 'Key file created. Restrict access and never commit this file.' -ForegroundColor Green
  }else{Write-Warning 'No valid key entered.'}
 }
}
Write-Host 'Next: pwsh -NoProfile -ExecutionPolicy Bypass -File .\Test-StarlinkStatus.ps1'
