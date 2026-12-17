# 南通理工学院校园网（有线）自动登录工具

针对南通理工学院锐捷 ePortal 网页认证（`http://sam.ntit.edu.cn/eportal/`）编写的零依赖 Windows 自动认证脚本，纯 PowerShell 5.1 + VBS 实现，无需安装 Python 或额外客户端。

## 核心特性

- **开机无黑框静默登录**：通过开机启动快捷方式调用 `wscript.exe` 后台执行，开机不弹命令行窗口。
- **DPAPI 本机加密存储**：账号密码经 Windows DPAPI（`Export-Clixml`）绑定当前系统用户加密保存至本机 `%LOCALAPPDATA%\NTIT-AutoLogin\config.clixml`，不以明文存储，不写入仓库目录。
- **休眠唤醒 / 插拔网线自动重连**：支持注册 Windows 计划任务监听网络连通事件（`Microsoft-Windows-NetworkProfile/Operational` 事件 ID `10000`），断线重插或睡眠唤醒后自动重新认证。
- **自动绕过系统代理**：内置 HTTP 探测与门户请求强制绕过本地代理（`Proxy = $null`），避免开着代理软件时无法命中认证网关。
- **兼容动态加密与安全校验**：自动探测 `pageInfo` 配置，支持分段 RSA 密码加密；若检测到图形验证码或短信认证则安全中止并记录日志，不绕过任何安全验证。
- **单实例互斥**：使用系统命名互斥锁避免并发重复提交，错误密码类响应自动停止重试以防锁定账号。

## 快速开始

1. **下载项目**
   点击页面右上角 `Code -> Download ZIP` 解压到本地目录，或使用 Git 克隆：
   ```powershell
   git clone https://github.com/whb1534347091-netizen/ntit-campus-net-autologin.git
   ```

2. **首次初始化配置（只需执行一次）**
   双击运行 **`setup.cmd`**：
   - 输入本人的校园网账号（学号/工号）与登录密码（输入时隐藏显示）；
   - 按序号选择对应的网络服务/运营商（`1` 电信 / `2` 校园网 / `3` 联通 / `4` 移动 / `5` 自定义服务名）；
   - 如有单独的运营商密码则按提示输入，否则直接回车跳过；
   - 向导会自动加密保存凭据、添加开机启动项、尝试注册断线重连计划任务，并立即执行一次连通性测试。

3. **启用休眠唤醒 / 插拔网线自动重连（可选）**
   - 如果运行 `setup.cmd` 时第 3 步提示权限不足未能创建事件触发任务，请右键 **`register-reconnect-task.cmd`**，选择 **「以管理员身份运行」** 即可补全注册（不影响已创建的开机启动项）。

## 文件说明

| 文件 | 用途 |
| --- | --- |
| `setup.cmd` / `setup.ps1` | 交互式首次配置向导（DPAPI 加密保存凭据、配置开机自启并测通） |
| `campus-login.ps1` | 核心探测与锐捷 ePortal 认证脚本（支持 `-CheckOnly`、`-VerboseConsole`） |
| `run-hidden.vbs` | 隐藏 PowerShell 窗口的静默启动封装 |
| `register-reconnect-task.cmd` / `register-reconnect-task.ps1` | 注册 `NTIT-CampusNet-AutoLogin` 断线/唤醒自动重连计划任务 |
| `test-login.cmd` | 手动触发一次带控制台输出的登录测试 |
| `uninstall.cmd` / `uninstall.ps1` | 一键删除开机启动项、计划任务及本机加密凭据与日志 |

## 测试与日志

- **手动测试**：双击 **`test-login.cmd`** 可即时检查当前网络状态并在终端查看过程输出。
- **运行日志**：后台自动运行的日志保存在 `%LOCALAPPDATA%\NTIT-AutoLogin\autologin.log`（自动保留最近 200 行）。

## 卸载方法

双击运行 **`uninstall.cmd`**，即可一键清理：
- 开机启动快捷方式（`NTIT校园网自动登录.lnk`）
- 计划任务（`NTIT-CampusNet-AutoLogin`）
- 本机加密凭据与日志目录（`%LOCALAPPDATA%\NTIT-AutoLogin`）

## 隐私与安全说明

- 账号凭据仅由 Windows DPAPI 为当前系统用户在当前电脑上加密存储，配置文件 `config.clixml` 位于 `%LOCALAPPDATA%`，不会被放入本仓库或上传至 GitHub。
- 若校园网平台开启了图形验证码或短信认证，脚本会记录提示并中止自动提交，需由用户在浏览器内手动完成验证。
- 如学校自助服务平台（`https://172.168.100.20:8443/selfservice/`）已支持绑定本机 MAC 或开启无感知认证，也可直接在自助平台配置。

## License

[MIT](LICENSE)
