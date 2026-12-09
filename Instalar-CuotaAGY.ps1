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
    # NOTA: WT_SESSION no es fiable cuando WT actua como "terminal por defecto"
    # (defterm): el shell se adjunta a WT despues de lanzarse y la variable nunca
    # se inyecta (microsoft/terminal#13006). `-w 0` si engancha a la ventana
    # actual aunque falte WT_SESSION, asi que basta con que exista wt.exe y no
    # haya entorno Orca/editor embebido para intentar el split.

    `$panelArgs = @(`$script:CuotaAgyPanel, '--full', '--single')
    if (`$SessionId) { `$panelArgs += @('--session-id', `$SessionId) }
    if (`$ParentPid -gt 0) { `$panelArgs += @('--parent-pid', "`$ParentPid") }
    if (`$LockFile) { `$panelArgs += @('--session-file', `$LockFile) }

    `$wtCmd = Get-Command wt.exe -ErrorAction SilentlyContinue
    if (`$wtCmd -and (-not `$isOrca) -and (-not `$isOtherEmbedded)) {
        `$wtArgs = @('-w', '0', 'split-pane', '-V', '-s', '0.42', '--title', 'CuotaAGY', 'node') + `$panelArgs + @(';', 'move-focus', 'left')
        & `$wtCmd.Source @wtArgs 2>`$null | Out-Null
        return `$true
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
        try {
            `$splitObj = `$splitJson | ConvertFrom-Json
            `$splitHandle = `$null
            if (`$splitObj.result.handle) { `$splitHandle = `$splitObj.result.handle }
            elseif (`$splitObj.result.terminal.handle) { `$splitHandle = `$splitObj.result.terminal.handle }
            if (`$splitHandle) {
                & `$orcaExe terminal set-pane-title --terminal `$splitHandle --title "CuotaAGY" --json 2>`$null | Out-Null
            }
        } catch {}
        & `$orcaExe terminal switch --terminal `$env:ORCA_TERMINAL_HANDLE --json 2>`$null | Out-Null
        return `$true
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
    $cliSettings = Join-Path $InstallDir 'settings.json'
    if (Test-Path $cliSettings) {
        try {
            $cfg = [System.IO.File]::ReadAllText($cliSettings, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
            if ($cfg.PSObject.Properties['statusLine']) {
                $cfg.PSObject.Properties.Remove('statusLine')
                [System.IO.File]::WriteAllText($cliSettings, ($cfg | ConvertTo-Json -Depth 12) + "`r`n", $utf8NoBom)
                Write-Ok 'Bloque statusLine eliminado de settings.json'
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
C+kLbs0tlR741v7e682t7KAx7Hq3DLGpvdI8mDDO8s9Ec+eSLtXLdbOXhbSsfHfauRw9nzfez5pLfYFebO/tvNqZeyovOJO/UpE0
En9WkeW5gy8qcjf0s5Y5EouOsUyZ1IGRV0ijY0X/LV9kiYaW6+5Sg15m6pZagK+00sug1FfC3Z9xq+Vs+OQkzt326QMld0RfociS
PP/8ItlTsghfvqjIYplh8cH0H9u+aNtbi0/LvCVYQkb8rCLWYsrwtba99XMVKdz2yIhCWJ40LbDG9qRUCjHa9rFlWeGJFXLwzeSl
skhJtlIuZ8EKNi/D4bWX4Uoy/N3XYhi+Bjfw7+Ootwp2onWn3brMhl7c0P83j/qvdY7nI+ZnILy+OV9ubz57/XL/1fZhLiO+L/7L
65V8KR/0j/tJk/t3+ri/lXzc2jc/7m/qHzf3/xYfCzp0YqTS2392qCaOLHcQ4l+a/+BZWBHxtZY1QloORXuJtRI+CnMjPCpzI/yg
wPPyy4TbHxIIuoETG1CmQviFllh4kFZKeAbLpKgtDa5URDfOwpttkRFhBayJ2LawnyUTsrbGXtvoWwAK5wnGzJhMMZ1UiXxeQ4xI
CFYatMGDzaacZBSEaM4YoIjP+PcXbsz77LjZ7lVZswPKiU4T/nQo5wOfcfB77LPjRqPKGr0qa+mfx0n9dpWJPx29wKHrXfIQ6ncB
AP55UNdLPHPHfXbca1YZ/L/e0L9BNsQ+O26tVxn83zbaPhyBZzs2Ds1WWfOB9nnGPS+4kkNrrPdEGfndhgzx+LlTZY0OlNGbjj7M
+uy404VBr0PVnvZx6E2xW/UqazRpMNrXc9GtB9hut8qM8YaQdeK4CcPp9qqs0zO/PcUMo3qJrl7i0g08Dp8bzVaVrcOAW13t+2hm
Q9MtnGuo2DC+htyGyab+tuFTQ5+TCHyNdmUHmvAdl7tdTxeCHuC8dlswQxkgey6MslGHGYIuNGA0ZhGBVwDgQbvK1vW19e1LmP4G
dLOVWvcIso9eidoPquxBla1DA134fLth5FU5t6dRVJpW2WWVjadVNr4EW1iVRZdGXi1nCgEUp5BSegrps6OplpnJuYSPl/DxEj9e
6tnNMPEtv56UanWrwyqs5ExZBQCuQsUKcy7L2RSbHg8nB+dDzK4GuRj1vnzQs+nWq+LZ9UsNKGlkVjum0F9YAslPyT6un7BVVhrC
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
$settingsPath = Join-Path $InstallDir 'settings.json'
$settingsObj = $null
if (Test-Path $settingsPath) {
    try {
        $settingsObj = [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    } catch {
        Copy-Item $settingsPath "$settingsPath.cuotaagy.bak" -Force
        Write-Warn 'settings.json existente no era JSON válido; se respaldó como settings.json.cuotaagy.bak'
        $settingsObj = New-Object PSObject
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
if ($settingsObj.PSObject.Properties['statusLine']) {
    $settingsObj.statusLine = $slBlock
} else {
    $settingsObj | Add-Member -NotePropertyName 'statusLine' -NotePropertyValue $slBlock
}
[System.IO.File]::WriteAllText($settingsPath, ($settingsObj | ConvertTo-Json -Depth 12) + "`r`n", $utf8NoBom)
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
