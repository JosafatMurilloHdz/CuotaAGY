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
    $block = @"
$markerStart
# CuotaAGY — Integración automática con Antigravity CLI (agy) en Windows Terminal
`$script:CuotaAgyPanel = '$escapedPanel'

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
        `$answer = [System.Windows.Forms.MessageBox]::Show("No se pudo confirmar el split de $TerminalName. ¿Abrir CuotaAGY en una ventana independiente?", "CuotaAGY", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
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
    $toDelete = @('panel.js', 'panel.cmd', 'statusline.js', 'hotkey-helper.js', 'hotkey-daemon.ps1', 'hotkey-daemon.pid', 'README.md', 'panel-alive.json', 'statusline-cache.json', 'cuotaagy-prefs.json', 'quota-global.json')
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
D19WuRfrNwMA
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
    $installState = [pscustomobject]@{ HadStatusLine = $hadStatusLine; OriginalStatusLine = $originalStatusLine; InstalledStatusLine = $slBlock }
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
