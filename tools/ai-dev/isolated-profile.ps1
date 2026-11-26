param(
  [ValidateSet('test', 'run', 'release')]
  [string]$Mode = 'test',
  [string[]]$TargetArgs = @(),
  [switch]$KeepProfile
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$profileRoot = Join-Path $env:TEMP ('todorbit-ai-dev-' + [guid]::NewGuid().ToString('N').Substring(0, 10))
$appData = Join-Path $profileRoot 'AppData\Roaming'
$localAppData = Join-Path $profileRoot 'AppData\Local'
New-Item -ItemType Directory -Force -Path $appData, $localAppData | Out-Null

Write-Host "=== Todorbit AI Isolated Profile ===" -ForegroundColor Cyan
Write-Host "Repo        : $repo"
Write-Host "APPDATA     : $appData"
Write-Host "LOCALAPPDATA: $localAppData"
Write-Host "Expected DB : $(Join-Path $appData 'TodoPilot\life_manager.sqlite')"
Write-Host "Mode        : $Mode"

$oldAppData = $env:APPDATA
$oldLocalAppData = $env:LOCALAPPDATA
Push-Location $repo
try {
  $env:APPDATA = $appData
  $env:LOCALAPPDATA = $localAppData
  $flutter = if (Test-Path 'D:\flutter\bin\flutter.bat') { 'D:\flutter\bin\flutter.bat' } else { 'flutter' }

  switch ($Mode) {
    'test' {
      $argsList = @('test', '--no-pub', '--concurrency=1') + $TargetArgs
      & $flutter @argsList
      exit $LASTEXITCODE
    }
    'run' {
      $argsList = @('run', '-d', 'windows') + $TargetArgs
      & $flutter @argsList
      exit $LASTEXITCODE
    }
    'release' {
      $exe = Join-Path $repo 'build\windows\x64\runner\Release\Todorbit.exe'
      if (-not (Test-Path $exe)) {
        throw "Release executable not found: $exe. Run .\tools\build-windows-release.ps1 first."
      }
      & $exe @TargetArgs
      exit $LASTEXITCODE
    }
  }
} finally {
  Pop-Location
  $env:APPDATA = $oldAppData
  $env:LOCALAPPDATA = $oldLocalAppData
  if (-not $KeepProfile -and (Test-Path $profileRoot)) {
    Remove-Item -Recurse -Force $profileRoot -ErrorAction SilentlyContinue
  } elseif ($KeepProfile) {
    Write-Host "Preserved isolated profile at: $profileRoot" -ForegroundColor Yellow
  }
}
