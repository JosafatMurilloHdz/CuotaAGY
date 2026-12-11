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
