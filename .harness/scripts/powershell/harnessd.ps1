<#
.SYNOPSIS
  harnessd -- thin wrapper over .harness/scripts/lib/harnessd.py (C7 twin: bash/harnessd.sh).
.DESCRIPTION
  ensure | start | stop | status | bench [n] | serve   (see the Python module for the rest)
  Wired at SessionStart and UserPromptSubmit as `ensure`: starts the resident daemon that
  serves the PreToolUse / PostToolUse http hooks when it is not running. Prints nothing when
  the daemon is already healthy (UserPromptSubmit stdout becomes prompt context). Never fails
  the hook: any problem is one line in .harness/telemetry/hook-errors.log.
#>
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)

$Lib = Join-Path $PSScriptRoot "..\lib\harnessd.py"
if (-not (Test-Path -LiteralPath $Lib)) { exit 0 }
$py = $null
# Get-HarnessPython: a python that is not the Microsoft Store stub (B-127) -- with the
# stub first on PATH the daemon never started and every http hook failed open.
$HarnessPyLib = Join-Path $PSScriptRoot "lib-python.ps1"
if (Test-Path -LiteralPath $HarnessPyLib) { . $HarnessPyLib }
if (-not (Get-Command Get-HarnessPython -ErrorAction SilentlyContinue)) { function Get-HarnessPython { param([string[]]$Names = @('python', 'python3')) foreach ($n in $Names) { $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c) { return $c } }; return $null } }
$c = Get-HarnessPython @('python', 'python3', 'py')
if ($c) { $py = $c.Source }
if (-not $py) { exit 0 }
$prev = $ErrorActionPreference
$ErrorActionPreference = "Continue"
try {
    & $py $Lib @Rest
    $code = $LASTEXITCODE
} finally { $ErrorActionPreference = $prev }
if ($null -eq $code) { $code = 0 }
exit $code
