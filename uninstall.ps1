Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$appDataDir = Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin'
$startupDir = [Environment]::GetFolderPath('Startup')
$shortcutPath = Join-Path $startupDir 'NTIT校园网自动登录.lnk'
$taskName = 'NTIT-CampusNet-AutoLogin'

Write-Host '正在卸载南通理工学院校园网自动登录...' -ForegroundColor Cyan

if (Test-Path -LiteralPath $shortcutPath) {
    Remove-Item -LiteralPath $shortcutPath -Force
    Write-Host "[已删除] 开机启动快捷方式: $shortcutPath" -ForegroundColor Green
} else {
    Write-Host "[跳过] 未找到开机启动快捷方式: $shortcutPath"
}

$taskRemoved = $false
try {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $rootFolder = $service.GetFolder('\')
    $null = $rootFolder.GetTask($taskName)
    $rootFolder.DeleteTask($taskName, 0)
    $taskRemoved = $true
    Write-Host "[已删除] 计划任务: $taskName" -ForegroundColor Green
} catch {
    try {
        $null = & schtasks.exe /Query /TN $taskName 2>$null
        if ($LASTEXITCODE -eq 0) {
            $null = & schtasks.exe /Delete /TN $taskName /F 2>$null
            if ($LASTEXITCODE -eq 0) {
                $taskRemoved = $true
                Write-Host "[已删除] 计划任务: $taskName" -ForegroundColor Green
            } else {
                Write-Host "[提示] 无法删除计划任务 $taskName，可能需要以管理员身份运行 uninstall.cmd。" -ForegroundColor Yellow
            }
        } else {
            Write-Host "[跳过] 未注册计划任务: $taskName"
        }
    } catch {
        Write-Host "[跳过] 未检测到计划任务 $taskName"
    }
}

if (Test-Path -LiteralPath $appDataDir) {
    Remove-Item -LiteralPath $appDataDir -Recurse -Force
    Write-Host "[已删除] 加密凭据与日志目录: $appDataDir" -ForegroundColor Green
} else {
    Write-Host "[跳过] 未找到配置目录: $appDataDir"
}

Write-Host ''
Write-Host '卸载清理完成。' -ForegroundColor Green
