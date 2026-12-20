[CmdletBinding()]
param(
    [string]$OldStartupShortcutPath = '',
    [string]$OldUserAppDataDir = '',
    [switch]$PauseOnExit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$bootDir = Join-Path $env:ProgramData 'NTIT-AutoLogin'
$userAppDataDir = Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin'
$startupDir = [Environment]::GetFolderPath('Startup')
$shortcutPath = Join-Path $startupDir 'NTIT校园网自动登录.lnk'
$taskName = 'NTIT-CampusNet-AutoLogin'

$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)

$needsAdmin = Test-Path -LiteralPath $bootDir
if (-not $needsAdmin) {
    try {
        $svcCheck = New-Object -ComObject 'Schedule.Service'
        $svcCheck.Connect()
        $tCheck = $svcCheck.GetFolder('\').GetTask($taskName)
        if ($tCheck.Definition.Principal.UserId -match '(?i)SYSTEM') {
            $needsAdmin = $true
        }
    } catch {}
}

if ($needsAdmin -and -not $isAdmin) {
    $selfScript = $MyInvocation.MyCommand.Path
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$selfScript`" -OldStartupShortcutPath `"$shortcutPath`" -OldUserAppDataDir `"$userAppDataDir`" -PauseOnExit"
    Write-Host '检测到系统级「开机即连」配置，正在请求管理员权限以完成卸载...' -ForegroundColor Cyan
    try {
        $proc = Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine -Wait -PassThru
        exit $proc.ExitCode
    } catch {
        Write-Host "[提示] 已取消管理员授权或无法提权: $($_.Exception.Message)" -ForegroundColor Yellow
        exit 1
    }
}

Write-Host '正在卸载南通理工学院校园网自动登录...' -ForegroundColor Cyan

$shortcutTargets = New-Object 'System.Collections.Generic.List[string]'
if (-not [string]::IsNullOrWhiteSpace($OldStartupShortcutPath)) {
    $shortcutTargets.Add($OldStartupShortcutPath)
}
if (-not $shortcutTargets.Contains($shortcutPath)) {
    $shortcutTargets.Add($shortcutPath)
}

foreach ($lnk in $shortcutTargets) {
    if (Test-Path -LiteralPath $lnk) {
        Remove-Item -LiteralPath $lnk -Force
        Write-Host "[已删除] 开机启动快捷方式: $lnk" -ForegroundColor Green
    } else {
        Write-Host "[跳过] 未找到开机启动快捷方式: $lnk"
    }
}

try {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $rootFolder = $service.GetFolder('\')
    $null = $rootFolder.GetTask($taskName)
    $rootFolder.DeleteTask($taskName, 0)
    Write-Host "[已删除] 计划任务: $taskName" -ForegroundColor Green
} catch {
    try {
        $null = & schtasks.exe /Query /TN $taskName 2>$null
        if ($LASTEXITCODE -eq 0) {
            $null = & schtasks.exe /Delete /TN $taskName /F 2>$null
            if ($LASTEXITCODE -eq 0) {
                Write-Host "[已删除] 计划任务: $taskName" -ForegroundColor Green
            } else {
                Write-Host "[提示] 无法删除计划任务 $taskName，请右键 uninstall.cmd 选择「以管理员身份运行」。" -ForegroundColor Yellow
            }
        } else {
            Write-Host "[跳过] 未注册计划任务: $taskName"
        }
    } catch {
        Write-Host "[跳过] 未检测到计划任务 $taskName"
    }
}

if (Test-Path -LiteralPath $bootDir) {
    Remove-Item -LiteralPath $bootDir -Recurse -Force
    Write-Host "[已删除] 系统级开机即连目录与凭据: $bootDir" -ForegroundColor Green
} else {
    Write-Host "[跳过] 未找到系统级配置目录: $bootDir"
}

$userDirs = New-Object 'System.Collections.Generic.List[string]'
if (-not [string]::IsNullOrWhiteSpace($OldUserAppDataDir)) {
    $userDirs.Add($OldUserAppDataDir)
}
if (-not $userDirs.Contains($userAppDataDir)) {
    $userDirs.Add($userAppDataDir)
}

foreach ($dir in $userDirs) {
    if (Test-Path -LiteralPath $dir) {
        Remove-Item -LiteralPath $dir -Recurse -Force
        Write-Host "[已删除] 用户级加密凭据与日志目录: $dir" -ForegroundColor Green
    } else {
        Write-Host "[跳过] 未找到用户级配置目录: $dir"
    }
}

Write-Host ''
Write-Host '卸载清理完成。' -ForegroundColor Green
if ($PauseOnExit) {
    Write-Host ''
    $null = Read-Host '按回车键关闭窗口'
}
