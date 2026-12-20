# 南通理工学院校园网（有线）自动登录工具

针对南通理工学院锐捷 ePortal 网页认证（`http://sam.ntit.edu.cn/eportal/`）编写的零依赖 Windows 自动认证脚本，纯 PowerShell 5.1 + VBS 实现，无需安装 Python 或额外客户端。

## 核心特性

- **开机即连（无需登录 Windows）**：支持系统级 `NT AUTHORITY\SYSTEM` 模式，电脑开机停留在锁屏界面时即可自动连网，兼容快速启动与休眠唤醒，无需先输入 Windows 密码进入桌面。
- **三触发器快速重连**：系统级计划任务同时监听 **系统启动（BootTrigger）**、**网络连通（NetworkProfile 事件 ID `10000`）** 和 **睡眠/休眠唤醒（Power-Troubleshooter 事件 ID `1`）**，延迟 1 秒立即触发。
- **快速连通探测**：绕过系统代理（`Proxy = $null`），采用 `msftconnecttest` + `generate_204` + 裸 IP 兜底探测，登录成功后毫秒级快速确认外网状态，避免重定向耗时。
- **本机加密与权限隔离**：
  - 开机即连模式：脚本与凭据独立部署在 `%ProgramData%\NTIT-AutoLogin\`（不依赖 OneDrive 同步目录），密码经 Windows DPAPI（`LocalMachine`）加密保存为 `boot-config.json`，并收紧 NTFS ACL 仅允许 `SYSTEM` 与 `Administrators` 读取。
  - 登录后连接模式：密码经 Windows DPAPI（`CurrentUser`）加密保存至 `%LOCALAPPDATA%\NTIT-AutoLogin\config.clixml`。
- **兼容动态加密与安全校验**：自动探测 `pageInfo` 配置，支持分段 RSA 密码加密；若检测到图形验证码或短信认证则安全中止并记录日志，不绕过任何安全验证。
- **单实例互斥**：使用系统命名互斥锁避免多触发器并发重复提交；密码错误类响应自动停止重试以防锁定账号。

## 快速开始

1. **下载项目**
   点击页面右上角 `Code -> Download ZIP` 解压到本地目录，或使用 Git 克隆：
   ```powershell
   git clone https://github.com/whb1534347091-netizen/ntit-campus-net-autologin.git
   ```

2. **运行配置向导**
   双击运行 **`setup.cmd`**：
   - **模式一：开机即连模式（推荐）**：无需登录 Windows 即可在开机/唤醒后自动联网。向导会自动弹出 UAC 请求管理员权限；**如果本机之前已经配置过旧版用户模式，会自动检测并询问是否直接沿用现有账号密码，一键升级无需重输**。
   - **模式二：登录后连接模式（免管理员权限）**：仅在登录 Windows 桌面后静默自动联网，适合无管理员权限的场景。

3. **手动补全计划任务（可选）**
   - 登录后连接模式下，若第 3 步提示权限不足未能注册事件触发任务，可右键 **`register-reconnect-task.cmd`** 选择 **「以管理员身份运行」** 补全注册。
   - 开机即连模式下已自动注册 `SYSTEM` 三触发器计划任务，无需额外操作。

## 文件说明

| 文件 | 用途 |
| --- | --- |
| `setup.cmd` / `setup.ps1` | 交互式配置向导（支持「开机即连」与「登录后连接」双模式及旧配置一键迁移） |
| `campus-login.ps1` | 核心探测与锐捷 ePortal 认证脚本（自动适配 `SYSTEM` 与用户模式，支持 `-CheckOnly`、`-VerboseConsole`） |
| `run-hidden.vbs` | 登录后连接模式隐藏 PowerShell 窗口的静默启动封装 |
| `register-reconnect-task.cmd` / `register-reconnect-task.ps1` | 注册 `NTIT-CampusNet-AutoLogin` 计划任务（开机即连模式含三触发器） |
| `test-login.cmd` | 手动触发一次带控制台输出的登录检测（开机即连模式下如需离线强测，请右键以管理员身份运行） |
| `uninstall.cmd` / `uninstall.ps1` | 一键删除开机启动项、计划任务、系统级与用户级凭据及日志 |

## 测试与日志

- **手动测试**：双击 **`test-login.cmd`** 可即时检查当前网络状态并在终端查看过程输出（开机即连模式下若当前已在线会顺带打印最近 5 行系统日志；若处于未认证离线状态，请右键以管理员身份运行）。
- **日志文件位置**：
  - 开机即连模式（`SYSTEM`）：`%ProgramData%\NTIT-AutoLogin\autologin.log`
  - 登录后连接模式：`%LOCALAPPDATA%\NTIT-AutoLogin\autologin.log`
  （均自动保留最近 200 行）

## 卸载方法

双击运行 **`uninstall.cmd`**（若已启用开机即连模式，会自动请求管理员权限），即可一键清理：
- 计划任务（`NTIT-CampusNet-AutoLogin`）
- 系统级配置与日志目录（`%ProgramData%\NTIT-AutoLogin`）
- 开机启动快捷方式（`NTIT校园网自动登录.lnk`）
- 用户级配置与日志目录（`%LOCALAPPDATA%\NTIT-AutoLogin`）

## 隐私与安全说明

- 所有密码均通过 Windows DPAPI 加密存储在系统本机目录（`%ProgramData%` 或 `%LOCALAPPDATA%`），不会写入仓库目录或上传至 GitHub。
- 开机即连模式的 `boot-config.json` 额外限制 NTFS 权限为仅 `SYSTEM` 与 `Administrators` 可访问，普通用户无法读取。
- 若校园网平台开启了图形验证码或短信认证，脚本会记录提示并中止自动提交，需由用户在浏览器内手动完成验证。
- 如学校自助服务平台（`https://172.168.100.20:8443/selfservice/`）已支持绑定本机 MAC 或开启无感知认证，也可直接在自助平台配置。

## License

[MIT](LICENSE)
