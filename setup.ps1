[CmdletBinding()]
param(
    [ValidateSet('', 'Boot', 'User')]
    [string]$InstallMode = '',
    [string]$LegacyConfigPath = '',
    [string]$OldStartupShortcutPath = '',
    [switch]$PauseOnExit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$loginScriptPath = Join-Path $scriptDir 'campus-login.ps1'
$taskScriptPath = Join-Path $scriptDir 'register-reconnect-task.ps1'
$vbsPath = Join-Path $scriptDir 'run-hidden.vbs'
$userAppDataDir = Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin'
$userConfigPath = Join-Path $userAppDataDir 'config.clixml'
$bootDir = Join-Path $env:ProgramData 'NTIT-AutoLogin'
$bootConfigPath = Join-Path $bootDir 'boot-config.json'
$bootScriptPath = Join-Path $bootDir 'campus-login.ps1'
$bootLogPath = Join-Path $bootDir 'autologin.log'
$taskName = 'NTIT-CampusNet-AutoLogin'

. $loginScriptPath

function Read-CampusCredentialsInteractive {
    $inputUser = ''
    while ([string]::IsNullOrWhiteSpace($inputUser)) {
        $rawUser = Read-Host '请输入校园网账号（学号/工号）'
        if (-not [string]::IsNullOrWhiteSpace($rawUser)) {
            $inputUser = $rawUser.Trim()
        } else {
            Write-Host '[提示] 账号不能为空，请重新输入。' -ForegroundColor Yellow
        }
    }

    $inputSecPwd = $null
    while ($null -eq $inputSecPwd -or $inputSecPwd.Length -eq 0) {
        $inputSecPwd = Read-Host '请输入校园网登录密码（输入时不会显示）' -AsSecureString
        if ($null -eq $inputSecPwd -or $inputSecPwd.Length -eq 0) {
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

    $selectedService = ''
    while ([string]::IsNullOrEmpty($selectedService)) {
        $rawChoice = Read-Host '请输入编号 [1-5]'
        $choice = if ($null -eq $rawChoice) { '' } else { $rawChoice.Trim() }
        if ($serviceMap.ContainsKey($choice)) {
            $selectedService = $serviceMap[$choice]
        } elseif ($choice -eq '5') {
            $customService = Read-Host '请输入完整服务名称（需与校园网登录页下拉框一致）'
            if (-not [string]::IsNullOrWhiteSpace($customService)) {
                $selectedService = $customService.Trim()
            } else {
                Write-Host '[提示] 服务名称不能为空，请重新输入。' -ForegroundColor Yellow
            }
        } else {
            Write-Host '[提示] 请输入 1、2、3、4 或 5。' -ForegroundColor Yellow
        }
    }

    Write-Host ''
    $inputSecOpPwd = Read-Host '如所选运营商需要单独的运营商密码请在此输入（不需要请直接回车跳过）' -AsSecureString

    return @{
        Username              = $inputUser
        PasswordSecure        = $inputSecPwd
        PlainPassword         = ConvertFrom-SecureStringPlain -Sec $inputSecPwd
        Service               = $selectedService
        OperatorUserId        = ''
        OperatorPwdSecure     = $inputSecOpPwd
        OperatorPlainPassword = ConvertFrom-SecureStringPlain -Sec $inputSecOpPwd
    }
}

function Finish-Setup {
    param([int]$Code = 0)
    if ($PauseOnExit) {
        Write-Host ''
        $null = Read-Host '按回车键关闭窗口'
    }
    exit $Code
}

Write-Host '================================================' -ForegroundColor Cyan
Write-Host '   南通理工学院校园网（有线）自动登录配置向导   ' -ForegroundColor Cyan
Write-Host '================================================' -ForegroundColor Cyan
Write-Host ''

if ([string]::IsNullOrEmpty($InstallMode)) {
    Write-Host '请选择安装模式：'
    Write-Host '  [1] 开机即连模式（推荐：系统启动后无需登录 Windows 即可自动联网，兼容休眠/快速启动，需管理员权限）'
    Write-Host '  [2] 登录后连接模式（免管理员权限，仅在登录 Windows 桌面后自动联网）'
    Write-Host ''
    while ([string]::IsNullOrEmpty($InstallMode)) {
        $rawMode = Read-Host '请输入编号 [1-2，直接回车默认 1]'
        $modeChoice = if ([string]::IsNullOrWhiteSpace($rawMode)) { '1' } else { $rawMode.Trim() }
        if ($modeChoice -eq '1') {
            $InstallMode = 'Boot'
        } elseif ($modeChoice -eq '2') {
            $InstallMode = 'User'
        } else {
            Write-Host '[提示] 请输入 1 或 2。' -ForegroundColor Yellow
        }
    }
    Write-Host ''
}

if ($InstallMode -eq 'Boot') {
    if (-not (Test-IsAdministrator)) {
        $legacyCfg = $userConfigPath
        $oldLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'NTIT校园网自动登录.lnk'
        $selfScript = $MyInvocation.MyCommand.Path
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$selfScript`" -InstallMode Boot -LegacyConfigPath `"$legacyCfg`" -OldStartupShortcutPath `"$oldLnk`" -PauseOnExit"
        Write-Host '正在请求管理员权限（请在弹出的 UAC 窗口中点击“是”）...' -ForegroundColor Cyan
        try {
            $proc = Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $argLine -Wait -PassThru
            exit $proc.ExitCode
        } catch {
            Write-Host "[提示] 已取消管理员授权或无法提权: $($_.Exception.Message)" -ForegroundColor Yellow
            Write-Host '       未更改现有配置。' -ForegroundColor Yellow
            exit 1
        }
    }

    $creds = $null
    $candidateLegacy = if (-not [string]::IsNullOrWhiteSpace($LegacyConfigPath)) { $LegacyConfigPath } else { $userConfigPath }
    if (Test-Path -LiteralPath $candidateLegacy) {
        try {
            $loaded = Load-AutoLoginConfig -Path $candidateLegacy
            if (-not [string]::IsNullOrWhiteSpace($loaded.Username) -and -not [string]::IsNullOrEmpty($loaded.PlainPassword)) {
                Write-Host "检测到本机已有校园网配置（账号: $($loaded.Username)，服务: $($loaded.Service)）。" -ForegroundColor Cyan
                $reuseAns = Read-Host '是否直接沿用并升级为「开机即连」模式？[Y/n，直接回车默认 Y]'
                if ([string]::IsNullOrWhiteSpace($reuseAns) -or $reuseAns.Trim() -match '^(?i)y') {
                    $creds = @{
                        Username              = $loaded.Username
                        PlainPassword         = $loaded.PlainPassword
                        Service               = $loaded.Service
                        OperatorUserId        = $loaded.OperatorUserId
                        OperatorPlainPassword = $loaded.OperatorPlainPassword
                    }
                    Write-Host '[已沿用] 将直接迁移现有账号配置。' -ForegroundColor Green
                    Write-Host ''
                }
            }
        } catch {
            Write-Host "[提示] 读取旧配置失败，将改为重新输入: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }

    if ($null -eq $creds) {
        $creds = Read-CampusCredentialsInteractive
    }

    if (-not (Test-Path -LiteralPath $bootDir)) {
        $null = New-Item -Path $bootDir -ItemType Directory -Force
    }

    Copy-Item -LiteralPath $loginScriptPath -Destination $bootScriptPath -Force
    Write-Host "[1/5] 已部署系统级脚本至: $bootScriptPath" -ForegroundColor Green

    $bootConfigObj = [ordered]@{
        Format                     = 'DPAPI-LocalMachine-v1'
        Username                   = $creds.Username
        PasswordProtectedBase64    = Protect-MachineSecret -PlainText $creds.PlainPassword
        Service                    = $creds.Service
        OperatorUserId             = $creds.OperatorUserId
        OperatorPwdProtectedBase64 = Protect-MachineSecret -PlainText $creds.OperatorPlainPassword
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $jsonText = $bootConfigObj | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($bootConfigPath, $jsonText, $utf8NoBom)

    $aclOut = & icacls.exe $bootConfigPath /inheritance:r /grant:r '*S-1-5-18:(F)' '*S-1-5-32-544:(F)' 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "收紧配置文件权限失败 (icacls exit=$LASTEXITCODE): $aclOut"
    }
    Write-Host "[2/5] 已使用 DPAPI(LocalMachine) 加密保存凭据并锁定仅 SYSTEM/Administrators 可读: $bootConfigPath" -ForegroundColor Green

    Write-Host '[3/5] 正在注册 SYSTEM 开机即连计划任务（含开机/网络连通/休眠唤醒三触发器）...' -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $taskScriptPath -SystemBoot
    if ($LASTEXITCODE -ne 0) {
        Write-Host '[错误] 计划任务注册失败，请检查上方提示。' -ForegroundColor Red
        Finish-Setup -Code 1
    }

    $startupCandidates = New-Object 'System.Collections.Generic.List[string]'
    if (-not [string]::IsNullOrWhiteSpace($OldStartupShortcutPath)) {
        $startupCandidates.Add($OldStartupShortcutPath)
    }
    $currentStartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'NTIT校园网自动登录.lnk'
    if (-not $startupCandidates.Contains($currentStartupLnk)) {
        $startupCandidates.Add($currentStartupLnk)
    }
    $removedAny = $false
    foreach ($lnk in $startupCandidates) {
        if (Test-Path -LiteralPath $lnk) {
            Remove-Item -LiteralPath $lnk -Force
            Write-Host "[4/5] 已移除旧版登录后启动快捷方式（避免重复触发）: $lnk" -ForegroundColor Green
            $removedAny = $true
        }
    }
    if (-not $removedAny) {
        Write-Host '[4/5] 无需清理旧版启动项。' -ForegroundColor Green
    }

    Write-Host '[5/5] 正在立即以 SYSTEM 身份试跑一次计划任务...' -ForegroundColor Cyan
    $beforeSize = if (Test-Path -LiteralPath $bootLogPath) { (Get-Item -LiteralPath $bootLogPath).Length } else { -1 }
    $beforeWrite = if (Test-Path -LiteralPath $bootLogPath) { (Get-Item -LiteralPath $bootLogPath).LastWriteTimeUtc } else { [DateTime]::MinValue }

    $runOut = & schtasks.exe /Run /TN $taskName 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[警告] 触发计划任务失败: $runOut" -ForegroundColor Yellow
    } else {
        $updated = $false
        $deadline = (Get-Date).AddSeconds(8)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 500
            if (Test-Path -LiteralPath $bootLogPath) {
                $item = Get-Item -LiteralPath $bootLogPath
                if ($item.Length -ne $beforeSize -or $item.LastWriteTimeUtc -gt $beforeWrite) {
                    $updated = $true
                    break
                }
            }
        }
        Write-Host ''
        if ($updated) {
            Write-Host '--- 最新 SYSTEM 运行日志 ---' -ForegroundColor Cyan
            Get-Content -LiteralPath $bootLogPath -Tail 5 -Encoding UTF8 | ForEach-Object { Write-Host $_ }
        } else {
            Write-Host "[提示] 已触发任务，暂未检测到新日志写入，稍后可查看: $bootLogPath" -ForegroundColor Yellow
        }
    }

    Write-Host ''
    Write-Host '配置完成！以后每次开机（无需输入 Windows 密码登录）、休眠唤醒或插拔网线时，系统都会在后台自动连接校园网。' -ForegroundColor Green
    Write-Host "日志文件位置: $bootLogPath" -ForegroundColor Cyan
    Finish-Setup -Code 0
}

$creds = Read-CampusCredentialsInteractive
if (-not (Test-Path -LiteralPath $userAppDataDir)) {
    $null = New-Item -Path $userAppDataDir -ItemType Directory -Force
}

$configObj = [PSCustomObject]@{
    Username       = $creds.Username
    Password       = $creds.PasswordSecure
    Service        = $creds.Service
    OperatorUserId = ''
    OperatorPwd    = $creds.OperatorPwdSecure
}

$configObj | Export-Clixml -LiteralPath $userConfigPath -Force
Write-Host ''
Write-Host "[1/3] 账号配置已使用 Windows DPAPI 加密保存至: $userConfigPath" -ForegroundColor Green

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
    Write-Host '配置完成！以后每次登录 Windows 桌面后都会静默自动验证。' -ForegroundColor Green
} else {
    Write-Host "配置已保存，但本次测试返回退出码 $testExit，请查看上方提示或日志: $userAppDataDir\autologin.log" -ForegroundColor Yellow
}
Finish-Setup -Code $testExit
