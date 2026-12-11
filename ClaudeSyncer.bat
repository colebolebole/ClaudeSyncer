<# :
@echo off
setlocal
title ClaudeSyncer - Claude Desktop Account Manager and Session Sync
set "CS_SELF=%~f0"
set "CS_CMD=%~1"
set "CS_ARG=%~2"
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:CS_SELF)))"
set "CS_RC=%errorlevel%"
if not "%CS_RC%"=="0" (
    echo.
    pause
)
exit /b %CS_RC%
#>

# ============================================================================
#  ClaudeSyncer - manage several Claude Desktop accounts on one Windows PC and
#  keep Claude Code session history shared between all of them.
#
#  Usage (no arguments opens the interactive menu):
#    ClaudeSyncer.bat                    interactive menu
#    ClaudeSyncer.bat list               list saved accounts
#    ClaudeSyncer.bat add [name]         sign in to another account (Google etc.)
#    ClaudeSyncer.bat switch <name>      switch account (syncs automatically)
#    ClaudeSyncer.bat save [name]        save the account signed in right now
#    ClaudeSyncer.bat rename <old>       rename a saved account (asks for new name)
#    ClaudeSyncer.bat remove <name>      forget a saved account
#    ClaudeSyncer.bat sync               merge and link session folders only
#    ClaudeSyncer.bat shortcuts          desktop shortcut per account
# ============================================================================

$ErrorActionPreference = 'Stop'
$Cmd         = "$env:CS_CMD".Trim().ToLower()
$CmdArg      = "$env:CS_ARG".Trim()
$Self        = $env:CS_SELF
$Interactive = [string]::IsNullOrEmpty($Cmd)

$AppHome     = Join-Path $env:LOCALAPPDATA 'ClaudeSyncer'
$ProfilesDir = Join-Path $AppHome 'profiles'
$BackupsDir  = Join-Path $AppHome 'backups'
$StateFile   = Join-Path $AppHome 'state.json'
$KeepBackups = 10

# What makes up a sign-in. Folders are Chromium storage inside Claude's data
# folder; keys are entries in Claude's config.json.
$AuthDirs     = @('Network', 'Local Storage', 'Session Storage', 'IndexedDB', 'WebStorage')
$AuthKeyNames = @('lastKnownAccountUuid', 'lastActiveOrgUuid')
function Test-AuthKey([string]$k) { ($k -like 'oauth:*') -or ($AuthKeyNames -contains $k) }

Add-Type -AssemblyName System.Web.Extensions
$Json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$Json.MaxJsonLength  = [int]::MaxValue
$Json.RecursionLimit = 1000
$Utf8 = New-Object System.Text.UTF8Encoding $false

# ---------------------------------------------------------------- helpers ---

function Read-Json([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $t = [IO.File]::ReadAllText($path)
    if (-not $t.Trim()) { return $null }
    return $Json.DeserializeObject($t)
}

# Values that came through a PowerShell pipeline are wrapped in PSObject,
# which JavaScriptSerializer cannot handle; unwrap them at every level.
function ConvertTo-Plain($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [System.Management.Automation.PSObject]) { $v = $v.PSObject.BaseObject }
    # Function results come back wrapped again, so unwrap each one where it is stored.
    if ($v -is [System.Collections.IDictionary]) {
        $d = New-Object 'System.Collections.Generic.Dictionary[string,object]'
        foreach ($k in @($v.Keys)) {
            $x = ConvertTo-Plain $v[$k]
            if ($null -ne $x) { $x = $x.PSObject.BaseObject }
            $d[[string]$k] = $x
        }
        return ,$d
    }
    if ($v -is [System.Collections.IEnumerable] -and $v -isnot [string]) {
        $list = New-Object 'System.Collections.Generic.List[object]'
        foreach ($i in $v) {
            $x = ConvertTo-Plain $i
            if ($null -ne $x) { $x = $x.PSObject.BaseObject }
            $list.Add($x)
        }
        return ,$list.ToArray()
    }
    return $v
}

function Write-Json([string]$path, $obj) {
    $tmp = "$path.cs-tmp"
    $plain = ConvertTo-Plain $obj
    if ($null -ne $plain) { $plain = $plain.PSObject.BaseObject }
    [IO.File]::WriteAllText($tmp, $Json.Serialize($plain), $Utf8)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function New-Dict { New-Object 'System.Collections.Generic.Dictionary[string,object]' }

function Get-State {
    $s = Read-Json $StateFile
    if ($null -eq $s) { $s = New-Dict }
    return $s
}

function Set-StateValue([string]$key, $value) {
    New-Item -ItemType Directory -Force -Path $AppHome | Out-Null
    $s = Get-State
    $s[$key] = $value
    Write-Json $StateFile $s
}

function Get-StateValue([string]$key) {
    $s = Get-State
    if ($s.ContainsKey($key)) { return $s[$key] }
    return $null
}

function Test-Reparse($item) { [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint) }

function Get-ShortId([string]$uuid) { if ($uuid) { $uuid.Substring(0, [Math]::Min(8, $uuid.Length)) } else { '?' } }

function ConvertTo-ProfileName([string]$name) {
    if (-not $name) { return '' }
    return (($name -replace '[^A-Za-z0-9 _.\-]', '') -replace '\s+', ' ').Trim(' .')
}

function Read-ProfileName([string]$prompt, [string]$default) {
    if (-not $Interactive -and $Cmd -ne 'add' -and $Cmd -ne 'save') { return $default }
    while ($true) {
        $v = Read-Host "$prompt [$default]"
        if (-not $v) { $v = $default }
        $v = ConvertTo-ProfileName $v
        if ($v) { return $v }
        Write-Host 'Use letters, numbers, spaces, dot, dash or underscore.' -ForegroundColor Yellow
    }
}

function Write-Step([string]$msg) { Write-Host "  > $msg" -ForegroundColor DarkCyan }

# -------------------------------------------------------- locate Claude ---

function Find-ClaudeDataRoot {
    $roots = @()
    $msix = Join-Path $env:LOCALAPPDATA 'Claude-Data'
    if (Test-Path $msix) { $roots += Get-ChildItem -Path $msix -Directory | ForEach-Object { $_.FullName } }
    $roots += Join-Path $env:APPDATA 'Claude'
    $pk = Join-Path $env:LOCALAPPDATA 'Packages'
    if (Test-Path $pk) {
        $roots += Get-ChildItem -Path $pk -Filter 'Claude_*' -Directory |
            ForEach-Object { Join-Path $_.FullName 'LocalCache\Roaming\Claude' }
    }
    # The live data folder is the one whose config.json changed most recently.
    $roots |
        Where-Object { Test-Path (Join-Path $_ 'config.json') } |
        Sort-Object { (Get-Item (Join-Path $_ 'config.json')).LastWriteTimeUtc } -Descending |
        Select-Object -First 1
}

$DataRoot = Find-ClaudeDataRoot
if (-not $DataRoot) {
    Write-Host 'Could not find Claude Desktop''s data folder.' -ForegroundColor Red
    Write-Host 'Install Claude Desktop and start it once, then run ClaudeSyncer again.' -ForegroundColor Yellow
    exit 1
}
$ConfigPath   = Join-Path $DataRoot 'config.json'
$SessionsRoot = Join-Path $DataRoot 'claude-code-sessions'

# ---------------------------------------------------- Claude processes ---

# Only Claude Desktop (and processes it runs from its own data folder), never
# a standalone Claude Code CLI that is also called claude.exe.
function Get-ClaudeProcs {
    @(Get-Process -Name 'Claude' -ErrorAction SilentlyContinue | Where-Object {
        $p = $null
        try { $p = $_.Path } catch {}
        (-not $p) -or
        ($p -match '\\WindowsApps\\Claude_') -or
        ($p -match '\\AnthropicClaude\\') -or
        ($p.StartsWith($DataRoot, [StringComparison]::OrdinalIgnoreCase))
    })
}

function Stop-Claude {
    $procs = Get-ClaudeProcs
    if (-not $procs) { return }
    Write-Step 'Closing Claude Desktop...'
    $exe = $procs | ForEach-Object { try { $_.Path } catch {} } |
        Where-Object { $_ -and $_ -notlike "$DataRoot*" } | Select-Object -First 1
    if ($exe) { Set-StateValue 'lastExe' $exe }

    foreach ($p in $procs) { try { [void]$p.CloseMainWindow() } catch {} }
    $deadline = (Get-Date).AddSeconds(5)
    while ((Get-ClaudeProcs) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }

    foreach ($p in (Get-ClaudeProcs)) { & taskkill.exe /F /T /PID $p.Id 2>&1 | Out-Null }
    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-ClaudeProcs) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
    if (Get-ClaudeProcs) { throw 'Claude Desktop is still running. Quit it from its tray icon and try again.' }
    Start-Sleep -Milliseconds 1500   # let file handles close
}

function Start-Claude {
    Write-Step 'Starting Claude Desktop...'
    $app = $null
    try { $app = Get-StartApps -ErrorAction Stop | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1 } catch {}
    if ($app) { Start-Process "shell:AppsFolder\$($app.AppID)"; return }
    foreach ($exe in @((Get-StateValue 'lastExe'), (Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'))) {
        if ($exe -and (Test-Path -LiteralPath $exe)) { Start-Process -FilePath $exe; return }
    }
    Write-Host 'Could not start Claude Desktop automatically. Please open it yourself.' -ForegroundColor Yellow
}

function Assert-ClaudeClosed {
    if (Get-ClaudeProcs) { throw 'Internal error: Claude Desktop must be closed before its files are changed.' }
}

# ------------------------------------------------------------- identity ---

function Get-CurrentIdentity {
    $cfg = Read-Json $ConfigPath
    $id = [pscustomobject]@{ Account = $null; Org = $null; HasToken = $false }
    if ($null -eq $cfg) { return $id }
    if ($cfg.ContainsKey('lastKnownAccountUuid')) { $id.Account = [string]$cfg['lastKnownAccountUuid'] }
    if ($cfg.ContainsKey('lastActiveOrgUuid'))    { $id.Org     = [string]$cfg['lastActiveOrgUuid'] }
    $id.HasToken = [bool](@($cfg.Keys) | Where-Object { $_ -like 'oauth:*' -and $cfg[$_] })
    return $id
}

# ------------------------------------------------------------- profiles ---

function Get-Profiles {
    if (-not (Test-Path $ProfilesDir)) { return @() }
    @(Get-ChildItem -Path $ProfilesDir -Directory | Where-Object { $_.Name -notlike '*.cs-new' -and $_.Name -notlike '*.cs-old' } |
        Sort-Object Name | ForEach-Object {
            $m = Read-Json (Join-Path $_.FullName 'profile.json')
            if ($null -eq $m) { $m = New-Dict }
            [pscustomobject]@{
                Name    = $_.Name
                Dir     = $_.FullName
                Account = $(if ($m.ContainsKey('accountUuid')) { $m['accountUuid'] })
                Org     = $(if ($m.ContainsKey('orgUuid'))     { $m['orgUuid'] })
                Saved   = $(if ($m.ContainsKey('savedAt'))     { $m['savedAt'] })
            }
        })
}

function Get-Profile([string]$name) {
    Get-Profiles | Where-Object { $_.Name -eq $name } | Select-Object -First 1
}

function Find-ProfileForAccount([string]$account) {
    if (-not $account) { return $null }
    Get-Profiles | Where-Object { $_.Account -eq $account } | Select-Object -First 1
}

function Save-CurrentToProfile([string]$name) {
    Assert-ClaudeClosed
    $cfg = Read-Json $ConfigPath
    if ($null -eq $cfg) { throw "Could not read $ConfigPath" }
    $id = Get-CurrentIdentity
    if (-not $id.Account) { throw 'Nobody is signed in to Claude Desktop right now, so there is nothing to save.' }

    $final = Join-Path $ProfilesDir $name
    $stage = "$final.cs-new"
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $stage 'data') | Out-Null

    $auth = New-Dict
    foreach ($k in @($cfg.Keys)) { if (Test-AuthKey $k) { $auth[$k] = $cfg[$k] } }
    Write-Json (Join-Path $stage 'auth.json') $auth

    foreach ($d in $AuthDirs) {
        $src = Join-Path $DataRoot $d
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $stage "data\$d") -Recurse -Force }
    }

    $meta = New-Dict
    $meta['accountUuid'] = $id.Account
    $meta['orgUuid']     = $id.Org
    $meta['savedAt']     = (Get-Date).ToString('s')
    Write-Json (Join-Path $stage 'profile.json') $meta

    if (Test-Path -LiteralPath $final) {
        $old = "$final.cs-old"
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
        Rename-Item -LiteralPath $final -NewName (Split-Path $old -Leaf)
        Rename-Item -LiteralPath $stage -NewName $name
        Remove-Item -LiteralPath $old -Recurse -Force
    } else {
        Rename-Item -LiteralPath $stage -NewName $name
    }
    if (-not $id.HasToken) {
        Write-Host "  Note: no Claude Code sign-in token was found for '$name' yet; the web sign-in was saved." -ForegroundColor Yellow
    }
    Write-Step "Saved sign-in for '$name' (account $(Get-ShortId $id.Account))"
}

function Set-AuthState($profileDir) {
    # $profileDir = $null clears the sign-in (signed-out Claude).
    Assert-ClaudeClosed
    $cfg = Read-Json $ConfigPath
    if ($null -eq $cfg) { $cfg = New-Dict }
    foreach ($k in @($cfg.Keys)) { if (Test-AuthKey $k) { [void]$cfg.Remove($k) } }
    if ($profileDir) {
        $auth = Read-Json (Join-Path $profileDir 'auth.json')
        if ($auth) { foreach ($k in @($auth.Keys)) { $cfg[$k] = $auth[$k] } }
    }
    Copy-Item -LiteralPath $ConfigPath -Destination "$ConfigPath.cs-bak" -Force -ErrorAction SilentlyContinue
    Write-Json $ConfigPath $cfg

    foreach ($d in $AuthDirs) {
        $dst = Join-Path $DataRoot $d
        if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
        if ($profileDir) {
            $src = Join-Path $profileDir "data\$d"
            if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force }
        }
    }
}

# Before switching away, store the current sign-in (Claude refreshes tokens
# while it runs, so the saved copy must be updated every time).
function Save-Outgoing {
    $id = Get-CurrentIdentity
    if (-not $id.Account) { return $null }
    $p = Find-ProfileForAccount $id.Account
    if ($p) {
        $name = $p.Name
    } else {
        $active = Get-StateValue 'active'
        $ap = if ($active) { Get-Profile $active }
        if ($ap -and -not $ap.Account) { $name = $ap.Name }
        else { $name = Read-ProfileName "Name for the account that is signed in now (account $(Get-ShortId $id.Account))" "Account-$(Get-ShortId $id.Account)" }
    }
    Save-CurrentToProfile $name
    return $name
}

# -------------------------------------------------------- session sync ---

function Get-JunctionTarget($item) {
    try { $t = @($item.Target) | Select-Object -First 1; if ($t) { return [string]$t } } catch {}
    return $null
}

function Merge-OrgFolder([string]$src, [string]$master) {
    $n = 0
    foreach ($f in Get-ChildItem -LiteralPath $src -Force) {
        $dest = Join-Path $master $f.Name
        if ($f.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $dest)) { Copy-Item -LiteralPath $f.FullName -Destination $dest -Recurse -Force }
            continue
        }
        if ($f.Name -like 'local_*.json') {
            $sid = $f.BaseName.Substring(6)
            if (Test-Path -LiteralPath (Join-Path $master "deleted_$sid")) { continue }   # deleted elsewhere
            if (-not (Test-Path -LiteralPath $dest) -or $f.LastWriteTimeUtc -gt (Get-Item -LiteralPath $dest).LastWriteTimeUtc) {
                Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
                $n++
            }
        } elseif (-not (Test-Path -LiteralPath $dest)) {
            Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
        }
    }
    return $n
}

function New-OrgJunction([string]$path, [string]$master) {
    New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
    New-Item -ItemType Junction -Path $path -Target $master | Out-Null
}

function Invoke-Sync {
    Assert-ClaudeClosed
    if (-not (Test-Path -LiteralPath $SessionsRoot)) {
        Write-Step 'No Claude Code sessions yet (open the Code tab once); nothing to sync.'
        return $null
    }
    $orgs = @(Get-ChildItem -LiteralPath $SessionsRoot -Directory | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory })
    $real = @($orgs | Where-Object { -not (Test-Reparse $_) })
    if ($real.Count -eq 0) {
        Write-Step 'No session folders to sync yet.'
        return $null
    }

    # Master: keep the one used last time if still there, else the real folder
    # with the most sessions.
    $master = Get-StateValue 'master'
    if (-not ($master -and ($real | Where-Object { $_.FullName -eq $master }))) {
        $master = ($real | Sort-Object `
            @{ Expression = { @(Get-ChildItem -LiteralPath $_.FullName -Filter 'local_*.json').Count }; Descending = $true },
            @{ Expression = { $_.LastWriteTime }; Descending = $true } | Select-Object -First 1).FullName
        Set-StateValue 'master' $master
    }

    $toMerge = @($real | Where-Object { $_.FullName -ne $master })
    $badLinks = @($orgs | Where-Object { (Test-Reparse $_) -and ((Get-JunctionTarget $_) -ne $master) })

    if ($toMerge.Count -gt 0) {
        $bak = Join-Path $BackupsDir (Get-Date -Format 'yyyyMMdd-HHmmss')
        foreach ($o in $toMerge) {
            New-Item -ItemType Directory -Force -Path (Join-Path $bak $o.Parent.Name) | Out-Null
            Copy-Item -LiteralPath $o.FullName -Destination (Join-Path $bak "$($o.Parent.Name)\$($o.Name)") -Recurse -Force
        }
        Copy-Item -LiteralPath $master -Destination (Join-Path $bak 'master') -Recurse -Force
        Write-Step "Backup of session folders: $bak"
        Get-ChildItem -LiteralPath $BackupsDir -Directory | Sort-Object Name -Descending |
            Select-Object -Skip $KeepBackups | Remove-Item -Recurse -Force
    }

    foreach ($o in $toMerge) {
        $n = Merge-OrgFolder $o.FullName $master
        Remove-Item -LiteralPath $o.FullName -Recurse -Force
        New-OrgJunction $o.FullName $master
        Write-Step "Linked $($o.Parent.Name.Substring(0,8))\$($o.Name.Substring(0,8)) ($n sessions merged)"
    }
    foreach ($o in $badLinks) {
        [IO.Directory]::Delete($o.FullName, $false)     # removes the junction only
        New-OrgJunction $o.FullName $master
        Write-Step "Re-pointed link $($o.Parent.Name.Substring(0,8))\$($o.Name.Substring(0,8))"
    }

    # Pre-link folders for saved accounts so a freshly added account shares
    # history the moment its Code tab opens.
    foreach ($p in Get-Profiles) {
        if ($p.Account -and $p.Org) {
            $path = Join-Path (Join-Path $SessionsRoot $p.Account) $p.Org
            if (-not (Test-Path -LiteralPath $path)) {
                New-OrgJunction $path $master
                Write-Step "Pre-linked session folder for '$($p.Name)'"
            }
        }
    }

    $count = @(Get-ChildItem -LiteralPath $master -Filter 'local_*.json').Count
    Write-Step "Sessions in sync: $count shared across all accounts"
    return $master
}

# ------------------------------------------------------------- commands ---

function Show-Profiles {
    $id = Get-CurrentIdentity
    $profiles = @(Get-Profiles)
    $current = Find-ProfileForAccount $id.Account
    Write-Host ''
    if ($id.Account) {
        $label = if ($current) { "'$($current.Name)'" } else { '(not saved yet)' }
        Write-Host "Signed in now: $label  account $(Get-ShortId $id.Account)" -ForegroundColor Cyan
    } else {
        Write-Host 'Signed in now: nobody' -ForegroundColor Cyan
    }
    if ($profiles.Count -eq 0) {
        Write-Host '  No saved accounts yet.' -ForegroundColor DarkGray
        return $profiles
    }
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $p = $profiles[$i]
        $mark = if ($current -and $current.Name -eq $p.Name) { '  <- signed in' } else { '' }
        Write-Host ("  {0}) {1,-24} account {2}{3}" -f ($i + 1), $p.Name, (Get-ShortId $p.Account), $mark)
    }
    return $profiles
}

function Invoke-Switch([string]$name) {
    $target = Get-Profile $name
    if (-not $target) { throw "No saved account named '$name'. Run 'ClaudeSyncer.bat list' to see them." }
    Write-Host "`nSwitching to '$name'..." -ForegroundColor Yellow
    Stop-Claude
    $outgoing = Save-Outgoing
    $target = Get-Profile $name     # re-read (it may just have been refreshed)
    if ($outgoing -ne $name) { Set-AuthState $target.Dir }
    Set-StateValue 'active' $name
    [void](Invoke-Sync)
    Start-Claude
    Write-Host "Done. Claude Desktop is now signed in as '$name'." -ForegroundColor Green
}

function Invoke-Add([string]$name) {
    Write-Host "`nAdd a Claude account" -ForegroundColor Yellow
    Stop-Claude
    $previous = Save-Outgoing
    if (-not $previous) { $previous = Get-StateValue 'active' }

    Set-AuthState $null
    $before = Get-Date
    Start-Claude
    Write-Host ''
    Write-Host '  Claude Desktop is open and signed out.' -ForegroundColor White
    Write-Host '  1. Click "Continue with Google" (or use email) in the Claude window.' -ForegroundColor White
    Write-Host '  2. Pick the Google account to add in your browser and allow it to open Claude.' -ForegroundColor White
    Write-Host '  This window carries on by itself once you are signed in.' -ForegroundColor White
    Write-Host '  Press Enter if it does not, or Esc to cancel.' -ForegroundColor DarkGray

    $id = $null; $cancel = $false; $detectedAt = $null
    while ($true) {
        Start-Sleep -Milliseconds 1000
        if (-not [Console]::IsInputRedirected -and [Console]::KeyAvailable) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq 'Escape') { $cancel = $true; break }
            if ($k.Key -eq 'Enter')  { break }
        }
        $cur = Get-CurrentIdentity
        if ($cur.Account -and -not $detectedAt) {
            $detectedAt = Get-Date
            Write-Host "  Signed in (account $(Get-ShortId $cur.Account)). Finishing setup..." -ForegroundColor Green
        }
        # Give Claude a few seconds after sign-in to store its tokens and org.
        if ($detectedAt -and ($cur.HasToken -and $cur.Org) -and ((Get-Date) - $detectedAt).TotalSeconds -ge 5) { break }
        if ($detectedAt -and ((Get-Date) - $detectedAt).TotalSeconds -ge 30) { break }
        if (((Get-Date) - $before).TotalMinutes -ge 20) { Write-Host '  Timed out waiting for sign-in.' -ForegroundColor Yellow; $cancel = $true; break }
    }

    Stop-Claude
    $id = Get-CurrentIdentity
    if ($cancel -or -not $id.Account) {
        Write-Host '  No new sign-in was saved.' -ForegroundColor Yellow
        $back = if ($previous) { Get-Profile $previous }
        if ($back) { Set-AuthState $back.Dir; Write-Step "Restored '$($back.Name)'" }
        Start-Claude
        return
    }

    $existing = Find-ProfileForAccount $id.Account
    if ($existing) {
        Write-Host "  That account is already saved as '$($existing.Name)'; updating it." -ForegroundColor Yellow
        $name = $existing.Name
    } else {
        $name = ConvertTo-ProfileName $name
        if (-not $name -or (Get-Profile $name)) {
            $name = Read-ProfileName 'Name for this account' "Account-$(Get-ShortId $id.Account)"
            while (Get-Profile $name) { $name = Read-ProfileName "'$name' is taken. Name for this account" "Account-$(Get-ShortId $id.Account)" }
        }
    }
    Save-CurrentToProfile $name
    Set-StateValue 'active' $name
    [void](Invoke-Sync)
    Start-Claude
    Write-Host "Done. '$name' is saved; switch accounts any time with ClaudeSyncer." -ForegroundColor Green
}

function Invoke-SaveCurrent([string]$name) {
    $id = Get-CurrentIdentity
    if (-not $id.Account) { throw 'Nobody is signed in to Claude Desktop right now.' }
    $existing = Find-ProfileForAccount $id.Account
    $name = ConvertTo-ProfileName $name
    if (-not $name) {
        $default = if ($existing) { $existing.Name } else { "Account-$(Get-ShortId $id.Account)" }
        $name = Read-ProfileName 'Name for the account signed in now' $default
    }
    $clash = Get-Profile $name
    if ($clash -and $clash.Account -and $clash.Account -ne $id.Account) {
        throw "'$name' is already used by a different account. Pick another name."
    }
    $wasRunning = [bool](Get-ClaudeProcs)
    Stop-Claude
    if ($existing -and $existing.Name -ne $name) { Remove-Item -LiteralPath $existing.Dir -Recurse -Force }
    Save-CurrentToProfile $name
    Set-StateValue 'active' $name
    [void](Invoke-Sync)
    if ($wasRunning) { Start-Claude }
}

function Invoke-Rename([string]$old, [string]$new) {
    $p = Get-Profile $old
    if (-not $p) { throw "No saved account named '$old'." }
    $new = ConvertTo-ProfileName $new
    if (-not $new) { throw 'The new name is empty.' }
    if (Get-Profile $new) { throw "'$new' already exists." }
    Rename-Item -LiteralPath $p.Dir -NewName $new
    if ((Get-StateValue 'active') -eq $old) { Set-StateValue 'active' $new }
    Write-Step "Renamed '$old' to '$new' (re-create desktop shortcuts if you use them)"
}

function Invoke-Remove([string]$name) {
    $p = Get-Profile $name
    if (-not $p) { throw "No saved account named '$name'." }
    Remove-Item -LiteralPath $p.Dir -Recurse -Force
    if ((Get-StateValue 'active') -eq $name) { Set-StateValue 'active' $null }
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) "Claude - $name.lnk"
    if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force }
    Write-Step "Forgot '$name'. (Claude itself stays signed in to whichever account is active.)"
}

function Invoke-Shortcuts {
    $profiles = @(Get-Profiles)
    if ($profiles.Count -eq 0) { Write-Host 'No saved accounts yet.' -ForegroundColor Yellow; return }
    $desk = [Environment]::GetFolderPath('Desktop')
    $ws = New-Object -ComObject WScript.Shell
    $icon = $null
    foreach ($c in @((Get-StateValue 'lastExe'), (Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'))) {
        if ($c -and (Test-Path -LiteralPath $c)) { $icon = $c; break }
    }
    foreach ($p in $profiles) {
        $lnk = $ws.CreateShortcut((Join-Path $desk "Claude - $($p.Name).lnk"))
        $lnk.TargetPath = $env:ComSpec
        $lnk.Arguments = "/c `"`"$Self`" switch `"$($p.Name)`"`""
        $lnk.WorkingDirectory = Split-Path $Self
        $lnk.Description = "Open Claude Desktop as $($p.Name) (ClaudeSyncer)"
        if ($icon) { $lnk.IconLocation = "$icon,0" }
        $lnk.Save()
        Write-Step "Desktop shortcut: Claude - $($p.Name)"
    }
    Write-Host '  Keep ClaudeSyncer.bat where it is; the shortcuts point to it.' -ForegroundColor DarkGray
}

function Select-Profile([string]$prompt) {
    $profiles = @(Get-Profiles)
    if ($profiles.Count -eq 0) { Write-Host 'No saved accounts yet.' -ForegroundColor Yellow; return $null }
    $v = Read-Host $prompt
    if ($v -match '^\d+$' -and [int]$v -ge 1 -and [int]$v -le $profiles.Count) { return $profiles[[int]$v - 1].Name }
    $p = Get-Profile (ConvertTo-ProfileName $v)
    if ($p) { return $p.Name }
    if ($v) { Write-Host "No account '$v'." -ForegroundColor Yellow }
    return $null
}

function Show-Menu {
    while ($true) {
        Clear-Host
        Write-Host 'ClaudeSyncer - Claude Desktop accounts' -ForegroundColor Yellow
        Write-Host "Data folder: $DataRoot" -ForegroundColor DarkGray
        $profiles = @(Show-Profiles)
        Write-Host ''
        Write-Host '  [number] Switch to that account (sessions sync automatically)'
        Write-Host '  A  Add an account (sign in with Google or email)'
        Write-Host '  S  Save the account signed in now'
        Write-Host '  R  Rename an account      D  Delete a saved account'
        Write-Host '  Y  Sync sessions now      C  Create desktop shortcuts'
        Write-Host '  Q  Quit'
        $choice = (Read-Host "`nChoice").Trim()
        if (-not $choice) { continue }
        try {
            if ($choice -match '^\d+$') {
                $i = [int]$choice
                if ($i -ge 1 -and $i -le $profiles.Count) { Invoke-Switch $profiles[$i - 1].Name }
                else { Write-Host 'No such number.' -ForegroundColor Yellow }
            } else {
                switch ($choice.ToUpper()) {
                    'A' { Invoke-Add '' }
                    'S' { Invoke-SaveCurrent '' }
                    'R' { $n = Select-Profile 'Account to rename (number or name)'; if ($n) { Invoke-Rename $n (Read-Host 'New name') } }
                    'D' { $n = Select-Profile 'Account to delete (number or name)'
                          if ($n -and (Read-Host "Forget '$n'? (y/N)") -match '^[yY]') { Invoke-Remove $n } }
                    'Y' { $run = [bool](Get-ClaudeProcs); Stop-Claude; [void](Invoke-Sync); if ($run) { Start-Claude } }
                    'C' { Invoke-Shortcuts }
                    'Q' { return }
                    default { Write-Host 'Unknown choice.' -ForegroundColor Yellow }
                }
            }
        } catch {
            Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        }
        Read-Host "`nPress Enter to continue" | Out-Null
    }
}

# ----------------------------------------------------------------- main ---

try {
    New-Item -ItemType Directory -Force -Path $ProfilesDir | Out-Null
    switch ($Cmd) {
        ''          { Show-Menu }
        'menu'      { Show-Menu }
        'list'      { [void](Show-Profiles) }
        'add'       { Invoke-Add $CmdArg }
        'switch'    { if (-not $CmdArg) { throw 'Usage: ClaudeSyncer.bat switch <name>' }; Invoke-Switch (ConvertTo-ProfileName $CmdArg) }
        'save'      { Invoke-SaveCurrent $CmdArg }
        'rename'    { if (-not $CmdArg) { throw 'Usage: ClaudeSyncer.bat rename <old> (asks for the new name)' }
                      Invoke-Rename (ConvertTo-ProfileName $CmdArg) (Read-Host 'New name') }
        'remove'    { if (-not $CmdArg) { throw 'Usage: ClaudeSyncer.bat remove <name>' }; Invoke-Remove (ConvertTo-ProfileName $CmdArg) }
        'sync'      { $run = [bool](Get-ClaudeProcs); Stop-Claude; [void](Invoke-Sync); if ($run) { Start-Claude } }
        'shortcuts' { Invoke-Shortcuts }
        default     { throw "Unknown command '$Cmd'. Commands: list, add, switch, save, rename, remove, sync, shortcuts" }
    }
    exit 0
} catch {
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
