[CmdletBinding()]
param(
    [int]$MaxWaitSeconds = 90,
    [switch]$VerboseConsole,
    [switch]$CheckOnly,
    [string]$ConfigPath = (Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin\config.clixml')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:AppDataDir = Join-Path $env:LOCALAPPDATA 'NTIT-AutoLogin'
$script:LogPath = Join-Path $script:AppDataDir 'autologin.log'

function Write-Log {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO'
    )
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$timestamp] [$Level] $Message"

    if ($VerboseConsole -or $CheckOnly) {
        Write-Host $line
    }

    if ($CheckOnly -and -not (Test-Path -LiteralPath $script:AppDataDir)) {
        return
    }

    try {
        if (-not (Test-Path -LiteralPath $script:AppDataDir)) {
            $null = New-Item -Path $script:AppDataDir -ItemType Directory -Force
        }
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($script:LogPath, $line + [Environment]::NewLine, $utf8NoBom)

        $allLines = [System.IO.File]::ReadAllLines($script:LogPath, $utf8NoBom)
        if ($allLines.Length -gt 240) {
            $trimmed = $allLines[($allLines.Length - 200)..($allLines.Length - 1)]
            [System.IO.File]::WriteAllLines($script:LogPath, $trimmed, $utf8NoBom)
        }
    } catch {
        if ($VerboseConsole) {
            Write-Host "[$timestamp] [WARN] 写入日志失败: $($_.Exception.Message)"
        }
    }
}

function Encode-Twice {
    param(
        [AllowEmptyString()]
        [string]$Value = ''
    )
    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }
    return [System.Uri]::EscapeDataString([System.Uri]::EscapeDataString($Value))
}

function ConvertFrom-SecureStringPlain {
    param(
        [AllowNull()]
        [System.Security.SecureString]$Sec
    )
    if ($null -eq $Sec -or $Sec.Length -eq 0) {
        return ''
    }
    $bstr = [IntPtr]::Zero
    try {
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Sec)
        return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        if ($bstr -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
}

function Invoke-ReverseString {
    param(
        [AllowEmptyString()]
        [string]$Text = ''
    )
    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }
    $chars = $Text.ToCharArray()
    [Array]::Reverse($chars)
    return (-join $chars)
}

function Invoke-RuijieRsaEncrypt {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PlainText,
        [Parameter(Mandatory = $true)]
        [string]$ExponentHex,
        [Parameter(Mandatory = $true)]
        [string]$ModulusHex
    )

    Add-Type -AssemblyName System.Numerics

    $eHexTrim = $ExponentHex.Trim().TrimStart('0')
    if ([string]::IsNullOrEmpty($eHexTrim)) {
        $eHexTrim = '0'
    }
    $mHexTrim = $ModulusHex.Trim().TrimStart('0')
    if ([string]::IsNullOrEmpty($mHexTrim)) {
        throw 'RSA modulus is empty.'
    }

    $e = [System.Numerics.BigInteger]::Parse('0' + $eHexTrim, [System.Globalization.NumberStyles]::AllowHexSpecifier)
    $m = [System.Numerics.BigInteger]::Parse('0' + $mHexTrim, [System.Globalization.NumberStyles]::AllowHexSpecifier)

    $biHighIndex = [int][Math]::Ceiling($mHexTrim.Length / 4.0) - 1
    $chunkSize = 2 * $biHighIndex
    if ($chunkSize -le 0) {
        throw "RSA modulus too small for Ruijie chunked encryption (chunkSize=$chunkSize)."
    }

    $codes = New-Object 'System.Collections.Generic.List[int]'
    foreach ($ch in $PlainText.ToCharArray()) {
        $codes.Add([int]$ch)
    }
    while (($codes.Count % $chunkSize) -ne 0) {
        $codes.Add(0)
    }

    $radix = [System.Numerics.BigInteger]65536
    $blocksHex = New-Object 'System.Collections.Generic.List[string]'

    for ($i = 0; $i -lt $codes.Count; $i += $chunkSize) {
        $block = [System.Numerics.BigInteger]::Zero
        $place = [System.Numerics.BigInteger]::One
        for ($k = $i; $k -lt ($i + $chunkSize); $k += 2) {
            $digit = $codes[$k] + ($codes[$k + 1] -shl 8)
            if ($digit -ne 0) {
                $block = $block + ([System.Numerics.BigInteger]$digit * $place)
            }
            $place = $place * $radix
        }

        $crypt = [System.Numerics.BigInteger]::ModPow($block, $e, $m)
        $hex = $crypt.ToString('x').TrimStart('0')
        if ([string]::IsNullOrEmpty($hex)) {
            $hex = '0'
        }
        $rem = $hex.Length % 4
        if ($rem -ne 0) {
            $hex = ('0' * (4 - $rem)) + $hex
        }
        $blocksHex.Add($hex)
    }

    return ($blocksHex -join ' ')
}

function Invoke-NoProxyHttpRequest {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri,
        [ValidateSet('GET', 'POST')]
        [string]$Method = 'GET',
        [string]$Body = '',
        [int]$TimeoutMs = 5000
    )

    $result = @{
        StatusCode = 0
        Location   = ''
        BodyText   = ''
        Error      = ''
    }

    try {
        [System.Net.HttpWebRequest]$req = [System.Net.WebRequest]::Create($Uri)
        $req.Method = $Method
        $req.Proxy = $null
        $req.AllowAutoRedirect = $false
        $req.Timeout = $TimeoutMs
        $req.ReadWriteTimeout = $TimeoutMs
        $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) NTIT-AutoLogin/1.0'

        if ($Method -eq 'POST') {
            $req.ContentType = 'application/x-www-form-urlencoded; charset=UTF-8'
            $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
            $req.ContentLength = $bodyBytes.Length
            $reqStream = $req.GetRequestStream()
            try {
                $reqStream.Write($bodyBytes, 0, $bodyBytes.Length)
            } finally {
                $reqStream.Dispose()
            }
        }

        $resp = $null
        try {
            $resp = [System.Net.HttpWebResponse]$req.GetResponse()
        } catch [System.Net.WebException] {
            if ($null -ne $_.Exception.Response) {
                $resp = [System.Net.HttpWebResponse]$_.Exception.Response
            } else {
                $result.Error = $_.Exception.Message
                return $result
            }
        }

        try {
            $result.StatusCode = [int]$resp.StatusCode
            $locHeader = $resp.Headers['Location']
            if (-not [string]::IsNullOrEmpty($locHeader)) {
                $result.Location = $locHeader.Trim()
            }

            $respStream = $resp.GetResponseStream()
            if ($null -ne $respStream) {
                $ms = New-Object System.IO.MemoryStream
                try {
                    $respStream.CopyTo($ms)
                    $result.BodyText = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
                } finally {
                    $ms.Dispose()
                    $respStream.Dispose()
                }
            }
        } finally {
            $resp.Dispose()
        }
    } catch {
        $result.Error = $_.Exception.Message
    }

    return $result
}

function Extract-PortalRedirectUrl {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$HttpResult,
        [Parameter(Mandatory = $true)]
        [string]$BaseRequestUri
    )

    $rawTarget = ''
    if (-not [string]::IsNullOrEmpty($HttpResult.Location)) {
        $rawTarget = $HttpResult.Location
    } elseif (-not [string]::IsNullOrEmpty($HttpResult.BodyText)) {
        $body = $HttpResult.BodyText
        $jsRegex = "(?i)(?:top\.self\.location\.href|window\.location(?:\.href)?|location(?:\.href)?)\s*=\s*['""]([^'""]+)['""]"
        $metaRegex = "(?i)<meta[^>]+http-equiv\s*=\s*['""]?refresh['""]?[^>]+content\s*=\s*['""][^'""]*url\s*=\s*([^'"">\s]+)"

        if ($body -match $jsRegex) {
            $rawTarget = $Matches[1]
        } elseif ($body -match $metaRegex) {
            $rawTarget = $Matches[1]
        }
    }

    if ([string]::IsNullOrWhiteSpace($rawTarget)) {
        return ''
    }

    $decoded = $rawTarget.Trim() -replace '&amp;', '&'
    try {
        $resolved = New-Object System.Uri(([System.Uri]$BaseRequestUri), $decoded)
        return $resolved.AbsoluteUri
    } catch {
        return $decoded
    }
}

function Wait-NetworkReady {
    param(
        [int]$MaxWaitSeconds = 90
    )

    $deadline = (Get-Date).AddSeconds([Math]::Max(0, $MaxWaitSeconds))
    while ($true) {
        $interfaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
        foreach ($nic in $interfaces) {
            if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) {
                continue
            }
            if ($nic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback -or
                $nic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Tunnel) {
                continue
            }

            $ipProps = $nic.GetIPProperties()
            $hasValidIPv4 = $false
            foreach ($uni in $ipProps.UnicastAddresses) {
                if ($uni.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                    $ipStr = $uni.Address.ToString()
                    if (-not $ipStr.StartsWith('169.254.') -and $ipStr -ne '0.0.0.0') {
                        $hasValidIPv4 = $true
                        break
                    }
                }
            }
            if (-not $hasValidIPv4) {
                continue
            }

            $hasGateway = $false
            foreach ($gw in $ipProps.GatewayAddresses) {
                if ($gw.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                    $gwStr = $gw.Address.ToString()
                    if ($gwStr -ne '0.0.0.0') {
                        $hasGateway = $true
                        break
                    }
                }
            }
            if ($hasGateway) {
                return $true
            }
        }

        if ((Get-Date) -ge $deadline) {
            return $false
        }
        Start-Sleep -Seconds 1
    }
}

function Probe-PortalStatus {
    $probeUrls = @(
        'http://www.msftconnecttest.com/connecttest.txt',
        'http://123.123.123.123/',
        'http://www.msftconnecttest.com/redirect'
    )

    $lastDetail = 'No redirect or online response received'

    foreach ($startUrl in $probeUrls) {
        $currentUrl = $startUrl
        for ($hop = 0; $hop -lt 3; $hop++) {
            $resp = Invoke-NoProxyHttpRequest -Uri $currentUrl -Method 'GET' -TimeoutMs 5000
            if (-not [string]::IsNullOrEmpty($resp.Error)) {
                $lastDetail = "Probe error ($currentUrl): $($resp.Error)"
                break
            }

            if ($currentUrl -eq 'http://www.msftconnecttest.com/connecttest.txt' -and
                $resp.StatusCode -eq 200 -and
                $resp.BodyText.Trim() -eq 'Microsoft Connect Test') {
                return @{
                    State       = 'Online'
                    PortalBase  = ''
                    QueryString = ''
                    Detail      = 'Connected (msftconnecttest)'
                }
            }

            $nextUrl = Extract-PortalRedirectUrl -HttpResult $resp -BaseRequestUri $currentUrl
            if ([string]::IsNullOrEmpty($nextUrl)) {
                $lastDetail = "HTTP $($resp.StatusCode) at $currentUrl without portal redirect"
                break
            }

            if ($nextUrl -match '/eportal/index\.jsp\?') {
                $uri = [System.Uri]$nextUrl
                $portalBase = "$($uri.Scheme)://$($uri.Authority)/eportal/"
                $rawQuery = $uri.Query.TrimStart('?')
                return @{
                    State       = 'Portal'
                    PortalBase  = $portalBase
                    QueryString = $rawQuery
                    Detail      = "Portal detected at $portalBase"
                }
            }

            $lastDetail = "Redirected from $currentUrl -> $nextUrl"
            $currentUrl = $nextUrl
        }
    }

    return @{
        State       = 'NoPortal'
        PortalBase  = ''
        QueryString = ''
        Detail      = $lastDetail
    }
}

function Get-SafeProp {
    param(
        [AllowNull()]
        $Object,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [AllowEmptyString()]
        [string]$Default = ''
    )
    if ($null -eq $Object) {
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value) {
        return $Default
    }
    return [string]$prop.Value
}

function Invoke-PortalLoginAttempt {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PortalBase,
        [Parameter(Mandatory = $true)]
        [string]$RawQueryString,
        [Parameter(Mandatory = $true)]
        [string]$Username,
        [Parameter(Mandatory = $true)]
        [string]$PlainPassword,
        [Parameter(Mandatory = $true)]
        [string]$Service,
        [string]$OperatorUserId = '',
        [string]$OperatorPlainPassword = ''
    )

    $encodedQuery = Encode-Twice -Value $RawQueryString
    $pageInfoUrl = "${PortalBase}InterFace.do?method=pageInfo"
    $pageInfoResp = Invoke-NoProxyHttpRequest -Uri $pageInfoUrl -Method 'POST' -Body "queryString=$encodedQuery" -TimeoutMs 6000
    if (-not [string]::IsNullOrEmpty($pageInfoResp.Error) -or $pageInfoResp.StatusCode -ne 200) {
        return @{
            Outcome = 'Retry'
            Message = "获取 pageInfo 失败 (HTTP $($pageInfoResp.StatusCode)): $($pageInfoResp.Error)"
        }
    }

    try {
        $pageInfo = $pageInfoResp.BodyText | ConvertFrom-Json
    } catch {
        return @{
            Outcome = 'Retry'
            Message = "解析 pageInfo JSON 失败: $($_.Exception.Message)"
        }
    }

    $validCodeUrl = Get-SafeProp -Object $pageInfo -Name 'validCodeUrl'
    if (-not [string]::IsNullOrWhiteSpace($validCodeUrl)) {
        return @{
            Outcome = 'Abort'
            Message = '检测到登录页面开启了图形验证码，脚本无法自动完成验证，请手动在浏览器登录。'
        }
    }

    if ((Get-SafeProp -Object $pageInfo -Name 'isCheckSmsAuth') -eq 'true') {
        return @{
            Outcome = 'Abort'
            Message = '检测到登录页面开启了短信认证，脚本无法自动完成验证，请手动登录。'
        }
    }

    $encryptFlag = 'false'
    if ((Get-SafeProp -Object $pageInfo -Name 'passwordEncrypt') -eq 'true') {
        $encryptFlag = 'true'
    }

    $submittedPassword = $PlainPassword
    $submittedOperatorPwd = $OperatorPlainPassword

    if ($encryptFlag -eq 'true') {
        $pubExp = Get-SafeProp -Object $pageInfo -Name 'publicKeyExponent'
        $pubMod = Get-SafeProp -Object $pageInfo -Name 'publicKeyModulus'
        $macString = '111111111'
        if ($RawQueryString -match '(?:^|&)mac=([^&]+)') {
            $decodedMac = [System.Uri]::UnescapeDataString($Matches[1])
            if (-not [string]::IsNullOrWhiteSpace($decodedMac)) {
                $macString = $decodedMac
            }
        }
        $pwdReversed = Invoke-ReverseString -Text ($PlainPassword + '>' + $macString)
        $submittedPassword = Invoke-RuijieRsaEncrypt -PlainText $pwdReversed -ExponentHex $pubExp -ModulusHex $pubMod

        if (-not [string]::IsNullOrEmpty($OperatorPlainPassword)) {
            $opPwdReversed = Invoke-ReverseString -Text $OperatorPlainPassword
            $submittedOperatorPwd = Invoke-RuijieRsaEncrypt -PlainText $opPwdReversed -ExponentHex $pubExp -ModulusHex $pubMod
        }
    }

    $loginBody = @(
        "userId=$(Encode-Twice -Value $Username)",
        "password=$(Encode-Twice -Value $submittedPassword)",
        "service=$(Encode-Twice -Value $Service)",
        "queryString=$encodedQuery",
        "operatorPwd=$(Encode-Twice -Value $submittedOperatorPwd)",
        "operatorUserId=$(Encode-Twice -Value $OperatorUserId)",
        "validcode=",
        "passwordEncrypt=$(Encode-Twice -Value $encryptFlag)"
    ) -join '&'

    $loginUrl = "${PortalBase}InterFace.do?method=login"
    $loginResp = Invoke-NoProxyHttpRequest -Uri $loginUrl -Method 'POST' -Body $loginBody -TimeoutMs 8000
    if (-not [string]::IsNullOrEmpty($loginResp.Error) -or $loginResp.StatusCode -ne 200) {
        return @{
            Outcome = 'Retry'
            Message = "提交登录请求失败 (HTTP $($loginResp.StatusCode)): $($loginResp.Error)"
        }
    }

    try {
        $authResult = $loginResp.BodyText | ConvertFrom-Json
    } catch {
        return @{
            Outcome = 'Retry'
            Message = "解析登录响应 JSON 失败: $($_.Exception.Message)"
        }
    }

    $resultVal = Get-SafeProp -Object $authResult -Name 'result'
    $errMsg = Get-SafeProp -Object $authResult -Name 'message'
    if ($resultVal -eq 'success') {
        return @{
            Outcome = 'Success'
            Message = if ([string]::IsNullOrWhiteSpace($errMsg)) { '认证成功' } else { $errMsg }
        }
    }

    if ($errMsg -match '密码|不存在|锁定|欠费|停机|销户|验证码') {
        return @{
            Outcome = 'Abort'
            Message = "认证被拒绝（不再重试以免锁定账号）: $errMsg"
        }
    }

    return @{
        Outcome = 'Retry'
        Message = "认证未成功 (result=$resultVal): $errMsg"
    }
}

function Invoke-CampusAutoLoginMain {
    $mutex = $null
    $acquired = $false
    try {
        $mutex = New-Object System.Threading.Mutex($false, 'Local\NTIT_CampusNet_AutoLogin_Mutex')
        try {
            $acquired = $mutex.WaitOne(0)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }

        if (-not $acquired) {
            Write-Log -Message '已有另一个自动登录实例正在运行，本次跳过。' -Level 'INFO'
            return 0
        }

        $ready = Wait-NetworkReady -MaxWaitSeconds $MaxWaitSeconds
        if (-not $ready) {
            Write-Log -Message "等待网卡获取 IPv4 地址和网关超时（${MaxWaitSeconds}秒）。" -Level 'WARN'
            if ($CheckOnly) {
                return 0
            }
            return 1
        }

        $probe = Probe-PortalStatus
        if ($CheckOnly) {
            Write-Log -Message "[CheckOnly] State=$($probe.State) Detail=$($probe.Detail)" -Level 'INFO'
            return 0
        }

        if ($probe.State -eq 'Online') {
            Write-Log -Message "网络已在线 ($($probe.Detail))，无需登录。" -Level 'INFO'
            return 0
        }

        if (-not (Test-Path -LiteralPath $ConfigPath)) {
            Write-Log -Message "未找到加密配置文件: $ConfigPath。请先双击运行 setup.cmd 完成初始化配置。" -Level 'ERROR'
            return 2
        }

        $config = Import-Clixml -LiteralPath $ConfigPath
        $username = [string]$config.Username
        $plainPassword = ConvertFrom-SecureStringPlain -Sec $config.Password
        $service = [string]$config.Service
        $operatorUserId = [string]$config.OperatorUserId
        $operatorPwd = ConvertFrom-SecureStringPlain -Sec $config.OperatorPwd

        if ([string]::IsNullOrWhiteSpace($username) -or [string]::IsNullOrEmpty($plainPassword)) {
            Write-Log -Message '配置文件中的学号或密码为空，请重新运行 setup.cmd。' -Level 'ERROR'
            return 2
        }

        $maxAttempts = 3
        for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
            if ($probe.State -eq 'Online') {
                Write-Log -Message "网络已恢复在线 ($($probe.Detail))。" -Level 'INFO'
                return 0
            }

            if ($probe.State -ne 'Portal') {
                Write-Log -Message "第 $attempt/$maxAttempts 次探测未发现认证门户 ($($probe.Detail))。" -Level 'WARN'
                if ($attempt -lt $maxAttempts) {
                    Start-Sleep -Seconds 3
                    $probe = Probe-PortalStatus
                }
                continue
            }

            Write-Log -Message "第 $attempt/$maxAttempts 次尝试登录校园网 (账号: $username, 服务: $service, 门户: $($probe.PortalBase))..." -Level 'INFO'
            $loginOutcome = Invoke-PortalLoginAttempt `
                -PortalBase $probe.PortalBase `
                -RawQueryString $probe.QueryString `
                -Username $username `
                -PlainPassword $plainPassword `
                -Service $service `
                -OperatorUserId $operatorUserId `
                -OperatorPlainPassword $operatorPwd

            if ($loginOutcome.Outcome -eq 'Success') {
                Start-Sleep -Seconds 1
                $verify = Probe-PortalStatus
                if ($verify.State -eq 'Online') {
                    Write-Log -Message "校园网登录成功并已连通外网 ($($loginOutcome.Message))。" -Level 'INFO'
                } else {
                    Write-Log -Message "门户返回登录成功 ($($loginOutcome.Message))，当前外网探测状态: $($verify.State) ($($verify.Detail))。" -Level 'INFO'
                }
                return 0
            }

            if ($loginOutcome.Outcome -eq 'Abort') {
                Write-Log -Message $loginOutcome.Message -Level 'ERROR'
                return 3
            }

            Write-Log -Message $loginOutcome.Message -Level 'WARN'
            if ($attempt -lt $maxAttempts) {
                Start-Sleep -Seconds 3
                $probe = Probe-PortalStatus
            }
        }

        Write-Log -Message '多次尝试自动登录均未成功，请检查网线连接、服务选项或查看上方日志。' -Level 'ERROR'
        return 1
    } finally {
        if ($acquired -and $null -ne $mutex) {
            try { $mutex.ReleaseMutex() } catch {}
        }
        if ($null -ne $mutex) {
            $mutex.Dispose()
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = Invoke-CampusAutoLoginMain
    exit $exitCode
}
