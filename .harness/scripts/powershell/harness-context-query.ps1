#!/usr/bin/env pwsh
<#
.SYNOPSIS
  H1 Context Harness — retrieve the most relevant context chunks for a query
  (RAG-lite / semantic cache). Thin wrapper over scripts/lib/harness_rag.py.
.DESCRIPTION
  An agent calls this to FIND relevant SRS/spec/doc/contract passages instead of
  re-reading whole files. BM25 by default; neural if HARNESS_EMBED_CMD is set.
.EXAMPLE
  harness-context-query.ps1 "how is the ingest key validated" -K 5
#>
param(
    [Parameter(Mandatory)][string]$Query,
    [int]$K = 5,
    [string]$HarnessRoot = ""
)
# Get-HarnessPython: a python that is not the Microsoft Store stub (B-127).
$HarnessPyLib = Join-Path $PSScriptRoot "lib-python.ps1"
if (Test-Path -LiteralPath $HarnessPyLib) { . $HarnessPyLib }
if (-not (Get-Command Get-HarnessPython -ErrorAction SilentlyContinue)) { function Get-HarnessPython { param([string[]]$Names = @('python', 'python3')) foreach ($n in $Names) { $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c) { return $c } }; return $null } }
if (-not $HarnessRoot) {
    $HarnessRoot = $env:HARNESS_ROOT
    if (-not $HarnessRoot) { $HarnessRoot = (Resolve-Path "$PSScriptRoot\..\..\..").Path }
}
$Lib = "$HarnessRoot\.harness\scripts\lib\harness_rag.py"
$py = Get-HarnessPython @('python3', 'python')
if (-not $py) { Write-Warning "[rag] python not found"; exit 0 }
if (-not (Test-Path $Lib)) { Write-Warning "[rag] core not found: $Lib"; exit 0 }
$env:HARNESS_ROOT = $HarnessRoot
& $py.Source $Lib query $Query --root $HarnessRoot --k $K
exit 0
