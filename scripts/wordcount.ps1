<#
.SYNOPSIS
  Print a word count of the report.

.DESCRIPTION
  Counts each chapter, the body (numbered chapters), unnumbered chapters such
  as the bibliography, and the appendices. Needs only pandoc, not LaTeX.
  For Windows PowerShell 5.1 and PowerShell 7. On macOS or Git Bash you can
  use wordcount.sh instead.

  What is counted is explained under the table and in report/wordcount.lua.

.PARAMETER Dir
  Report directory (default: markdown).

.PARAMETER Out
  Also write the table to this file (Markdown).

.EXAMPLE
  .\scripts\wordcount.ps1
#>
[CmdletBinding()]
param(
  [string] $Dir = "markdown",
  [string] $Out = ""
)

Set-StrictMode -Version 2.0

function Stop-WithError([string] $message) {
  Write-Host "error: $message" -ForegroundColor Red
  exit 1
}

if (-not (Get-Command pandoc -ErrorAction SilentlyContinue)) {
  Stop-WithError "pandoc not found. Install pandoc 3.x."
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

# Report directory: relative to the current folder, else to the repository.
if (-not (Test-Path $Dir -PathType Container) -and (Test-Path (Join-Path $repoRoot $Dir) -PathType Container)) {
  $Dir = Join-Path $repoRoot $Dir
}
if (-not (Test-Path $Dir -PathType Container)) {
  Stop-WithError "report directory not found: $Dir"
}
$reportDir = (Resolve-Path $Dir).Path
$writer = Join-Path (Join-Path $repoRoot "report") "wordcount.lua"

$files = @(Get-ChildItem -Path $reportDir -Filter "*.md" -File |
  Where-Object { $_.Name -match '^[0-9]' } |
  Sort-Object Name |
  ForEach-Object { $_.Name })
if ($files.Count -eq 0) {
  Stop-WithError "no numbered Markdown files in $reportDir"
}

$outArgs = @()
if ($Out) {
  $outDir = Split-Path -Parent $Out
  if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir | Out-Null
  }
  $outArgs = @("-o", [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Location).Path, $Out)))
}

Push-Location $reportDir
try {
  & pandoc -f markdown @files -t $writer @outArgs
  $code = $LASTEXITCODE
} finally {
  Pop-Location
}
if ($code -ne 0) { exit $code }
if ($Out) { Get-Content -Path $outArgs[1] -Encoding UTF8 }
