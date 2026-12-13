<#
.SYNOPSIS
    Instalador todo-en-uno de CuotaAGY v1.0.1 (Statusline + Panel vivo TrueColor para Antigravity CLI).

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

function agy-check-update {
    node `$script:CuotaAgyUpdater check --force @args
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
Write-Host '  ✦ CuotaAGY v1.0.1 — Instalador todo-en-uno' -ForegroundColor Cyan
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
Write-Host '    agy-check-update     -> Consultar ahora si hay una release nueva'
Write-Host '    cuotaagy version     -> Mostrar versión instalada y última release conocida'
Write-Host '    Ctrl+Alt+P           -> Reabrir el panel vivo en Windows Terminal'
Write-Host ''
Write-Host '  Atajos dentro del panel (o haz clic con el ratón):' -ForegroundColor Cyan
Write-Host '    Alt+S skin · Alt+V vista · Alt+C buscar update · Alt+U instalar · Alt+R cuota · Alt+L sl · Alt+Q salir'
Write-Host ''
