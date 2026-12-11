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
AwA=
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
