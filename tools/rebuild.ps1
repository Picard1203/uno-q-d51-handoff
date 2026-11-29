# Rebuild D51_bundle\ from this repo (Windows PowerShell 5+ or pwsh). Needs git on PATH.
# Usage: powershell -ExecutionPolicy Bypass -File tools\rebuild.ps1 [-Out <dir>]
param([string]$Out = "")
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = Join-Path $Root "D51_bundle" }
$Work = Join-Path $Out ".work"
New-Item -ItemType Directory -Force -Path (Join-Path $Out "repos"), (Join-Path $Out "big"), (Join-Path $Work "bundles"), (Join-Path $Work "big") | Out-Null
Set-Location $Root

function Join-Parts([string]$base, [string]$dest) {
  $parts = Get-ChildItem -Path "$base.part-*" | Sort-Object Name
  $fs = [System.IO.File]::Create($dest)
  try { foreach ($p in $parts) { $in = [System.IO.File]::OpenRead($p.FullName); try { $in.CopyTo($fs) } finally { $in.Close() } } }
  finally { $fs.Close() }
}

Write-Host "== 1/4 join parts"
foreach ($first in (Get-ChildItem bundles\*.part-aa, big\*.part-aa -ErrorAction SilentlyContinue)) {
  $rel = (Resolve-Path -Relative $first.FullName) -replace '^\.\\', '' -replace '\.part-aa$', ''
  $base = Join-Path $Root $rel
  Join-Parts $base (Join-Path $Work $rel)
  Write-Host "joined $rel"
}
Get-ChildItem bundles\*.bundle | ForEach-Object { Copy-Item $_.FullName (Join-Path $Work "bundles\$($_.Name)") }

Write-Host "== 2/4 verify SHA256SUMS"
$bad = 0
foreach ($line in Get-Content (Join-Path $Root "SHA256SUMS")) {
  if (-not $line.Trim()) { continue }
  $hash, $file = $line -split '\s+', 2
  $path = Join-Path $Work ($file -replace '/', '\')
  $h = (Get-FileHash -Algorithm SHA256 $path).Hash.ToLower()
  if ($h -ne $hash) { Write-Host "FAILED $file"; $bad++ } else { Write-Host "OK $file" }
}
if ($bad) { throw "Checksum failures: $bad - re-download those files" }

Write-Host "== 3/4 clone bundles"
foreach ($b in Get-ChildItem (Join-Path $Work "bundles\*.bundle")) {
  $name = $b.BaseName
  if ($name -eq "servo_mvp_github_full-history") { $name = "servo_mvp_github" }
  $dest = Join-Path $Out "repos\$name"
  if (Test-Path (Join-Path $dest ".git")) { Write-Host "skip $name"; continue }
  git clone -q $b.FullName $dest
  if ($LASTEXITCODE -ne 0) { throw "clone failed: $name" }
  Push-Location $dest
  foreach ($r in (git for-each-ref --format='%(refname:short)' refs/remotes/origin)) {
    if ($r -eq "origin" -or $r -eq "origin/HEAD") { continue }
    $l = $r.Substring(7)
    git show-ref -q --verify "refs/heads/$l"; if ($LASTEXITCODE -ne 0) { git branch -q --track $l $r 2>$null }
  }
  Pop-Location
  Write-Host "cloned $name"
}

Write-Host "== 4/4 unpack big repos (tar.exe ships with Windows 10+)"
foreach ($t in Get-ChildItem (Join-Path $Work "big\*.tar")) {
  tar -xf $t.FullName -C (Join-Path $Out "big")
  if ($LASTEXITCODE -ne 0) { throw "tar failed: $($t.Name)" }
  Write-Host "unpacked $($t.BaseName)"
}
foreach ($d in "docs", "extracts", "changelogs", "vscode") { Copy-Item -Recurse -Force (Join-Path $Root $d) $Out }
Copy-Item -Force (Join-Path $Root "D51_HANDOFF_COMPLETE.md") $Out
Remove-Item -Recurse -Force $Work
Write-Host "DONE -> $Out"
