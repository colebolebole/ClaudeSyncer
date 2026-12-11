<# :
@echo off
title ClaudeSyncer - Claude Desktop Session Linker & Sync
echo Closing Claude Desktop...
taskkill /F /IM Claude.exe /T >nul 2>&1
echo Running ClaudeSyncer automatic merge and folder linker...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([System.IO.File]::ReadAllText('%~f0'))"
echo.
pause
exit /b
#>

Start-Sleep -Seconds 2

# 1. Auto-detect claude-code-sessions root directory (MSIX or Standard installer)
$possibleRoots = @()

$msixRoot = "$env:LOCALAPPDATA\Claude-Data"
if (Test-Path $msixRoot) {
    $possibleRoots += Get-ChildItem -Path $msixRoot -Directory | ForEach-Object {
        Join-Path $_.FullName "claude-code-sessions"
    } | Where-Object { Test-Path $_ }
}

$stdRoot = "$env:APPDATA\Claude\claude-code-sessions"
if (Test-Path $stdRoot) {
    $possibleRoots += $stdRoot
}

$msixLegacyRoot = "$env:LOCALAPPDATA\Packages"
if (Test-Path $msixLegacyRoot) {
    $possibleRoots += Get-ChildItem -Path $msixLegacyRoot -Filter "Claude_*" -Directory | ForEach-Object {
        Join-Path $_.FullName "LocalCache\Roaming\Claude\claude-code-sessions"
    } | Where-Object { Test-Path $_ }
}

$base = $possibleRoots | Select-Object -First 1

if (-not $base -or -not (Test-Path $base)) {
    Write-Host "Could not find a Claude Desktop claude-code-sessions directory." -ForegroundColor Red
    Write-Host "Make sure Claude Desktop is installed and you have opened the Code tab at least once." -ForegroundColor Yellow
    exit 1
}

Write-Host "Detected sessions root: $base" -ForegroundColor Cyan

# 2. Discover all account/org folders and pick the best master folder
$orgFolders = @()
Get-ChildItem -Path $base -Directory | ForEach-Object {
    $acc = $_
    Get-ChildItem -Path $acc.FullName -Directory | ForEach-Object {
        $orgFolders += $_
    }
}

if ($orgFolders.Count -eq 0) {
    Write-Host "No account/organization folders found inside $base." -ForegroundColor Red
    Write-Host "Open the Code tab in Claude Desktop first so it creates your workspace folders." -ForegroundColor Yellow
    exit 1
}

# Prefer a real (non-junction) folder with the most local_*.json session files as master
$masterObj = $orgFolders |
    Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
    Sort-Object @{ Expression = { (Get-ChildItem -Path $_.FullName -Filter "local_*.json" -ErrorAction SilentlyContinue).Count }; Descending = $true },
                @{ Expression = { $_.LastWriteTime }; Descending = $true } |
    Select-Object -First 1

if (-not $masterObj) {
    $masterObj = $orgFolders | Select-Object -First 1
}

$master = $masterObj.FullName
Write-Host "Using master workspace: $($masterObj.Parent.Name)\$($masterObj.Name)" -ForegroundColor Cyan

# 3. Create a timestamped safety backup on Desktop
$bak = "$env:USERPROFILE\Desktop\ClaudeSyncer-Backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
Copy-Item -Path $base -Destination $bak -Recurse -Force
Write-Host "Backup saved to: $bak" -ForegroundColor Cyan

# 4. Merge any unique local_*.json files into the master folder
Get-ChildItem -Path $base -Filter "local_*.json" -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $dest = Join-Path $master $_.Name
    if (-not (Test-Path $dest)) {
        Copy-Item -Path $_.FullName -Destination $dest -Force
    }
}

# 5. Link all other account/org folders to the master folder via Directory Junctions
foreach ($org in $orgFolders) {
    if ($org.FullName -ne $master) {
        $label = "$($org.Parent.Name)\$($org.Name)"
        if ($org.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Write-Host "Already linked: $label" -ForegroundColor DarkGray
        } else {
            Remove-Item -Path $org.FullName -Recurse -Force
            New-Item -ItemType Junction -Path $org.FullName -Target $master | Out-Null
            Write-Host "Newly linked:   $label -> Master" -ForegroundColor Green
        }
    }
}

$count = (Get-ChildItem -Path $master -Filter "local_*.json" -ErrorAction SilentlyContinue).Count
Write-Host "`nSuccess! $count total sessions are now synced across all accounts and organizations." -ForegroundColor Yellow
