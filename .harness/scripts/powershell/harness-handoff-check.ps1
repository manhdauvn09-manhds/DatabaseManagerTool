#!/usr/bin/env pwsh
<#
.SYNOPSIS
  Stop hook (C15) -- remind once to update Handoff.md when this session changed files.
.DESCRIPTION
  Thin wrapper over .harness/scripts/lib/harness_handoff.py so PowerShell and bash
  decide identically (C7). Reads the Stop-hook JSON on stdin; prints
  {"decision":"block","reason":...} or nothing. Always exits 0 (fail-open, C14):
  a reminder that errors must never trap a session.
  Defense-in-depth, bypassable locally (C10).
#>
# Get-HarnessPython: a python that is not the Microsoft Store stub (B-127).
$HarnessPyLib = Join-Path $PSScriptRoot "lib-python.ps1"
if (Test-Path -LiteralPath $HarnessPyLib) { . $HarnessPyLib }
if (-not (Get-Command Get-HarnessPython -ErrorAction SilentlyContinue)) { function Get-HarnessPython { param([string[]]$Names = @('python', 'python3')) foreach ($n in $Names) { $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c) { return $c } }; return $null } }
try {
    $Root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $py = Get-HarnessPython
    if (-not $py) { exit 0 }
    $Lib = Join-Path $PSScriptRoot "..\lib\harness_handoff.py"
    if (-not (Test-Path $Lib)) { exit 0 }

    # Read stdin as raw UTF-8 bytes (the console codepage would mangle non-ASCII paths).
    $ms = New-Object System.IO.MemoryStream
    $in = [Console]::OpenStandardInput()
    $in.CopyTo($ms)
    $raw = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())

    $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $raw | & $py.Source $Lib $Root
} catch { }
exit 0
