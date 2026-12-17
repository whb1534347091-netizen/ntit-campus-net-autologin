Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$vbsPath = Join-Path $scriptDir 'run-hidden.vbs'
$taskName = 'NTIT-CampusNet-AutoLogin'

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
    $trigger.Delay = 'PT3S'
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
