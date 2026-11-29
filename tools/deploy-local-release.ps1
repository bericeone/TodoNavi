param([string]$Destination = '')

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$Destination) {
  $localSetting = Join-Path $repo 'config/local-release-directory.txt'
  if (!(Test-Path -LiteralPath $localSetting -PathType Leaf)) {
    throw 'Set the local release directory in config/local-release-directory.txt or pass -Destination.'
  }
  $Destination = (Get-Content -LiteralPath $localSetting -Raw).Trim()
}
if (![IO.Path]::IsPathFullyQualified($Destination)) {
  throw 'The local release directory must be an absolute path.'
}
$target = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
$targetInfo = Get-Item -LiteralPath $target -Force
if (!$targetInfo.PSIsContainer -or $targetInfo.FullName -ine $target -or
    ($targetInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
  throw 'The destination must be an existing, ordinary local program directory.'
}
if (!(Test-Path -LiteralPath (Join-Path $target 'TodoNavi.exe') -PathType Leaf) -and
    !(Test-Path -LiteralPath (Join-Path $target 'Todorbit.exe') -PathType Leaf)) {
  throw 'The destination does not contain an existing TodoNavi release.'
}

$bundle = (Resolve-Path -LiteralPath (Join-Path $repo 'build/windows/x64/runner/Release')).Path
$bundlePrefix = $bundle + '\'
$targetPrefix = $target + '\'
if ($bundle -ieq $target -or
    $bundle.StartsWith($targetPrefix, [StringComparison]::OrdinalIgnoreCase) -or
    $target.StartsWith($bundlePrefix, [StringComparison]::OrdinalIgnoreCase)) {
  throw 'The build output and destination must be separate directories.'
}
. (Join-Path $PSScriptRoot 'google-drive-release-config.ps1')
Assert-GoogleDriveReleaseBundle $bundle $repo
if (!(Test-Path -LiteralPath (Join-Path $bundle 'TodoNaviWidget.exe') -PathType Leaf)) {
  throw 'The Release bundle is missing TodoNaviWidget.exe.'
}
$items = @(Get-ChildItem -LiteralPath $bundle -Recurse -Force)
if ($items | Where-Object {
    ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
    $_.Name -in 'Todorbit.exe', 'TodorbitWidget.exe', 'todorbit-build.json' -or
    $_.Name -match '(?i)\.(sqlite|db)(-(wal|shm))?$|\.(pfx|p12|pem|key)$'
  }) {
  throw 'The Release bundle contains linked, obsolete, or private files.'
}

$parent = Split-Path -Parent $target
$name = Split-Path -Leaf $target
$stamp = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$stage = Join-Path $parent ".$name-stage-$stamp"
$backup = Join-Path $parent "$name-backup-$stamp"
foreach ($path in $stage, $backup) {
  if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($path)) -ine $parent -or
      (Test-Path -LiteralPath $path)) { throw 'Release staging paths must be new siblings of the destination.' }
}
New-Item -ItemType Directory -Path $stage | Out-Null
Get-ChildItem -LiteralPath $bundle -Force | Copy-Item -Destination $stage -Recurse
Copy-Item -LiteralPath (Join-Path $repo 'THIRD_PARTY_NOTICES.md') -Destination $stage
Copy-Item -LiteralPath (Join-Path $repo 'third_party') -Destination $stage -Recurse

# The marker determines which existing profile is selected at this path.
$marker = Join-Path $target 'PORTABLE-MODE'
if (Test-Path -LiteralPath $marker -PathType Leaf) {
  Copy-Item -LiteralPath $marker -Destination $stage
}
$payload = @($items | Where-Object { !$_.PSIsContainer })
foreach ($file in $payload) {
  $relative = [IO.Path]::GetRelativePath($bundle, $file.FullName)
  if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne
      (Get-FileHash -LiteralPath (Join-Path $stage $relative)).Hash) {
    throw "Staged file differs from the Release bundle: $relative"
  }
}
$active = Get-Process -Name TodoNavi,TodoNaviWidget,Todorbit,TodorbitWidget -ErrorAction SilentlyContinue |
  Where-Object { $_.Path -and $_.Path.StartsWith($targetPrefix, [StringComparison]::OrdinalIgnoreCase) }
if ($active) { throw "Close TodoNavi and its widget in $target before replacing the release." }
if ((Resolve-Path -LiteralPath $stage).Path -ine $stage -or
    (Resolve-Path -LiteralPath $target).Path -ine $target) {
  throw 'A release directory changed before replacement.'
}
Move-Item -LiteralPath $target -Destination $backup
try {
  Move-Item -LiteralPath $stage -Destination $target
} catch {
  if (!(Test-Path -LiteralPath $target)) { Move-Item -LiteralPath $backup -Destination $target }
  throw
}
[pscustomobject]@{
  Destination = $target
  Backup = $backup
  VerifiedFiles = $payload.Count
  SHA256 = (Get-FileHash -LiteralPath (Join-Path $target 'TodoNavi.exe')).Hash
}
