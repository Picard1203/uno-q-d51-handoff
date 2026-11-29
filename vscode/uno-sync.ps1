<#
.SYNOPSIS
    Copies files from the local servo_mvp checkout to the UNO Q over adb,
    the same way Arduino App Lab writes files.

.DESCRIPTION
    App Lab's own file transfer (arduino-app-cli, pkg/board/remote/adb/adb_windows.go)
    is plain adb:
      - make a folder:  adb shell install -o arduino -g arduino -m 755 -d <dir>
      - create a file:  adb shell test -e <f> || install -o arduino -g arduino -m 0644 /dev/null <f>
      - write a file:   base64 data on stdin -> adb shell "base64 -d > <f>"
    This script adds -i (ignore garbage) to base64 -d because Windows PowerShell
    ends piped text with CRLF, and GNU base64 rejects the CR otherwise.
    Creating the file with `install -o arduino` first keeps the owner and mode
    right, which is what avoids the permission problems seen with SSHFS.

    The local folder (with git) stays the source of truth; the board is a copy.
    Nothing is ever deleted on the board.

.PARAMETER Path
    One file to copy (VS Code: ${file}). If omitted, -All must be given.

.PARAMETER All
    Copy every file under the included folders (see $Include).

.PARAMETER Root
    Local project root (VS Code: ${workspaceFolder}).

.PARAMETER RemoteRoot
    App folder on the board. Default: /home/arduino/ArduinoApps/servo_mvp

.PARAMETER Serial
    adb device serial, only needed when more than one device is connected.

.PARAMETER Restart
    After copying, restart the app (arduino-app-cli app restart user:servo_mvp).

.EXAMPLE
    .\uno-sync.ps1 -Root C:\work\servo_mvp -Path C:\work\servo_mvp\python\main.py

.PARAMETER Adb
    adb executable to use (default: 'adb' from PATH). Use the same adb.exe as
    App Lab, or the newest platform-tools with App Lab closed. See md §11.

.EXAMPLE
    .\uno-sync.ps1 -Root C:\work\servo_mvp -All -Restart
#>
[CmdletBinding()]
param(
    [string]$Path,
    [switch]$All,
    [Parameter(Mandatory = $true)][string]$Root,
    [string]$RemoteRoot = '/home/arduino/ArduinoApps/servo_mvp',
    [string]$Serial = '',
    [switch]$Restart,
    [string]$AppId = 'user:servo_mvp',
    [string]$Adb = 'adb'
)

$ErrorActionPreference = 'Stop'

# Folders and files that belong to the app on the board. Everything else
# (docs, tests, tools, .git, graphify-out, skills ...) stays on the PC.
$Include = @('app.yaml', 'python', 'sketch', 'libraries')
$ExcludeDirNames = @('.git', '__pycache__', '.pytest_cache', 'tests', 'node_modules', '.venv', 'build')

function Get-AdbArgs {
    <#
    .SYNOPSIS  Builds the adb argument prefix (adds -s <serial> when given).
    .OUTPUTS   [string[]]
    #>
    if ($Serial -ne '') { return @('-s', $Serial) }
    return @()
}

function ConvertTo-ShellQuoted {
    <#
    .SYNOPSIS  Quotes a path for the board's POSIX shell.
    .PARAMETER Text [string] Raw path.
    .OUTPUTS   [string] Single-quoted path, with embedded ' escaped.
    #>
    param([Parameter(Mandatory = $true)][string]$Text)
    return "'" + ($Text -replace "'", "'\''") + "'"
}

function Invoke-AdbShell {
    <#
    .SYNOPSIS  Runs one shell command on the board and fails on a non-zero exit.
    .PARAMETER Command [string] Command line for the board's shell.
    .OUTPUTS   [string] Command output.
    #>
    param([Parameter(Mandatory = $true)][string]$Command)
    $adbArgs = (Get-AdbArgs) + @('shell', $Command)
    $out = & $Adb @adbArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "adb shell failed ($LASTEXITCODE): $Command`n$out"
    }
    return $out
}

function Test-Included {
    <#
    .SYNOPSIS  Decides whether a project-relative path is part of the app.
    .PARAMETER Relative [string] Path relative to $Root, with / separators.
    .OUTPUTS   [bool]
    #>
    param([Parameter(Mandatory = $true)][string]$Relative)
    $parts = $Relative.Split('/')
    if ($Include -notcontains $parts[0]) { return $false }
    foreach ($p in $parts) {
        if ($ExcludeDirNames -contains $p) { return $false }
    }
    return $true
}

function Copy-OneFile {
    <#
    .SYNOPSIS  Copies one local file to the same relative path on the board.
    .PARAMETER Local [string] Absolute local file path.
    .OUTPUTS   [void]
    #>
    param([Parameter(Mandatory = $true)][string]$Local)

    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\', '/')
    $localFull = (Resolve-Path -LiteralPath $Local).Path
    if (-not $localFull.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "skip (outside project): $localFull"
        return
    }
    $relative = $localFull.Substring($rootFull.Length).TrimStart('\', '/') -replace '\\', '/'
    if (-not (Test-Included -Relative $relative)) {
        Write-Host "skip (not part of the app): $relative"
        return
    }

    $remoteFile = "$RemoteRoot/$relative"
    $remoteDir = $remoteFile.Substring(0, $remoteFile.LastIndexOf('/'))
    $qFile = ConvertTo-ShellQuoted -Text $remoteFile
    $qDir = ConvertTo-ShellQuoted -Text $remoteDir

    # Same three steps as App Lab (adb_windows.go): folder, empty file with owner/mode, content.
    Invoke-AdbShell -Command "install -o arduino -g arduino -m 755 -d $qDir" | Out-Null
    Invoke-AdbShell -Command "test -e $qFile || install -o arduino -g arduino -m 0644 /dev/null $qFile" | Out-Null

    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($localFull))
    $adbArgs = (Get-AdbArgs) + @('shell', "base64 -d -i > $qFile")
    $out = $b64 | & $Adb @adbArgs 2>&1
    if ($LASTEXITCODE -ne 0) { throw "write failed for $relative`n$out" }

    # Verify: compare sizes (cheap and catches truncated writes).
    $localSize = (Get-Item -LiteralPath $localFull).Length
    $remoteSize = (Invoke-AdbShell -Command "stat -c %s $qFile" | Out-String).Trim()
    if ("$localSize" -ne $remoteSize) {
        throw "size mismatch for $relative (local $localSize, board $remoteSize)"
    }
    Write-Host "ok  $relative  ($localSize bytes)"
}

function Test-AdbVersions {
    <#
    .SYNOPSIS  Warns when more than one adb build is in use on this PC.
    .DESCRIPTION
        Only one adb server (TCP 5037) runs at a time. If a client of another
        version connects, it kills the server and starts its own, which drops
        the other tool's connection ("adb server version (..) doesn't match
        this client (..); killing..."). App Lab ships its own old adb (r32.0.0).
    .OUTPUTS   [void]
    #>
    $mine = (Get-Command $Adb -ErrorAction SilentlyContinue).Source
    if (-not $mine) { throw "adb not found: '$Adb'. Pass -Adb <full path to adb.exe> or add platform-tools to PATH." }
    $ver = ((& $Adb version 2>&1 | Select-Object -First 2) -join ' ').Trim()
    Write-Host "adb: $mine  ($ver)"
    $running = @(Get-Process -Name adb -ErrorAction SilentlyContinue | ForEach-Object { $_.Path } | Where-Object { $_ } | Sort-Object -Unique)
    $others = @($running | Where-Object { $_ -ne $mine })
    if ($others.Count -gt 0) {
        Write-Warning ("Another adb is running: " + ($others -join ', ') + ". " +
            "Running this script will restart the adb server and drop that tool's connection (e.g. App Lab). " +
            "Close App Lab, or run this script with -Adb pointing at the same adb.exe.")
    }
}

# --- main ---------------------------------------------------------------------

Test-AdbVersions

$state = (& $Adb @(Get-AdbArgs) get-state 2>&1 | Out-String).Trim()
if ($state -ne 'device') {
    throw "No board in adb device state (adb get-state: '$state'). Check the USB-C cable and 'adb devices'."
}

if ($All) {
    $rootFull = (Resolve-Path -LiteralPath $Root).Path
    $count = 0
    foreach ($top in $Include) {
        $p = Join-Path $rootFull $top
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $files = if ((Get-Item -LiteralPath $p).PSIsContainer) {
            Get-ChildItem -LiteralPath $p -Recurse -File
        } else {
            Get-Item -LiteralPath $p
        }
        foreach ($f in $files) {
            Copy-OneFile -Local $f.FullName
            $count++
        }
    }
    Write-Host "done: $count file(s) checked"
} elseif ($Path) {
    Copy-OneFile -Local $Path
} else {
    throw 'Give -Path <file> or -All.'
}

if ($Restart) {
    Write-Host "restarting $AppId ..."
    Invoke-AdbShell -Command "arduino-app-cli app restart $AppId" | Write-Host
}
