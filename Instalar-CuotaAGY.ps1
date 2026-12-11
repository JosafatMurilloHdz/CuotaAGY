<#
.SYNOPSIS
    Instalador todo-en-uno de CuotaAGY v4 (Statusline + Panel vivo TrueColor para Antigravity CLI).

.DESCRIPTION
    Archivo único auto-contenido: extrae todos los scripts y módulos de CuotaAGY en
    %USERPROFILE%\.gemini\antigravity-cli, configura el statusLine en settings.json,
    agrega las funciones automáticas (agy, agy-panel, agy-skin, agy-sl) a tu perfil
    de PowerShell y registra el atajo Ctrl+Alt+P en Windows Terminal.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:USERPROFILE '.gemini\antigravity-cli'),
    [switch]$NoProfile,
    [switch]$NoTerminalShortcut,
    [switch]$NoHotkeyDaemon,
    [switch]$UpdateMode,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$markerStart = '# >>> CuotaAGY START >>>'
$markerEnd   = '# <<< CuotaAGY END <<<'

function Write-Step([string]$Msg) { Write-Host "[CuotaAGY] $Msg" -ForegroundColor Cyan }
function Write-Ok([string]$Msg)   { Write-Host "  [OK] $Msg" -ForegroundColor Green }
function Write-Warn([string]$Msg) { Write-Host "  [!]  $Msg" -ForegroundColor Yellow }

function Get-ProfileTargets {
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $targets = New-Object System.Collections.Generic.List[string]
    if ($PROFILE -and -not [string]::IsNullOrWhiteSpace($PROFILE)) {
        $targets.Add($PROFILE)
    }
    $ps5 = Join-Path $docs 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'
    if (-not $targets.Contains($ps5)) { $targets.Add($ps5) }
    $ps7Dir = Join-Path $docs 'PowerShell'
    $ps7 = Join-Path $ps7Dir 'Microsoft.PowerShell_profile.ps1'
    if ((Test-Path $ps7Dir) -or (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        if (-not $targets.Contains($ps7)) { $targets.Add($ps7) }
    }
    return $targets
}

function Get-WindowsTerminalSettingsPaths {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json')
    )
    return @($candidates | Where-Object { Test-Path $_ })
}

function Remove-ProfileBlock([string]$ProfilePath) {
    if (-not (Test-Path $ProfilePath)) { return $false }
    $raw = [System.IO.File]::ReadAllText($ProfilePath, $utf8NoBom)
    if ($raw -notmatch [regex]::Escape($markerStart)) { return $false }
    $pattern = '(?s)\r?\n?' + [regex]::Escape($markerStart) + '.*?' + [regex]::Escape($markerEnd) + '\r?\n?'
    $updated = [regex]::Replace($raw, $pattern, "`r`n").Trim()
    if ($updated.Length -gt 0) { $updated += "`r`n" }
    [System.IO.File]::WriteAllText($ProfilePath, $updated, $utf8NoBom)
    return $true
}

function Update-ProfileBlock([string]$ProfilePath, [string]$PanelPath) {
    $dir = Split-Path -Parent $ProfilePath
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $escapedPanel = $PanelPath.Replace("'", "''")
    $escapedUpdater = (Join-Path (Split-Path -Parent $PanelPath) "updater.js").Replace("'", "''")
    $block = @"
$markerStart
# CuotaAGY — Integración automática con Antigravity CLI (agy) en Windows Terminal
`$script:CuotaAgyPanel = '$escapedPanel'
`$script:CuotaAgyUpdater = '$escapedUpdater'

function script:Resolve-AgyExecutable {
    `$localBin = Join-Path `$env:LOCALAPPDATA 'agy\bin\agy.exe'
    if (Test-Path `$localBin) { return `$localBin }
    `$cmd = Get-Command agy -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (`$cmd) { return `$cmd.Source }
    return `$localBin
}

function script:Resolve-OrcaExecutable {
    if (`$env:ORCA_CLI_COMMAND) { return `$env:ORCA_CLI_COMMAND }
    `$orcaCmd = Get-Command orca -ErrorAction SilentlyContinue | Select-Object -First 1
    if (`$orcaCmd) { return `$orcaCmd.Source }
    return `$null
}

function script:Ask-CuotaAgyFallback([string]`$TerminalName) {
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
        `$answer = [System.Windows.Forms.MessageBox]::Show("No se pudo confirmar el split de la terminal ¿Abrir CuotaAGY en una ventana independiente?", "CuotaAGY", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        return `$answer -eq [System.Windows.Forms.DialogResult]::Yes
    } catch {
        return `$false
    }
}

function script:Open-CuotaAgyDedicated([string[]]`$PanelArgs) {
    `$nodeCmd = Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1
    `$nodeExe = if (`$nodeCmd) { `$nodeCmd.Source } else { 'node' }
    `$quotedArgs = (`$PanelArgs | ForEach-Object { if (`$_ -match '\s') { '"' + `$_ + '"' } else { `$_ } }) -join ' '
    try {
        Start-Process -FilePath `$nodeExe -ArgumentList `$quotedArgs -WindowStyle Normal -ErrorAction Stop | Out-Null
        return `$true
    } catch {
        return `$false
    }
}

function script:Wait-CuotaAgyPanelAlive([string]`$SessionId, [int]`$TimeoutMs = 5000) {
    if (-not `$SessionId) { return `$false }
    `$alive = Join-Path (Join-Path `$env:USERPROFILE '.gemini\antigravity-cli\sessions') "alive-$SessionId.json"
    `$until = (Get-Date).AddMilliseconds(`$TimeoutMs)
    while ((Get-Date) -lt `$until) {
        if (Test-Path `$alive) {
            try {
                `$j = Get-Content -Raw -Encoding UTF8 `$alive | ConvertFrom-Json
                if (`$j.session -eq `$SessionId) { return `$true }
            } catch {}
        }
        Start-Sleep -Milliseconds 100
    }
    return `$false
}

function script:Configure-CuotaAgyWarpKeybinding {
    `$configDir = Join-Path `$env:LOCALAPPDATA 'warp\Warp\config'
    if (-not (Test-Path `$configDir)) { New-Item -ItemType Directory -Path `$configDir -Force | Out-Null }
    `$keyPath = Join-Path `$configDir 'keybindings.yaml'
    `$raw = if (Test-Path `$keyPath) { [System.IO.File]::ReadAllText(`$keyPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) } else { '' }
    `$bak = "$keyPath.cuotaagy.bak"
    if (`$raw -and -not (Test-Path `$bak)) { [System.IO.File]::WriteAllText(`$bak, `$raw, (New-Object System.Text.UTF8Encoding(`$false))) }
    `$lines = @(`$raw -split "`r?`n" | Where-Object { $_ -notmatch 'pane_group:add_horizontal' })
    `$raw = `$lines -join "`r`n"
    `$raw = `$raw.TrimEnd()
    if (`$raw) { `$raw += "`r`n" }
    `$raw += 'pane_group:add_horizontal: ctrl-alt-shift-right' + "`r`n"
    [System.IO.File]::WriteAllText(`$keyPath, `$raw, (New-Object System.Text.UTF8Encoding(`$false)))
    return `$keyPath
}

function script:Send-CuotaAgyWarpSplit([string]`$Command) {
    try {
        Configure-CuotaAgyWarpKeybinding | Out-Null
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        [System.Windows.Forms.SendKeys]::SendWait('^+%{RIGHT}')
        Start-Sleep -Milliseconds 350
        `$escaped = `$Command
        `$escaped = `$escaped.Replace('~', '{~}').Replace('{', '{{').Replace('}', '}}').Replace('+', '{+}').Replace('^', '{^}').Replace('%', '{%}').Replace('(', '{(}').Replace(')', '{)}')
        [System.Windows.Forms.SendKeys]::SendWait(`$escaped + '~')
        return `$true
    } catch {
        return `$false
    }
}

function script:Open-CuotaAgyPanel {
    param(
        [string]`$SessionId = '',
        [int]`$ParentPid = 0,
        [string]`$LockFile = ''
    )
    if (-not (Test-Path `$script:CuotaAgyPanel)) { return `$false }

    `$isOrca = [bool](`$env:ORCA_TERMINAL_HANDLE -or `$env:ORCA_CLI_COMMAND -or `$env:ORCA_WORKTREE -or `$env:ORCA_WORKSPACE -or (`$env:TERM_PROGRAM -eq 'orca'))
    `$isWarp = [bool](`$env:WARP_IS_LOCAL_SHELL_SESSION -or (`$env:TERM_PROGRAM -eq 'WarpTerminal'))
    `$isOtherEmbedded = [bool](`$isWarp -or `$env:ZED_TERM -or `$env:ZED_ENVIRONMENT -or `$env:VSCODE_PID -or `$env:VSCODE_IPC_HOOK_CLI -or `$env:CURSOR_TRACE_ID -or `$env:WINDSURF_IPC_HOOK_CLI -or (`$env:TERM_PROGRAM -in @('zed', 'vscode', 'cursor', 'windsurf', 'wezterm', 'tabby', 'hyper')))

    `$panelArgs = @(`$script:CuotaAgyPanel, '--full', '--single')
    if (`$SessionId) { `$panelArgs += @('--session-id', `$SessionId) }
    if (`$ParentPid -gt 0) { `$panelArgs += @('--parent-pid', "`$ParentPid") }
    if (`$LockFile) { `$panelArgs += @('--session-file', `$LockFile) }

    `$wtCmd = Get-Command wt.exe -ErrorAction SilentlyContinue
    # WT_SESSION puede faltar en el modo de terminal por defecto de Windows 11.
    # Si wt.exe existe y no estamos en un host embebido, adjuntar el split a la ventana actual.
    if (`$wtCmd -and (-not `$isOrca) -and (-not `$isOtherEmbedded)) {
        `$wtArgs = @('-w', '0', 'split-pane', '-V', '-s', '0.42', '--title', 'CuotaAGY', 'node') + `$panelArgs + @(';', 'move-focus', 'left')
        & `$wtCmd.Source @wtArgs 2>`$null | Out-Null
        return `$true
    }

    if (`$isWarp) {
        `$panelSq = `$script:CuotaAgyPanel.Replace("'", "''")
        `$cmdParts = @("node '`$panelSq' --full --single")
        if (`$SessionId) { `$cmdParts += "--session-id '`$SessionId'" }
        if (`$ParentPid -gt 0) { `$cmdParts += "--parent-pid `$ParentPid" }
        if (`$LockFile) {
            `$lockSq = `$LockFile.Replace("'", "''")
            `$cmdParts += "--session-file '`$lockSq'"
        }
        `$sent = Send-CuotaAgyWarpSplit -Command (`$cmdParts -join ' ')
        `$confirmed = if (`$SessionId) { Wait-CuotaAgyPanelAlive -SessionId `$SessionId -TimeoutMs 5000 } else { `$sent }
        if (`$sent -and `$confirmed) { return `$true }
        if (Ask-CuotaAgyFallback 'Warp') { return Open-CuotaAgyDedicated `$panelArgs }
        return `$false
    }

    `$orcaExe = if (`$isOrca -and `$env:ORCA_TERMINAL_HANDLE) { Resolve-OrcaExecutable } else { `$null }
    if (`$orcaExe) {
        `$panelSq = `$script:CuotaAgyPanel.Replace("'", "''")
        `$cmdParts = @("node '`$panelSq' --full --single")
        if (`$SessionId) { `$cmdParts += "--session-id '`$SessionId'" }
        if (`$ParentPid -gt 0) { `$cmdParts += "--parent-pid `$ParentPid" }
        if (`$LockFile) {
            `$lockSq = `$LockFile.Replace("'", "''")
            `$cmdParts += "--session-file '`$lockSq'"
        }
        `$panelCmd = (`$cmdParts -join ' ') + '; exit'
        `$splitJson = (& `$orcaExe terminal split --terminal `$env:ORCA_TERMINAL_HANDLE --direction vertical --command `$panelCmd --json 2>`$null) -join "``n"
        `$splitOk = `$LASTEXITCODE -eq 0
        try {
            `$splitObj = `$splitJson | ConvertFrom-Json
            `$splitHandle = `$null
            if (`$splitObj.result.handle) { `$splitHandle = `$splitObj.result.handle }
            elseif (`$splitObj.result.terminal.handle) { `$splitHandle = `$splitObj.result.terminal.handle }
            if (`$splitOk -and `$splitHandle) {
                & `$orcaExe terminal set-pane-title --terminal `$splitHandle --title "CuotaAGY" --json 2>`$null | Out-Null
                & `$orcaExe terminal switch --terminal `$env:ORCA_TERMINAL_HANDLE --json 2>`$null | Out-Null
                if (-not `$SessionId -or (Wait-CuotaAgyPanelAlive -SessionId `$SessionId -TimeoutMs 5000)) { return `$true }
            }
        } catch {}
        if (Ask-CuotaAgyFallback 'Orca') { return Open-CuotaAgyDedicated `$panelArgs }
        return `$false
    }

    # Warp, Zed, VS Code u otras terminales sin CLI de split: abrir panel grande en ventana dedicada
    `$nodeCmd = Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1
    `$nodeExe = if (`$nodeCmd) { `$nodeCmd.Source } else { 'node' }
    `$quotedArgs = (`$panelArgs | ForEach-Object { if (`$_ -match '\s') { '"' + `$_ + '"' } else { `$_ } }) -join ' '
    if (`$wtCmd) {
        Start-Process -FilePath `$wtCmd.Source -ArgumentList "-w new --title ``"CuotaAGY``" ``"`$nodeExe``" `$quotedArgs" -ErrorAction SilentlyContinue | Out-Null
    } else {
        Start-Process -FilePath `$nodeExe -ArgumentList `$quotedArgs -ErrorAction SilentlyContinue | Out-Null
    }
    return `$true
}

function agy {
    `$agyExe = Resolve-AgyExecutable
    `$passArgs = @()
    `$noPanel = `$false
    foreach (`$a in `$args) {
        if (`$a -eq '--no-panel') { `$noPanel = `$true }
        else { `$passArgs += `$a }
    }

    `$nonInteractiveSubs = @('acp', 'agent', 'agents', 'changelog', 'conversations', 'help', 'install', 'mcp', 'mic-serve', 'models', 'plugin', 'plugins', 'remote-control', 'update', 'usage', 'version')
    `$isNonInteractive = (`$passArgs.Count -gt 0) -and (`$nonInteractiveSubs -contains `$passArgs[0])
    if (-not `$isNonInteractive) {
        foreach (`$a in `$passArgs) {
            if (`$a -in @('--version', '-v', '--help', '-h', '-p', '--print', '--prompt') -or `$a -like '--print=*' -or `$a -like '--prompt=*') {
                `$isNonInteractive = `$true
                break
            }
        }
    }

    if (`$isNonInteractive) {
        & `$agyExe @passArgs
        return
    }

    if (Test-Path `$script:CuotaAgyUpdater) {
        try {
            `$nodeCmd = Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1
            `$nodeExe = if (`$nodeCmd) { `$nodeCmd.Source } else { "node" }
            `$updaterSq = `$script:CuotaAgyUpdater.Replace("'", "''")
            Start-Process -FilePath `$nodeExe -ArgumentList @("`"$updaterSq`"", "check", "--quiet") -WindowStyle Hidden -ErrorAction SilentlyContinue | Out-Null
        } catch {}
    }

    `$sessionId = "s-`$PID-" + [guid]::NewGuid().ToString('N').Substring(0, 8)
    `$prevSession = `$env:CUOTAAGY_SESSION
    `$env:CUOTAAGY_SESSION = `$sessionId

    `$lockFile = `$null
    `$sessionsDir = Join-Path `$env:USERPROFILE '.gemini\antigravity-cli\sessions'

    try {
        if ((-not `$noPanel) -and (Test-Path `$script:CuotaAgyPanel)) {
            `$lockFile = Join-Path `$env:TEMP "cuotaagy-`$sessionId.lock"
            New-Item -ItemType File -Path `$lockFile -Force | Out-Null
            Open-CuotaAgyPanel -SessionId `$sessionId -ParentPid `$PID -LockFile `$lockFile | Out-Null
        }

        & `$agyExe @passArgs
    } finally {
        if (`$null -eq `$prevSession) {
            Remove-Item Env:CUOTAAGY_SESSION -ErrorAction SilentlyContinue
        } else {
            `$env:CUOTAAGY_SESSION = `$prevSession
        }
        if (`$lockFile) {
            Remove-Item `$lockFile -Force -ErrorAction SilentlyContinue
        }
        Remove-Item (Join-Path `$sessionsDir "cache-`$sessionId.json") -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path `$sessionsDir "alive-`$sessionId.json") -Force -ErrorAction SilentlyContinue
    }
}

function agy-panel {
    node `$script:CuotaAgyPanel --full @args
}

function cuotaagy {
    param([Parameter(Position=0)][ValidateSet("check","update","version")] [string]`$Command = "check")
    node `$script:CuotaAgyUpdater `$Command @args
}

function agy-update {
    node `$script:CuotaAgyUpdater update @args
}

function agy-skin {
    param([Parameter(Mandatory = `$true)][ValidateSet('classic', 'dark', 'gemini', 'cat')][string]`$Skin)
    node `$script:CuotaAgyPanel --set-skin `$Skin
}

function agy-sl {
    param([Parameter(Mandatory = `$true)][ValidateSet('box', 'minimal')][string]`$Mode)
    node `$script:CuotaAgyPanel --set-sl `$Mode
}

# Atajo Ctrl+Alt+P en PowerShell (PSReadLine) para Orca, Warp, Zed, VS Code y cualquier terminal
if (Get-Command Set-PSReadLineKeyHandler -ErrorAction SilentlyContinue) {
    try {
        Set-PSReadLineKeyHandler -Chord 'Ctrl+Alt+p' -BriefDescription 'CuotaAGY: Abrir panel vivo' -ScriptBlock {
            Open-CuotaAgyPanel | Out-Null
            [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
        }
    } catch {}
}
$markerEnd
"@

    $existing = ''
    if (Test-Path $ProfilePath) {
        $existing = [System.IO.File]::ReadAllText($ProfilePath, $utf8NoBom)
    }
    $pattern = '(?s)' + [regex]::Escape($markerStart) + '.*?' + [regex]::Escape($markerEnd)
    if ($existing -match [regex]::Escape($markerStart)) {
        $final = [regex]::Replace($existing, $pattern, $block.Replace('$', '$$'))
    } elseif ($existing.Trim().Length -gt 0) {
        $final = $existing.TrimEnd() + "`r`n`r`n" + $block + "`r`n"
    } else {
        $final = $block + "`r`n"
    }
    [System.IO.File]::WriteAllText($ProfilePath, $final, $utf8NoBom)
}

function Configure-WindowsTerminal([string]$PanelPath, [bool]$RemoveOnly) {
    $wtPaths = Get-WindowsTerminalSettingsPaths
    if ($wtPaths.Count -eq 0) {
        if (-not $RemoveOnly) { Write-Warn 'Windows Terminal no detectado (se omite el atajo Ctrl+Alt+P).' }
        return
    }
    $actionId = 'User.CuotaAGY.OpenPanel'
    foreach ($wtPath in $wtPaths) {
        try {
            $raw = [System.IO.File]::ReadAllText($wtPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
            $jsStrip = 'const fs=require(String.fromCharCode(102,115)),Q=String.fromCharCode(34),B=String.fromCharCode(92),NL=String.fromCharCode(10);const s=fs.readFileSync(process.argv[1],String.fromCharCode(117,116,102,56)).replace(/^\uFEFF/,String());let o=String(),q=false,e=false,i=0;while(i<s.length){const c=s[i],n=s[i+1];if(q){o+=c;if(e)e=false;else if(c===B)e=true;else if(c===Q)q=false;i++;continue}if(c===Q){q=true;o+=c;i++;continue}if(c===String.fromCharCode(47)&&n===String.fromCharCode(47)){while(i<s.length&&s[i]!==NL)i++;continue}if(c===String.fromCharCode(47)&&n===String.fromCharCode(42)){i+=2;while(i<s.length&&!(s[i]===String.fromCharCode(42)&&s[i+1]===String.fromCharCode(47)))i++;i+=2;continue}o+=c;i++}o=o.replace(/,\s*([}\]])/g,String.fromCharCode(36,49));JSON.parse(o);process.stdout.write(o);'
            $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            $cleanJson = (& node -e $jsStrip $wtPath 2>$null) -join "`n"
            $nodeRc = $LASTEXITCODE
            $ErrorActionPreference = $prevEap
            if ($nodeRc -eq 0 -and -not [string]::IsNullOrWhiteSpace($cleanJson)) {
                $json = $cleanJson | ConvertFrom-Json
            } else {
                $json = $raw | ConvertFrom-Json
            }
            if (-not $json) { continue }

            $bak = "$wtPath.cuotaagy.bak"
            if (-not (Test-Path $bak)) {
                [System.IO.File]::WriteAllText($bak, $raw, $utf8NoBom)
            }

            $actions = @()
            if ($json.PSObject.Properties['actions'] -and $json.actions) {
                $actions = @($json.actions | Where-Object { $_.id -ne $actionId })
            }
            $keybindings = @()
            $hasKeybindingsProp = [bool]$json.PSObject.Properties['keybindings']
            if ($hasKeybindingsProp -and $json.keybindings) {
                $keybindings = @($json.keybindings | Where-Object { $_.id -ne $actionId })
            }

            if (-not $RemoveOnly) {
                $cmdLine = 'node "' + $PanelPath + '" --full --single'
                $newAction = [ordered]@{
                    id      = $actionId
                    name    = 'CuotaAGY: Abrir panel vivo'
                    command = [ordered]@{
                        action      = 'splitPane'
                        split       = 'vertical'
                        size        = 0.42
                        tabTitle    = 'CuotaAGY'
                        commandline = $cmdLine
                    }
                }
                if (-not $hasKeybindingsProp) {
                    $newAction['keys'] = 'ctrl+alt+p'
                }
                $actions += [pscustomobject]$newAction

                if ($hasKeybindingsProp) {
                    $keybindings += [pscustomobject]([ordered]@{
                        id   = $actionId
                        keys = 'ctrl+alt+p'
                    })
                }
            }

            if ($json.PSObject.Properties['actions']) {
                $json.actions = $actions
            } elseif (-not $RemoveOnly) {
                $json | Add-Member -NotePropertyName 'actions' -NotePropertyValue $actions
            }

            if ($hasKeybindingsProp) {
                $json.keybindings = $keybindings
            }

            $outJson = $json | ConvertTo-Json -Depth 12
            [System.IO.File]::WriteAllText($wtPath, $outJson + "`r`n", $utf8NoBom)
            if ($RemoveOnly) {
                Write-Ok "Atajo Ctrl+Alt+P removido de Windows Terminal ($wtPath)"
            } else {
                Write-Ok "Atajo Ctrl+Alt+P configurado en Windows Terminal"
            }
        } catch {
            Write-Warn "No se pudo actualizar Windows Terminal ($wtPath): $($_.Exception.Message)"
        }
    }
}

function ConvertTo-JsonArray([object[]]$Items) {
    if (-not $Items -or $Items.Count -eq 0) { return "[]" }
    if ($Items.Count -eq 1) {
        return "[
" + ($Items[0] | ConvertTo-Json -Depth 12) + "
]"
    }
    return ($Items | ConvertTo-Json -Depth 12)
}

function Read-JsoncFile([string]$FilePath) {
    $raw = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    $jsStrip = 'const fs=require(String.fromCharCode(102,115)),Q=String.fromCharCode(34),B=String.fromCharCode(92),NL=String.fromCharCode(10);const s=fs.readFileSync(process.argv[1],String.fromCharCode(117,116,102,56)).replace(/^\uFEFF/,String());let o=String(),q=false,e=false,i=0;while(i<s.length){const c=s[i],n=s[i+1];if(q){o+=c;if(e)e=false;else if(c===B)e=true;else if(c===Q)q=false;i++;continue}if(c===Q){q=true;o+=c;i++;continue}if(c===String.fromCharCode(47)&&n===String.fromCharCode(47)){while(i<s.length&&s[i]!==NL)i++;continue}if(c===String.fromCharCode(47)&&n===String.fromCharCode(42)){i+=2;while(i<s.length&&!(s[i]===String.fromCharCode(42)&&s[i+1]===String.fromCharCode(47)))i++;i+=2;continue}o+=c;i++}o=o.replace(/,\s*([}\]])/g,String.fromCharCode(36,49));JSON.parse(o);process.stdout.write(o);'
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $cleanJson = (& node -e $jsStrip $FilePath 2>$null) -join "`n"
    $nodeRc = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($nodeRc -eq 0 -and -not [string]::IsNullOrWhiteSpace($cleanJson)) {
        return ($cleanJson | ConvertFrom-Json)
    }
    return ($raw | ConvertFrom-Json)
}

function Configure-VsCodeFamilyShortcuts([string]$PanelPath, [bool]$RemoveOnly) {
    $editors = @(
        @{ Name = 'VS Code';          Dir = (Join-Path $env:APPDATA 'Code\User') },
        @{ Name = 'VS Code Insiders'; Dir = (Join-Path $env:APPDATA 'Code - Insiders\User') },
        @{ Name = 'Cursor';           Dir = (Join-Path $env:APPDATA 'Cursor\User') },
        @{ Name = 'Windsurf';         Dir = (Join-Path $env:APPDATA 'Windsurf\User') }
    )
    $panelFwd = $PanelPath.Replace("\", "/")
    foreach ($ed in $editors) {
        if (-not (Test-Path $ed.Dir)) { continue }
        $kbPath = Join-Path $ed.Dir 'keybindings.json'
        if ($RemoveOnly -and -not (Test-Path $kbPath)) { continue }
        try {
            $list = @()
            if (Test-Path $kbPath) {
                $raw = [System.IO.File]::ReadAllText($kbPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
                $bak = "$kbPath.cuotaagy.bak"
                if (-not (Test-Path $bak)) { [System.IO.File]::WriteAllText($bak, $raw, $utf8NoBom) }
                $parsed = Read-JsoncFile $kbPath
                if ($null -ne $parsed) { $list = @($parsed) }
            }
            $filtered = @($list | Where-Object {
                $isOurs = ($_.key -eq 'ctrl+alt+p') -and ($_.command -eq 'runCommands') -and (($_.args | ConvertTo-Json -Depth 6 -Compress) -match 'panel\.js')
                -not $isOurs
            })
            if (-not $RemoveOnly) {
                $entry = [pscustomobject]([ordered]@{
                    key     = 'ctrl+alt+p'
                    command = 'runCommands'
                    args    = [ordered]@{
                        commands = @(
                            'workbench.action.terminal.split',
                            [ordered]@{
                                command = 'workbench.action.terminal.sendSequence'
                                args    = [ordered]@{
                                    text = "node `"$panelFwd`" --full --single`r"
                                }
                            }
                        )
                    }
                    when    = 'terminalFocus'
                })
                $filtered += $entry
            }
            $outJson = ConvertTo-JsonArray $filtered
            [System.IO.File]::WriteAllText($kbPath, $outJson + "`r`n", $utf8NoBom)
            if ($RemoveOnly) {
                Write-Ok "Atajo Ctrl+Alt+P removido de $($ed.Name)"
            } else {
                Write-Ok "Atajo Ctrl+Alt+P configurado en $($ed.Name)"
            }
        } catch {
            Write-Warn "No se pudo actualizar $($ed.Name) ($kbPath): $($_.Exception.Message)"
        }
    }
}

function Configure-ZedShortcuts([string]$PanelPath, [bool]$RemoveOnly) {
    $zedDirs = @(
        (Join-Path $env:APPDATA 'Zed'),
        (Join-Path $env:USERPROFILE '.config\zed')
    ) | Where-Object { Test-Path $_ } | Select-Object -Unique
    if (-not $zedDirs) { return }
    $panelFwd = $PanelPath.Replace("\", "/")
    $taskLabel = 'CuotaAGY: Abrir panel vivo'
    foreach ($zDir in $zedDirs) {
        $tasksPath = Join-Path $zDir 'tasks.json'
        $keymapPath = Join-Path $zDir 'keymap.json'
        try {
            # 1. tasks.json
            if (-not $RemoveOnly -or (Test-Path $tasksPath)) {
                $tasks = @()
                if (Test-Path $tasksPath) {
                    $rawT = [System.IO.File]::ReadAllText($tasksPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
                    $bakT = "$tasksPath.cuotaagy.bak"
                    if (-not (Test-Path $bakT)) { [System.IO.File]::WriteAllText($bakT, $rawT, $utf8NoBom) }
                    $parsedT = Read-JsoncFile $tasksPath
                    if ($null -ne $parsedT) { $tasks = @($parsedT) }
                }
                $tasks = @($tasks | Where-Object { $_.label -ne $taskLabel })
                if (-not $RemoveOnly) {
                    $tasks += [pscustomobject]([ordered]@{
                        label                 = $taskLabel
                        command               = 'node'
                        args                  = @($panelFwd, '--full', '--single')
                        use_new_terminal      = $true
                        allow_concurrent_runs = $true
                        reveal                = 'always'
                        hide                  = 'on_success'
                    })
                }
                [System.IO.File]::WriteAllText($tasksPath, (ConvertTo-JsonArray $tasks) + "`r`n", $utf8NoBom)
            }
            # 2. keymap.json
            if (-not $RemoveOnly -or (Test-Path $keymapPath)) {
                $km = @()
                if (Test-Path $keymapPath) {
                    $rawK = [System.IO.File]::ReadAllText($keymapPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
                    $bakK = "$keymapPath.cuotaagy.bak"
                    if (-not (Test-Path $bakK)) { [System.IO.File]::WriteAllText($bakK, $rawK, $utf8NoBom) }
                    $parsedK = Read-JsoncFile $keymapPath
                    if ($null -ne $parsedK) { $km = @($parsedK) }
                }
                $km = @($km | Where-Object {
                    $bJson = if ($_.bindings) { $_.bindings | ConvertTo-Json -Depth 6 -Compress } else { '' }
                    -not ($bJson -match [regex]::Escape($taskLabel))
                })
                if (-not $RemoveOnly) {
                    $km += [pscustomobject]([ordered]@{
                        context  = 'Terminal || Workspace'
                        bindings = [ordered]@{
                            'ctrl-alt-p' = @('task::Spawn', [ordered]@{ task_name = $taskLabel })
                        }
                    })
                }
                [System.IO.File]::WriteAllText($keymapPath, (ConvertTo-JsonArray $km) + "`r`n", $utf8NoBom)
            }
            if ($RemoveOnly) {
                Write-Ok "Atajo Ctrl+Alt+P removido de Zed ($zDir)"
            } else {
                Write-Ok "Atajo Ctrl+Alt+P configurado en Zed ($zDir)"
            }
        } catch {
            Write-Warn "No se pudo actualizar Zed ($zDir): $($_.Exception.Message)"
        }
    }
}

function Configure-WarpWorkflow([string]$PanelPath, [bool]$RemoveOnly) {
    $keyDir = Join-Path $env:LOCALAPPDATA 'warp\Warp\config'
    if (-not (Test-Path $keyDir)) { New-Item -ItemType Directory -Path $keyDir -Force | Out-Null }
    $keyPath = Join-Path $keyDir 'keybindings.yaml'
    $keyRaw = if (Test-Path $keyPath) { [System.IO.File]::ReadAllText($keyPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) } else { '' }
    if ($RemoveOnly) {
        if (Test-Path $keyPath) {
            $bak = "$keyPath.cuotaagy.bak"
            if (Test-Path $bak) { [System.IO.File]::WriteAllText($keyPath, [System.IO.File]::ReadAllText($bak, [System.Text.Encoding]::UTF8), $utf8NoBom) }
            else {
                $lines = @($keyRaw -split "`r?`n" | Where-Object { $_ -notmatch 'pane_group:add_horizontal' })
                [System.IO.File]::WriteAllText($keyPath, (($lines -join "`r`n").TrimEnd() + "`r`n"), $utf8NoBom)
            }
        }
    } else {
        $keyBak = "$keyPath.cuotaagy.bak"
        if ($keyRaw -and -not (Test-Path $keyBak)) { [System.IO.File]::WriteAllText($keyBak, $keyRaw, $utf8NoBom) }
        $lines = @($keyRaw -split "`r?`n" | Where-Object { $_ -notmatch 'pane_group:add_horizontal' })
        $keyOut = ($lines -join "`r`n").TrimEnd()
        if ($keyOut) { $keyOut += "`r`n" }
        $keyOut += 'pane_group:add_horizontal: ctrl-alt-shift-right' + "`r`n"
        [System.IO.File]::WriteAllText($keyPath, $keyOut, $utf8NoBom)
    }
    $warpRoots = @(
        (Join-Path $env:APPDATA 'warp\Warp\data'),
        (Join-Path $env:USERPROFILE '.warp')
    ) | Where-Object { Test-Path $_ } | Select-Object -Unique
    if (-not $warpRoots) { return }
    $panelFwd = $PanelPath.Replace("\", "/")
    foreach ($wRoot in $warpRoots) {
        $wfDir = Join-Path $wRoot 'workflows'
        $wfPath = Join-Path $wfDir 'cuotaagy-panel.yaml'
        try {
            if ($RemoveOnly) {
                if (Test-Path $wfPath) {
                    Remove-Item $wfPath -Force -ErrorAction SilentlyContinue
                    Write-Ok "Workflow CuotaAGY removido de Warp ($wfPath)"
                }
                continue
            }
            if (-not (Test-Path $wfDir)) {
                New-Item -ItemType Directory -Path $wfDir -Force | Out-Null
            }
            $yaml = @"
---
name: "CuotaAGY: Abrir panel vivo"
command: node "$panelFwd" --full --single
tags:
  - cuotaagy
  - antigravity
description: "Abre el panel vivo TrueColor de CuotaAGY en vista completa"
"@
            [System.IO.File]::WriteAllText($wfPath, $yaml + "`r`n", $utf8NoBom)
            Write-Ok "Workflow CuotaAGY configurado en Warp (Ctrl+Shift+R -> CuotaAGY)"
        } catch {
            Write-Warn "No se pudo actualizar Warp ($wfPath): $($_.Exception.Message)"
        }
    }
}

function Configure-AlacrittyShortcut([string]$PanelPath, [bool]$RemoveOnly) {
    $alaDir = Join-Path $env:APPDATA 'alacritty'
    if (-not (Test-Path $alaDir)) { return }
    $tomlPath = Join-Path $alaDir 'alacritty.toml'
    if ($RemoveOnly -and -not (Test-Path $tomlPath)) { return }
    $panelEsc = $PanelPath.Replace("\", "/")
    $alaStart = '# >>> CuotaAGY START >>>'
    $alaEnd   = '# <<< CuotaAGY END <<<'
    try {
        $raw = ''
        if (Test-Path $tomlPath) {
            $raw = [System.IO.File]::ReadAllText($tomlPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
            $bak = "$tomlPath.cuotaagy.bak"
            if (-not (Test-Path $bak)) { [System.IO.File]::WriteAllText($bak, $raw, $utf8NoBom) }
        }
        $pat = '(?s)\r?\n?' + [regex]::Escape($alaStart) + '.*?' + [regex]::Escape($alaEnd) + '\r?\n?'
        $cleaned = [regex]::Replace($raw, $pat, "`r`n").Trim()
        if ($RemoveOnly) {
            if ($raw -match [regex]::Escape($alaStart)) {
                if ($cleaned.Length -gt 0) { $cleaned += "`r`n" }
                [System.IO.File]::WriteAllText($tomlPath, $cleaned, $utf8NoBom)
                Write-Ok "Atajo Ctrl+Alt+P removido de Alacritty"
            }
            return
        }
        $block = @"
$alaStart
[[keyboard.bindings]]
key = "P"
mods = "Control|Alt"
command = { program = "node", args = ["$panelEsc", "--full", "--single"] }
$alaEnd
"@
        $final = if ($cleaned.Length -gt 0) { $cleaned + "`r`n`r`n" + $block + "`r`n" } else { $block + "`r`n" }
        [System.IO.File]::WriteAllText($tomlPath, $final, $utf8NoBom)
        Write-Ok "Atajo Ctrl+Alt+P configurado en Alacritty"
    } catch {
        Write-Warn "No se pudo actualizar Alacritty ($tomlPath): $($_.Exception.Message)"
    }
}

function Configure-HotkeyDaemon([string]$TargetDir, [bool]$RemoveOnly) {
    $startupDir = [Environment]::GetFolderPath('Startup')
    $vbsPath = Join-Path $startupDir 'CuotaAGY-Hotkey.vbs'
    $daemonPath = Join-Path $TargetDir 'hotkey-daemon.ps1'
    $pidPath = Join-Path $TargetDir 'hotkey-daemon.pid'

    # Detener instancia previa si existe
    if (Test-Path $pidPath) {
        try {
            $oldPid = [int]((Get-Content $pidPath -Raw -ErrorAction SilentlyContinue).Trim())
            if ($oldPid -gt 0) { Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue }
        } catch {}
        Remove-Item $pidPath -Force -ErrorAction SilentlyContinue
    }

    if ($RemoveOnly) {
        if (Test-Path $vbsPath) {
            Remove-Item $vbsPath -Force -ErrorAction SilentlyContinue
            Write-Ok 'Listener silencioso Ctrl+Alt+P (Orca/Warp) removido del inicio de Windows'
        }
        return
    }

    if (-not (Test-Path $daemonPath)) { return }
    try {
        if (-not (Test-Path $startupDir)) {
            New-Item -ItemType Directory -Path $startupDir -Force | Out-Null
        }
        $daemonEsc = $daemonPath.Replace('"', '""')
        $vbs = "Set sh = CreateObject(""WScript.Shell"")`r`nsh.Run ""powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """"$daemonEsc"""""", 0, False`r`n"
        [System.IO.File]::WriteAllText($vbsPath, $vbs, [System.Text.Encoding]::ASCII)
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', $daemonPath) -WindowStyle Hidden -ErrorAction SilentlyContinue | Out-Null
        Write-Ok 'Listener silencioso Ctrl+Alt+P activo para Orca y Warp (inicio automático con Windows)'
    } catch {
        Write-Warn "No se pudo configurar el listener de atajos para Orca/Warp: $($_.Exception.Message)"
    }
}

# ── Modo Desinstalación ──────────────────────────────────────────────────────

if ($Uninstall) {
    Write-Step 'Desinstalando CuotaAGY...'
    $cliDir = Join-Path $env:USERPROFILE '.gemini\antigravity-cli'
    $cliSettings = Join-Path $cliDir 'settings.json'
    $installStatePath = Join-Path $InstallDir 'cuotaagy-install-state.json'
    if (Test-Path $cliSettings) {
        try {
            $cfg = [System.IO.File]::ReadAllText($cliSettings, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
            if (Test-Path $installStatePath) {
                $installState = Get-Content -Raw -Encoding UTF8 $installStatePath | ConvertFrom-Json
    $previousInstalledVersion = if ($installState.PSObject.Properties["InstalledVersion"]) { $installState.InstalledVersion } else { "4.0.0" }
    $installState | Add-Member -NotePropertyName PreviousInstalledVersion -NotePropertyValue $previousInstalledVersion -Force
    $installState | Add-Member -NotePropertyName InstalledVersion -NotePropertyValue $bundleVersion -Force
    $installState | Add-Member -NotePropertyName UpdatedAt -NotePropertyValue ([DateTime]::UtcNow.ToString("o")) -Force
                $currentSl = $cfg.statusLine | ConvertTo-Json -Depth 32 -Compress
                $installedSl = $installState.InstalledStatusLine | ConvertTo-Json -Depth 32 -Compress
                if ($currentSl -eq $installedSl) {
                    if ($installState.HadStatusLine) { $cfg.statusLine = $installState.OriginalStatusLine } else { $cfg.PSObject.Properties.Remove('statusLine') }
                    [System.IO.File]::WriteAllText($cliSettings, ($cfg | ConvertTo-Json -Depth 32) + "`r`n", $utf8NoBom)
                    Write-Ok 'Configuración statusLine previa restaurada'
                } else {
                    Write-Warn 'statusLine cambió después de instalar; se conserva el valor actual'
                }
            }
        } catch {
            Write-Warn "No se pudo limpiar settings.json: $($_.Exception.Message)"
        }
    }

    if (-not $NoProfile) {
        foreach ($p in Get-ProfileTargets) {
            if (Remove-ProfileBlock $p) { Write-Ok "Funciones removidas de $p" }
        }
    }
    if (-not $NoTerminalShortcut) {
        Configure-WindowsTerminal -PanelPath '' -RemoveOnly $true
        Configure-VsCodeFamilyShortcuts -PanelPath '' -RemoveOnly $true
        Configure-ZedShortcuts -PanelPath '' -RemoveOnly $true
        Configure-WarpWorkflow -PanelPath '' -RemoveOnly $true
        Configure-AlacrittyShortcut -PanelPath '' -RemoveOnly $true
    }

    if (-not $NoHotkeyDaemon) {
        Configure-HotkeyDaemon -TargetDir $InstallDir -RemoveOnly $true
    }

    if (Test-Path $installStatePath) { Remove-Item $installStatePath -Force -ErrorAction SilentlyContinue }
    $toDelete = @('version.json', 'updater.js', 'panel.js', 'panel.cmd', 'statusline.js', 'hotkey-helper.js', 'hotkey-daemon.ps1', 'hotkey-daemon.pid', 'README.md', 'panel-alive.json', 'statusline-cache.json', 'cuotaagy-prefs.json', 'quota-global.json', 'cuotaagy-update.json', 'cuotaagy-updater.lock')
    foreach ($f in $toDelete) {
        $fp = Join-Path $InstallDir $f
        if (Test-Path $fp) { Remove-Item $fp -Force -ErrorAction SilentlyContinue }
    }
    Get-ChildItem -Path $InstallDir -Filter 'panel-alive-*.json' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -Path $InstallDir -Filter 'statusline-cache-*.json' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $sessionsDir = Join-Path $InstallDir 'sessions'
    if (Test-Path $sessionsDir) { Remove-Item $sessionsDir -Recurse -Force -ErrorAction SilentlyContinue }
    $mascotDir = Join-Path $InstallDir 'mascot'
    if (Test-Path $mascotDir) { Remove-Item $mascotDir -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Ok 'CuotaAGY desinstalado. Reinicia tu terminal.'
    exit 0
}

# ── Verificación de prerrequisitos ───────────────────────────────────────────

Write-Host ''
Write-Host '  ✦ CuotaAGY v4 — Instalador todo-en-uno' -ForegroundColor Cyan
Write-Host '  ──────────────────────────────────────' -ForegroundColor DarkGray

$nodeCmd = Get-Command node -ErrorAction SilentlyContinue
if (-not $nodeCmd) {
    Write-Host '  [ERROR] Node.js no está instalado o no está en el PATH.' -ForegroundColor Red
    Write-Host '  Instala Node.js 18+ desde https://nodejs.org y vuelve a ejecutar este instalador.' -ForegroundColor Yellow
    exit 1
}
$nodeVer = (& node -v) 2>$null
Write-Ok "Node.js detectado: $nodeVer"

$agyLocal = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
$agyFound = (Test-Path $agyLocal) -or [bool](Get-Command agy -CommandType Application -ErrorAction SilentlyContinue)
if ($agyFound) {
    Write-Ok 'Antigravity CLI (agy) detectado'
} else {
    Write-Warn 'No se detectó agy.exe todavía. La instalación continuará igualmente.'
}

# ── 1. Extraer archivos embebidos ────────────────────────────────────────────

Write-Step "Extrayendo archivos en $InstallDir..."
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null

$payloadB64 = @'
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
RLI535TVaEMc+eZ31IKXrA3aEIisrJq82cpD368dfQVFkVpiW7xpNW7qqN4YqUhEb32EgrfxJ6Fp/snh1cTuFU3MuvDTsmp0YMFP
OxxO/Q1jPOS4Nj9XAYYh7Hn9jfBHv38edonwjYLHX4E5tUEaw40NllQmRXT9MeXq+sGOrU+4h6+62oML47IJLrpg+HcyYxmwZnTM
rHeyKwcNCtudqtrciR+l3ehmwgnVdKUSZa4bFS6NBadIz3bgslPJxaFnLjOIkllZnPDp8d1GAwymajezp+UEYnGagSKD4pJYb/2g
uDSOXr3TmnkJL4uL9bEvHOGkc98sKMCZryrTwNH52LMjIvLuXePHOf6Lo9kgpz31Sz5k/DqwasbNq0v34fKuYj/d5GQqjHJRz6KU
Mxgg3TqapbHJSm6KcwJ6Fmu9KjKZ5pq2WEbpuFmSgprbK7tW7ffv+VO2Gd4StOEfMe8J2GxUQTjXAu/ORcUwUn/jHhCvGYMex97n
wRSc8IMSoHKD5rBBN8EPS3pG+kbpgwVHqLLytZI5sdmRuhgfJA5z/PNN3Raui0o3dylhUFy6BO5RlwyE5AwTyBU0xvQphpSpHAIf
ugnBQbtRjv9ybk6K3HIw77NLSN/2HcjKBGJbDDgsANkdRXHBIEyM8JCASM2W+5Jo0zIs8DTpRxCKf122bECMzuqqmBIg5LCN6lM6
Uxg1MLJ5V0rN826WxtxQKS+HLd8X6d+X2+SBL9IVtokRNdW5k8RLPC+HdWyFEDpVBzMX+fHyvrV3hFAMR1VVS9W53VQu4rwcgqLL
7EpmDQ7TvArT3kqPu+QZDcc8DyHEvs4SQ2PBknPxVanw1OsL5BDD9FK9MMTvLkvgURf6urGBMooSRE0HNQX4PJoqoOfRFPmxemhi
Lc6jaf+GN4yCM6/p1Xw+FjQ/O8FQqPVib+M7bs86tMQmcOrPCfx9Q/dg/jiiQbEIBafOrdCw28wJzYobMBFmeILyLkCnrqJ5chcs
nECuBsIcA6lXOTzpviIpyg1UQ/ddJvkkGhVO93Xn1DjZbr8aXE1ftYeTJefGedftFyp/KwytshvJ6XQYoykty2Yp8aTlujJlr7h9
kJSsEu59wR0YUQrjV1SaynmM614dFzInrZZcBaUX12Ezuf0OJTDBGWTyolkWDakdzH1UvKG1EQlEEDKtRJamVhD8Z9WRt6CqtwpI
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
'@

$gzBytes = [Convert]::FromBase64String(($payloadB64 -replace '\s+', ''))
$msIn = New-Object System.IO.MemoryStream(,$gzBytes)
$gzStream = New-Object System.IO.Compression.GZipStream($msIn, [System.IO.Compression.CompressionMode]::Decompress)
$sr = New-Object System.IO.StreamReader($gzStream, $utf8NoBom)
$bundleJson = $sr.ReadToEnd()
$sr.Dispose()
$gzStream.Dispose()
$msIn.Dispose()

$filesObj = $bundleJson | ConvertFrom-Json
$bundleVersion = "unknown"
if ($filesObj.PSObject.Properties["version.json"]) {
    try { $bundleVersion = (($filesObj."version.json" | ConvertFrom-Json).version) } catch {}
}
$existingSl = Join-Path $InstallDir 'statusline.js'
if ((Test-Path $existingSl) -and -not (Test-Path "$existingSl.bak")) {
    $prev = [System.IO.File]::ReadAllText($existingSl, $utf8NoBom)
    if ($prev -notmatch 'CuotaAGY') {
        Copy-Item $existingSl "$existingSl.bak" -Force
        Write-Ok 'Respaldo de statusline.js previo creado (statusline.js.bak)'
    }
}

$extractedCount = 0
foreach ($prop in $filesObj.PSObject.Properties) {
    $relPath = $prop.Name -replace '/', [IO.Path]::DirectorySeparatorChar
    $destPath = Join-Path $InstallDir $relPath
    $parentDir = Split-Path -Parent $destPath
    if (-not (Test-Path $parentDir)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($destPath, [string]$prop.Value, $utf8NoBom)
    $extractedCount++
}
Write-Ok "$extractedCount archivos instalados correctamente"

$panelPath = Join-Path $InstallDir 'panel.js'
$statuslinePath = Join-Path $InstallDir 'statusline.js'

# ── 2. Configurar statusLine en ~/.gemini/antigravity-cli/settings.json ──────

Write-Step 'Configurando statusLine en settings.json de Antigravity CLI...'
$settingsPath = Join-Path (Join-Path $env:USERPROFILE '.gemini\antigravity-cli') 'settings.json'
$installStatePath = Join-Path $InstallDir 'cuotaagy-install-state.json'
$settingsObj = $null
if (Test-Path $settingsPath) {
    try {
        $settingsObj = [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    } catch {
        if (-not (Test-Path "$settingsPath.cuotaagy.bak")) { Copy-Item $settingsPath "$settingsPath.cuotaagy.bak" -Force }
        throw 'settings.json no es JSON válido. Se conservó una copia; corrígelo y vuelve a ejecutar el instalador.'
    }
} else {
    $settingsObj = New-Object PSObject
}

$slForward = $statuslinePath.Replace('\', '/')
if ($slForward -match '\s') { $slCmd = 'node "' + $slForward + '"' } else { $slCmd = "node $slForward" }
$slBlock = [pscustomobject]([ordered]@{
    type    = 'command'
    command = $slCmd
})
if (Test-Path $installStatePath) {
    $installState = Get-Content -Raw -Encoding UTF8 $installStatePath | ConvertFrom-Json
} else {
    $hadStatusLine = $null -ne $settingsObj.PSObject.Properties['statusLine']
    $originalStatusLine = if ($hadStatusLine) { $settingsObj.statusLine } else { $null }
    $installState = [pscustomobject]@{ HadStatusLine = $hadStatusLine; OriginalStatusLine = $originalStatusLine; InstalledStatusLine = $slBlock; InstalledVersion = $bundleVersion; PreviousInstalledVersion = "4.0.0"; UpdatedAt = ([DateTime]::UtcNow.ToString("o")) }
}
if ($settingsObj.PSObject.Properties['statusLine']) {
    $settingsObj.statusLine = $slBlock
} else {
    $settingsObj | Add-Member -NotePropertyName 'statusLine' -NotePropertyValue $slBlock
}
$installState.InstalledStatusLine = $slBlock
[System.IO.File]::WriteAllText($installStatePath, ($installState | ConvertTo-Json -Depth 32) + "`r`n", $utf8NoBom)
[System.IO.File]::WriteAllText($settingsPath, ($settingsObj | ConvertTo-Json -Depth 32) + "`r`n", $utf8NoBom)
Write-Ok "settings.json actualizado ($slCmd)"

# ── 3. Configurar perfil de PowerShell ───────────────────────────────────────

if (-not $NoProfile) {
    Write-Step 'Configurando perfil de PowerShell (apertura automática al ejecutar agy)...'
    foreach ($prof in Get-ProfileTargets) {
        Update-ProfileBlock -ProfilePath $prof -PanelPath $panelPath
        Write-Ok "Perfil actualizado: $prof"
    }
}

# ── 4. Configurar atajo Ctrl+Alt+P en terminales y editores detectados ───────

if (-not $NoTerminalShortcut) {
    Write-Step 'Configurando atajo Ctrl+Alt+P en terminales y editores detectados...'
    Configure-WindowsTerminal -PanelPath $panelPath -RemoveOnly $false
    Configure-VsCodeFamilyShortcuts -PanelPath $panelPath -RemoveOnly $false
    Configure-ZedShortcuts -PanelPath $panelPath -RemoveOnly $false
    Configure-WarpWorkflow -PanelPath $panelPath -RemoveOnly $false
    Configure-AlacrittyShortcut -PanelPath $panelPath -RemoveOnly $false
}

if (-not $NoHotkeyDaemon) {
    Write-Step 'Activando listener silencioso de Ctrl+Alt+P para Orca y Warp...'
    Configure-HotkeyDaemon -TargetDir $InstallDir -RemoveOnly $false
}

# ── 5. Prueba rápida de integridad ───────────────────────────────────────────

Write-Step 'Verificando renderizado del panel...'
$testOut = & node $panelPath --once --mini 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Ok 'Verificación completada sin errores'
} else {
    Write-Warn "La prueba devolvió código ${LASTEXITCODE}: $testOut"
}

Write-Host ''
Write-Host '  ✓ ¡CuotaAGY instalado con éxito!' -ForegroundColor Green
Write-Host '  ──────────────────────────────────────────────────────────────' -ForegroundColor DarkGray
Write-Host '  1. Cierra y vuelve a abrir Windows Terminal (o ejecuta: . $PROFILE)'
Write-Host '  2. Ejecuta "agy" en Windows Terminal u Orca y el panel vivo se abrirá automáticamente a la derecha.'
Write-Host ''
Write-Host '  Comandos útiles:' -ForegroundColor Cyan
Write-Host '    agy                  -> Abre agy + panel vivo automático'
Write-Host '    agy --no-panel       -> Abre agy sin el panel derecho'
Write-Host '    agy-panel --demo     -> Prueba los 20 estados de la mascota en vivo'
Write-Host '    agy-skin classic|dark|gemini|cat'
Write-Host '    agy-sl box|minimal   -> Estilo del statusline cuando el panel está cerrado'
Write-Host '    Ctrl+Alt+P           -> Reabrir el panel vivo en Windows Terminal'
Write-Host ''
Write-Host '  Atajos dentro del panel (o haz clic con el ratón):' -ForegroundColor Cyan
Write-Host '    Alt+S skin · Alt+V vista · Alt+R cuota · Alt+L sl · Alt+H audífonos · Alt+D bailar · Alt+M demo · Alt+Q salir'
Write-Host ''
