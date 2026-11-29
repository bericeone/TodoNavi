param([string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path)

& (Join-Path $PSScriptRoot 'generate-icon.ps1') -Root $Root -WindowIcon
