param(
  [string]$Version = "",
  [string]$OutDir = "",
  [string]$CacheDir = ""
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Version) {
  $Version = (Get-Content (Join-Path $ScriptDir "version") -Raw).Trim()
}
if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {
  throw "invalid OpenBot version: $Version"
}
if (-not $OutDir) {
  $OutDir = Join-Path $env:TEMP "openbot-mda-desktop"
}
if (-not $CacheDir) {
  $CacheDir = Join-Path $env:TEMP "openbot-mda-cache"
}
New-Item -ItemType Directory -Force -Path $OutDir, $CacheDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$CacheDir = (Resolve-Path $CacheDir).Path

$DefaultsPath = Join-Path $ScriptDir "defaults.json"
$Defaults = Get-Content $DefaultsPath -Raw | ConvertFrom-Json
$Work = Join-Path ([System.IO.Path]::GetTempPath()) ("openbot-win-build-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $Work | Out-Null

function Invoke-Curl([string]$Url, [string]$Destination) {
  & curl.exe --fail --location --retry 3 --retry-delay 2 --output $Destination $Url
  if ($LASTEXITCODE -ne 0) { throw "download failed: $Url" }
}

function Get-Sha256([string]$Path) {
  return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

try {
  Write-Host "Building OpenBot-MDA $Version (Windows x64)"
  $UpstreamName = "OpenBot-$Version-x64.exe"
  $UpstreamUrl = "https://github.com/openbot-hub/openbot/releases/download/v$Version/$UpstreamName"
  $SumsUrl = "https://github.com/openbot-hub/openbot/releases/download/v$Version/SHA256SUMS-windows.txt"
  $Upstream = Join-Path $CacheDir $UpstreamName
  $Sums = Join-Path $CacheDir "SHA256SUMS-windows-$Version.txt"
  if (-not (Test-Path $Upstream)) { Invoke-Curl $UpstreamUrl $Upstream }
  if (-not (Test-Path $Sums)) { Invoke-Curl $SumsUrl $Sums }

  $Expected = $null
  foreach ($Line in Get-Content $Sums) {
    $Parts = $Line -split '\s+', 2
    if ($Parts.Length -eq 2 -and $Parts[1].Trim() -eq $UpstreamName) { $Expected = $Parts[0].ToLowerInvariant() }
  }
  if (-not $Expected) { throw "no upstream checksum for $UpstreamName" }
  $Actual = Get-Sha256 $Upstream
  if ($Actual -ne $Expected) { throw "upstream installer checksum mismatch: $Actual != $Expected" }

  $SevenZip = (Get-Command 7z.exe -ErrorAction SilentlyContinue).Source
  if (-not $SevenZip) {
    foreach ($Candidate in @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) {
      if (Test-Path $Candidate) { $SevenZip = $Candidate; break }
    }
  }
  if (-not $SevenZip) { throw "7-Zip (7z.exe) is required" }

  $Outer = Join-Path $Work "outer"
  $Stage = Join-Path $Work "stage"
  New-Item -ItemType Directory -Force -Path $Outer, $Stage | Out-Null
  & $SevenZip x -y "-o$Outer" $Upstream '$PLUGINSDIR/app-64.7z' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "could not extract the NSIS app archive" }
  $Inner = Join-Path $Outer '$PLUGINSDIR\app-64.7z'
  if (-not (Test-Path $Inner)) { throw "upstream installer did not contain app-64.7z" }
  & $SevenZip x -y "-o$Stage" $Inner | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "could not extract app-64.7z" }
  if (-not (Test-Path (Join-Path $Stage "OpenBot.exe"))) { throw "unexpected upstream payload" }

  $UpdateMetadata = Join-Path $Stage "resources\app-update.yml"
  if (Test-Path $UpdateMetadata) { Remove-Item -Force $UpdateMetadata }
  if (Test-Path $UpdateMetadata) { throw "updater metadata was not removed" }

  $CompanyDir = Join-Path $Stage "resources\openbot-company"
  $CompanyDefaults = Join-Path $CompanyDir "defaults"
  New-Item -ItemType Directory -Force -Path $CompanyDefaults | Out-Null
  $Python = Get-Command python.exe -ErrorAction SilentlyContinue
  if (-not $Python) { $Python = Get-Command python -ErrorAction SilentlyContinue }
  if (-not $Python) { $Python = Get-Command py -ErrorAction SilentlyContinue }
  if (-not $Python) { throw "python is required to generate defaults" }
  & $Python.Source (Join-Path $ScriptDir "prepare_seed.py") $DefaultsPath $CompanyDefaults
  if ($LASTEXITCODE -ne 0) { throw "prepare_seed.py failed" }

  # Build the small launcher that sets the MDA & Co environment and seeds
  # missing defaults before starting the untouched upstream OpenBot binary.
  $Template = Get-Content (Join-Path $ScriptDir "launcher.cs.template") -Raw
  $AuthUrl = [string]$Defaults.authApiUrl
  $SignalUrl = [string]$Defaults.signalUrl
  $AuthLiteral = $AuthUrl.Replace('\', '\\').Replace('"', '\"')
  $SignalLiteral = $SignalUrl.Replace('\', '\\').Replace('"', '\"')
  $LauncherCs = Join-Path $Work "OpenBotMdaLauncher.cs"
  $Template.Replace('__AUTH_URL__', $AuthLiteral).Replace('__SIGNAL_URL__', $SignalLiteral) | Set-Content -Encoding UTF8 $LauncherCs

  $Csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
  if (-not (Test-Path $Csc)) { throw "C# compiler not found at $Csc" }
  $LauncherExe = Join-Path $Stage "OpenBot MDA.exe"
  & $Csc /nologo /target:winexe "/out:$LauncherExe" /r:System.dll $LauncherCs
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $LauncherExe)) { throw "launcher compile failed" }

  $Makensis = (Get-Command makensis.exe -ErrorAction SilentlyContinue).Source
  if (-not $Makensis) {
    foreach ($Candidate in @("${env:ProgramFiles(x86)}\NSIS\makensis.exe", "$env:ProgramFiles\NSIS\makensis.exe")) {
      if (Test-Path $Candidate) { $Makensis = $Candidate; break }
    }
  }
  if (-not $Makensis) { throw "NSIS makensis.exe is required" }

  $OutName = "OpenBot-MDA-$Version-x64-Setup.exe"
  $OutPath = Join-Path $OutDir $OutName
  if (Test-Path $OutPath) { Remove-Item -Force $OutPath }
  & $Makensis /V3 "/DVERSION=$Version" "/DAPP_DIR=$Stage" "/DOUT_FILE=$OutPath" (Join-Path $ScriptDir "installer.nsi")
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $OutPath)) { throw "NSIS installer build failed" }

  $Hash = Get-Sha256 $OutPath
  "$Hash  $OutName" | Set-Content -Encoding ASCII (Join-Path $OutDir "$OutName.sha256")
  Write-Host "Built $OutPath"
  Write-Host "SHA-256: $Hash"
}
finally {
  if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
}
