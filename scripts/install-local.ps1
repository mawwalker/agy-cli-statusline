<#
.SYNOPSIS
    Stage a clean plugin directory and install `agy-cli-statusline` into Antigravity CLI on Windows.

.DESCRIPTION
    Windows PowerShell equivalent of scripts/install-local.sh.
    Copies only plugin runtime files (excluding .git/, test/, scripts/) into a temporary
    staging directory, adds a Windows CMD hook wrapper (hooks/status-line.cmd), runs
    `agy plugin validate`, and installs the plugin via `agy plugin install`.

    Note: `agy-cli-statusline` runs on Node.js 18+ (zero npm or Python/uv dependencies).

.PARAMETER ValidateOnly
    Stage the plugin and run `agy plugin validate` without installing it.

.EXAMPLE
    .\scripts\install-local.ps1

.EXAMPLE
    .\scripts\install-local.ps1 -ValidateOnly
#>
[CmdletBinding()]
param(
    [switch]$ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $ScriptDir '..')).Path

$AgyCmd = Get-Command -Name 'agy' -ErrorAction SilentlyContinue
if (-not $AgyCmd) {
    throw "Antigravity CLI ('agy') was not found on PATH. Please install Antigravity CLI first."
}

$NodeCmd = Get-Command -Name 'node' -ErrorAction SilentlyContinue
if (-not $NodeCmd) {
    Write-Warning "Node.js ('node') was not found on PATH. This plugin requires Node.js 18+ at runtime."
} else {
    $nodeVersionRaw = (& $NodeCmd.Source -v 2>$null | Select-Object -First 1)
    if ($nodeVersionRaw -match '^v(\d+)\.') {
        $nodeMajor = [int]$Matches[1]
        if ($nodeMajor -lt 18) {
            Write-Warning "Detected Node.js $nodeVersionRaw, but agy-cli-statusline requires Node.js 18+."
        }
    }
}

$StageBase = Join-Path ([System.IO.Path]::GetTempPath()) ("agy-cli-statusline-" + [System.Guid]::NewGuid().ToString('N'))
$Stage = Join-Path $StageBase 'agy-cli-statusline'

try {
    foreach ($subDir in @('hooks', 'dist', 'docs')) {
        New-Item -ItemType Directory -Path (Join-Path $Stage $subDir) -Force | Out-Null
    }

    $RootFiles = @(
        'plugin.json',
        'config.example.json',
        'README.md',
        'README.en.md',
        'LICENSE',
        'THIRD_PARTY_NOTICES.md',
        'SECURITY.md',
        'CHANGELOG.md'
    )

    foreach ($file in $RootFiles) {
        $src = Join-Path $RepoRoot $file
        if (Test-Path -LiteralPath $src -PathType Leaf) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $Stage $file)
        }
    }

    $ShHookSrc = Join-Path $RepoRoot 'hooks\status-line.sh'
    if (Test-Path -LiteralPath $ShHookSrc -PathType Leaf) {
        Copy-Item -LiteralPath $ShHookSrc -Destination (Join-Path $Stage 'hooks\status-line.sh')
    }

    $CmdHookSrc = Join-Path $RepoRoot 'hooks\status-line.cmd'
    $CmdHookDst = Join-Path $Stage 'hooks\status-line.cmd'
    if (Test-Path -LiteralPath $CmdHookSrc -PathType Leaf) {
        Copy-Item -LiteralPath $CmdHookSrc -Destination $CmdHookDst
    } else {
        $CmdHookContent = @(
            '@echo off',
            'setlocal',
            'set "SCRIPT_DIR=%~dp0"',
            'for %%I in ("%SCRIPT_DIR%..") do set "ROOT_DIR=%%~fI"',
            '',
            'set "NODE_EXE="',
            'for %%I in (node.exe) do set "NODE_EXE=%%~$PATH:I"',
            'if not defined NODE_EXE if exist "%ProgramFiles%\nodejs\node.exe" set "NODE_EXE=%ProgramFiles%\nodejs\node.exe"',
            'if not defined NODE_EXE if exist "%LOCALAPPDATA%\Programs\nodejs\node.exe" set "NODE_EXE=%LOCALAPPDATA%\Programs\nodejs\node.exe"',
            'if not defined NODE_EXE if defined VOLTA_HOME if exist "%VOLTA_HOME%\bin\node.exe" set "NODE_EXE=%VOLTA_HOME%\bin\node.exe"',
            'if not defined NODE_EXE if exist "%LOCALAPPDATA%\Volta\bin\node.exe" set "NODE_EXE=%LOCALAPPDATA%\Volta\bin\node.exe"',
            'if not defined NODE_EXE if defined NVM_SYMLINK if exist "%NVM_SYMLINK%\node.exe" set "NODE_EXE=%NVM_SYMLINK%\node.exe"',
            'if not defined NODE_EXE if exist "%APPDATA%\fnm\aliases\default\node.exe" set "NODE_EXE=%APPDATA%\fnm\aliases\default\node.exe"',
            'if not defined NODE_EXE if exist "%LOCALAPPDATA%\fnm\aliases\default\node.exe" set "NODE_EXE=%LOCALAPPDATA%\fnm\aliases\default\node.exe"',
            'if not defined NODE_EXE if exist "%USERPROFILE%\scoop\shims\node.exe" set "NODE_EXE=%USERPROFILE%\scoop\shims\node.exe"',
            '',
            'if not defined NODE_EXE (',
            '  echo agy-hud: node.exe not found on PATH or in a known Windows install directory 1>&2',
            '  exit /b 127',
            ')',
            '',
            '"%NODE_EXE%" "%ROOT_DIR%\dist\agy-hud.js" statusline',
            'exit /b %ERRORLEVEL%'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($CmdHookDst, $CmdHookContent + "`r`n", (New-Object System.Text.ASCIIEncoding))
    }

    $HudSrc = Join-Path $RepoRoot 'dist\agy-hud.js'
    if (-not (Test-Path -LiteralPath $HudSrc -PathType Leaf)) {
        throw "Required file not found: $HudSrc"
    }
    Copy-Item -LiteralPath $HudSrc -Destination (Join-Path $Stage 'dist\agy-hud.js')

    $PreviewSrc = Join-Path $RepoRoot 'docs\hud-preview.png'
    if (Test-Path -LiteralPath $PreviewSrc -PathType Leaf) {
        Copy-Item -LiteralPath $PreviewSrc -Destination (Join-Path $Stage 'docs\hud-preview.png')
    }

    & $AgyCmd.Source plugin validate $Stage
    if ($LASTEXITCODE -ne 0) {
        throw "agy plugin validate failed with exit code $LASTEXITCODE."
    }

    if ($ValidateOnly) {
        Write-Host ""
        Write-Host "Validation succeeded for staged plugin 'agy-cli-statusline' (ValidateOnly mode; skipped install)."
        return
    }

    & $AgyCmd.Source plugin install $Stage
    if ($LASTEXITCODE -ne 0) {
        throw "agy plugin install failed with exit code $LASTEXITCODE."
    }

    $PluginDir = Join-Path $HOME '.gemini\config\plugins\agy-cli-statusline'
    $CmdHookInstalled = Join-Path $PluginDir 'hooks\status-line.cmd'
    $HudInstalled = Join-Path $PluginDir 'dist\agy-hud.js'
    $UserConfigDir = Join-Path $HOME '.config\agy-cli-statusline'
    $UserConfigPath = Join-Path $UserConfigDir 'config.json'

    $StatuslineArg = if ($CmdHookInstalled -match '\s') { "`"$CmdHookInstalled`"" } else { $CmdHookInstalled }

    Write-Host ""
    Write-Host "Installed plugin 'agy-cli-statusline'."
    Write-Host "To activate it in Antigravity CLI, run inside 'agy':"
    Write-Host ""
    Write-Host "  /statusline $StatuslineArg"
    Write-Host ""
    Write-Host "Alternative (invoke Node directly):"
    Write-Host "  /statusline node `"$HudInstalled`" statusline"
    Write-Host ""
    Write-Host "Optional: copy config.example.json to customize options:"
    Write-Host "  New-Item -ItemType Directory -Force -Path `"$UserConfigDir`" | Out-Null"
    Write-Host "  Copy-Item .\config.example.json `"$UserConfigPath`""
}
finally {
    if (Test-Path -LiteralPath $StageBase) {
        Remove-Item -LiteralPath $StageBase -Recurse -Force -ErrorAction SilentlyContinue
    }
}
