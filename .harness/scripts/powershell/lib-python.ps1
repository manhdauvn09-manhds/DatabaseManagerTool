# Shared helper (dot-sourced): find a python that actually runs (B-127).
#
# `Get-Command python` returns the FIRST python on PATH. On Windows that can be
# %LOCALAPPDATA%\Microsoft\WindowsApps\python.exe -- the Microsoft Store "App
# execution alias" stub: it installs nothing, prints "Python was not found" and
# exits 9009. Windows Update can switch the alias back on, and every caller then
# failed although a real Python sat later on PATH (09-12: ship-bundle 1.8.37 and
# every hook that runs .harness/scripts/lib/*.py).
#
# Rule: prefer a candidate outside WindowsApps; fall back to a WindowsApps one only
# when nothing else exists (a Python installed FROM the Store lives there and works).
# No probe run: hooks call this on the hot path and a spawn per call costs more than
# the stub is likely. Returns a CommandInfo (.Source = full path) or $null.
# CONTRACT: never throws, never writes to stdout (hooks read stdout for JSON).
# PowerShell 5.1 compatible.

function Get-HarnessPython {
    param([string[]]$Names = @('python', 'python3'))
    $all = @()
    foreach ($n in $Names) {
        try { $all += @(Get-Command $n -All -CommandType Application -ErrorAction SilentlyContinue) } catch { }
    }
    foreach ($c in $all) {
        if ($c.Source -notmatch '[\\/]Microsoft[\\/]WindowsApps[\\/]') { return $c }
    }
    if ($all.Count -gt 0) { return $all[0] }
    return $null
}
