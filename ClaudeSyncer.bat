<# :
@echo off
title Claude Desktop Session Linker & Sync
echo Closing Claude Desktop...
taskkill /F /IM Claude.exe /T >nul 2>&1
echo Running automatic merge and folder linker...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([System.IO.File]::ReadAllText('%~f0'))"
echo.
pause
exit /b
#>

Start-Sleep -Seconds 2

$base = "C:\Users\cole\AppData\Local\Claude-Data\claude_pzs8sxrjxfjjc\claude-code-sessions"
$master = "$base\a76967a8-8a61-428b-bb50-908a88c06322\d172443e-74c0-449d-9d65-f1dbc6b66985"

if (-not (Test-Path $master)) {
    Write-Host "Master folder not found at: $master" -ForegroundColor Red
    exit 1
}

$bak = "$env:USERPROFILE\Desktop\Claude-Sessions-Backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
Copy-Item -Path $base -Destination $bak -Recurse -Force
Write-Host "Backup saved to: $bak" -ForegroundColor Cyan

Get-ChildItem -Path $base -Filter "local_*.json" -Recurse | ForEach-Object {
    $dest = Join-Path $master $_.Name
    if (-not (Test-Path $dest)) {
        Copy-Item -Path $_.FullName -Destination $dest -Force
    }
}

Get-ChildItem -Path $base -Directory | ForEach-Object {
    $acc = $_
    Get-ChildItem -Path $acc.FullName -Directory | ForEach-Object {
        $org = $_
        if ($org.FullName -ne $master) {
            if ($org.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                Write-Host "Already linked: $($acc.Name)\$($org.Name)" -ForegroundColor DarkGray
            } else {
                Remove-Item -Path $org.FullName -Recurse -Force
                New-Item -ItemType Junction -Path $org.FullName -Target $master | Out-Null
                Write-Host "Newly linked: $($acc.Name)\$($org.Name) -> Master" -ForegroundColor Green
            }
        }
    }
}

$count = (Get-ChildItem "$master\local_*.json").Count
Write-Host "`nSuccess! $count total sessions are synced across all accounts." -ForegroundColor Yellow
