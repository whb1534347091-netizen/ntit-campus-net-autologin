Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDataDir = Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin'
$configPath = Join-Path $appDataDir 'config.clixml'
$vbsPath = Join-Path $scriptDir 'run-hidden.vbs'
$loginScriptPath = Join-Path $scriptDir 'campus-login.ps1'
$taskScriptPath = Join-Path $scriptDir 'register-reconnect-task.ps1'

Write-Host '================================================' -ForegroundColor Cyan
Write-Host '   南通理工学院校园网（有线）自动登录配置向导   ' -ForegroundColor Cyan
Write-Host '================================================' -ForegroundColor Cyan
Write-Host ''

$username = ''
while ([string]::IsNullOrWhiteSpace($username)) {
    $userInput = Read-Host '请输入校园网账号（学号/工号）'
    if (-not [string]::IsNullOrWhiteSpace($userInput)) {
        $username = $userInput.Trim()
    } else {
        Write-Host '[提示] 账号不能为空，请重新输入。' -ForegroundColor Yellow
    }
}

$secPwd = $null
while ($null -eq $secPwd -or $secPwd.Length -eq 0) {
    $secPwd = Read-Host '请输入校园网登录密码（输入时不会显示）' -AsSecureString
    if ($null -eq $secPwd -or $secPwd.Length -eq 0) {
        Write-Host '[提示] 密码不能为空，请重新输入。' -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host '请选择网络服务/运营商：'
Write-Host '  [1] 电信互联网服务'
Write-Host '  [2] 校园网服务'
Write-Host '  [3] 联通互联网服务'
Write-Host '  [4] 移动互联网服务'
Write-Host '  [5] 自定义服务名'

$serviceMap = @{
    '1' = '电信互联网服务'
    '2' = '校园网服务'
    '3' = '联通互联网服务'
    '4' = '移动互联网服务'
}

$service = ''
while ([string]::IsNullOrEmpty($service)) {
    $rawChoice = Read-Host '请输入编号 [1-5]'
    $choice = if ($null -eq $rawChoice) { '' } else { $rawChoice.Trim() }
    if ($serviceMap.ContainsKey($choice)) {
        $service = $serviceMap[$choice]
    } elseif ($choice -eq '5') {
        $customService = Read-Host '请输入完整服务名称（需与校园网登录页下拉框一致）'
        if (-not [string]::IsNullOrWhiteSpace($customService)) {
            $service = $customService.Trim()
        } else {
            Write-Host '[提示] 服务名称不能为空，请重新输入。' -ForegroundColor Yellow
        }
    } else {
        Write-Host '[提示] 请输入 1、2、3、4 或 5。' -ForegroundColor Yellow
    }
}

Write-Host ''
$secOpPwd = Read-Host '如所选运营商需要单独的运营商密码请在此输入（不需要请直接回车跳过）' -AsSecureString

if (-not (Test-Path -LiteralPath $appDataDir)) {
    $null = New-Item -Path $appDataDir -ItemType Directory -Force
}

$configObj = [PSCustomObject]@{
    Username       = $username
    Password       = $secPwd
    Service        = $service
    OperatorUserId = ''
    OperatorPwd    = $secOpPwd
}

$configObj | Export-Clixml -LiteralPath $configPath -Force
Write-Host ''
Write-Host "[1/3] 账号配置已使用 Windows DPAPI 加密保存至: $configPath" -ForegroundColor Green

$startupDir = [Environment]::GetFolderPath('Startup')
$shortcutPath = Join-Path $startupDir 'NTIT校园网自动登录.lnk'
$wshShell = New-Object -ComObject 'WScript.Shell'
$shortcut = $wshShell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
$shortcut.Arguments = "//B `"$vbsPath`""
$shortcut.WorkingDirectory = $scriptDir
$shortcut.Description = '南通理工学院有线校园网开机自动登录'
$shortcut.Save()
Write-Host "[2/3] 已创建开机启动快捷方式: $shortcutPath" -ForegroundColor Green

Write-Host '[3/3] 正在尝试注册断线/休眠唤醒自动重连任务...' -ForegroundColor Cyan
try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $taskScriptPath
} catch {
    Write-Host "[提示] 计划任务注册未完成: $($_.Exception.Message)" -ForegroundColor Yellow
}

Write-Host ''
Write-Host '正在立即测试网络状态/自动登录...' -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $loginScriptPath -VerboseConsole -MaxWaitSeconds 15
$testExit = $LASTEXITCODE
Write-Host ''
if ($testExit -eq 0) {
    Write-Host '配置完成！以后每次开机（以及配置了计划任务后的唤醒/重连）都会静默自动验证。' -ForegroundColor Green
} else {
    Write-Host "配置已保存，但本次测试返回退出码 $testExit，请查看上方提示或日志: $appDataDir\autologin.log" -ForegroundColor Yellow
}
