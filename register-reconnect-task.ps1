[CmdletBinding()]
param(
    [switch]$SystemBoot,
    [string]$ScriptDirOverride = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$vbsPath = Join-Path $scriptDir 'run-hidden.vbs'
$bootDir = Join-Path $env:ProgramData 'NTIT-AutoLogin'
$bootConfigPath = Join-Path $bootDir 'boot-config.json'
$taskName = 'NTIT-CampusNet-AutoLogin'

$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)

$useSystemBoot = [bool]$SystemBoot -or ($isAdmin -and (Test-Path -LiteralPath $bootConfigPath))

if ($useSystemBoot) {
    $targetDir = if (-not [string]::IsNullOrWhiteSpace($ScriptDirOverride)) { $ScriptDirOverride } else { $bootDir }
    $bootScriptPath = Join-Path $targetDir 'campus-login.ps1'
    if (-not (Test-Path -LiteralPath $bootScriptPath)) {
        Write-Host "[错误] 未找到开机即连脚本: $bootScriptPath" -ForegroundColor Red
        Write-Host '       请先运行 setup.cmd 选择「开机即连模式」。' -ForegroundColor Yellow
        exit 1
    }

    if (-not $isAdmin) {
        Write-Host '[提示] 注册 SYSTEM 开机即连计划任务需要管理员权限。' -ForegroundColor Yellow
        Write-Host '       请右键 register-reconnect-task.cmd 选择「以管理员身份运行」。' -ForegroundColor Yellow
        exit 1
    }

    try {
        $service = New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $rootFolder = $service.GetFolder('\')

        $taskDef = $service.NewTask(0)
        $taskDef.RegistrationInfo.Description = '南通理工学院有线校园网开机即连/唤醒/插拔网线自动认证登录（SYSTEM）'
        $taskDef.RegistrationInfo.Author = 'NTIT-AutoLogin'

        $taskDef.Principal.UserId = 'NT AUTHORITY\SYSTEM'
        $taskDef.Principal.LogonType = 5
        $taskDef.Principal.RunLevel = 1

        $taskDef.Settings.Enabled = $true
        $taskDef.Settings.DisallowStartIfOnBatteries = $false
        $taskDef.Settings.StopIfGoingOnBatteries = $false
        $taskDef.Settings.StartWhenAvailable = $true
        $taskDef.Settings.MultipleInstances = 2
        $taskDef.Settings.ExecutionTimeLimit = 'PT5M'

        $bootTrigger = $taskDef.Triggers.Create(8)
        $bootTrigger.Id = 'SystemBootTrigger'
        $bootTrigger.Delay = 'PT1S'
        $bootTrigger.Enabled = $true

        $netTrigger = $taskDef.Triggers.Create(0)
        $netTrigger.Id = 'NetworkProfileConnectedTrigger'
        $netTrigger.Subscription = "<QueryList><Query Id='0' Path='Microsoft-Windows-NetworkProfile/Operational'><Select Path='Microsoft-Windows-NetworkProfile/Operational'>*[System[Provider[@Name='Microsoft-Windows-NetworkProfile'] and EventID=10000]]</Select></Query></QueryList>"
        $netTrigger.Delay = 'PT1S'
        $netTrigger.Enabled = $true

        $wakeTrigger = $taskDef.Triggers.Create(0)
        $wakeTrigger.Id = 'SystemWakeResumeTrigger'
        $wakeTrigger.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"
        $wakeTrigger.Delay = 'PT1S'
        $wakeTrigger.Enabled = $true

        $action = $taskDef.Actions.Create(0)
        $action.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $action.Arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$bootScriptPath`" -MaxWaitSeconds 90"
        $action.WorkingDirectory = $targetDir

        $null = $rootFolder.RegisterTaskDefinition($taskName, $taskDef, 6, 'SYSTEM', $null, 5)
        Write-Host "[成功] 已注册 SYSTEM 开机即连计划任务: $taskName（含开机/网络连通/休眠唤醒三触发器）" -ForegroundColor Green
        exit 0
    } catch {
        Write-Host "[错误] 注册 SYSTEM 计划任务失败: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

if (-not (Test-Path -LiteralPath $vbsPath)) {
    Write-Host "[错误] 未找到文件: $vbsPath" -ForegroundColor Red
    exit 1
}

try {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $rootFolder = $service.GetFolder('\')

    $taskDef = $service.NewTask(0)
    $taskDef.RegistrationInfo.Description = '南通理工学院有线校园网休眠唤醒及重新连接时自动认证登录'
    $taskDef.RegistrationInfo.Author = "$env:USERDOMAIN\$env:USERNAME"

    $taskDef.Principal.UserId = "$env:USERDOMAIN\$env:USERNAME"
    $taskDef.Principal.LogonType = 3
    $taskDef.Principal.RunLevel = 0

    $taskDef.Settings.Enabled = $true
    $taskDef.Settings.DisallowStartIfOnBatteries = $false
    $taskDef.Settings.StopIfGoingOnBatteries = $false
    $taskDef.Settings.StartWhenAvailable = $true
    $taskDef.Settings.MultipleInstances = 2
    $taskDef.Settings.ExecutionTimeLimit = 'PT5M'

    $trigger = $taskDef.Triggers.Create(0)
    $trigger.Id = 'NetworkProfileConnectedTrigger'
    $trigger.Subscription = "<QueryList><Query Id='0' Path='Microsoft-Windows-NetworkProfile/Operational'><Select Path='Microsoft-Windows-NetworkProfile/Operational'>*[System[Provider[@Name='Microsoft-Windows-NetworkProfile'] and EventID=10000]]</Select></Query></QueryList>"
    $trigger.Delay = 'PT1S'
    $trigger.Enabled = $true

    $action = $taskDef.Actions.Create(0)
    $action.Path = Join-Path $env:SystemRoot 'System32\wscript.exe'
    $action.Arguments = "//B `"$vbsPath`""
    $action.WorkingDirectory = $scriptDir

    $null = $rootFolder.RegisterTaskDefinition($taskName, $taskDef, 6, $null, $null, 3)
    Write-Host "[成功] 已注册断线/唤醒自动重连计划任务: $taskName" -ForegroundColor Green
    exit 0
} catch {
    Write-Host "[提示] 未能注册网络事件触发的计划任务: $($_.Exception.Message)" -ForegroundColor Yellow
    Write-Host '       如需开启“休眠唤醒/插拔网线自动重连”，请右键 register-reconnect-task.cmd 选择「以管理员身份运行」。' -ForegroundColor Yellow
    Write-Host '       不影响开机启动项的自动登录功能。' -ForegroundColor Yellow
    exit 1
}
