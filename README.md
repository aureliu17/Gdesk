<p align="center">
  <img src="res/logo.svg" alt="Gdesk" width="72" height="72">
</p>

<h1 align="center">Gdesk</h1>

<p align="center">
  基于开源 <a href="https://github.com/rustdesk/rustdesk">RustDesk</a> 二次开发的跨平台远程桌面客户端。<br>
  保留原版 Rust 音视频与传输内核，重做了桌面端界面、多线路连接和远控交互。
</p>

<p align="center">
  <img src="docs/screenshots/gdesk-light.png" alt="Gdesk 浅色界面" width="49%">
  <img src="docs/screenshots/gdesk-dark.png" alt="Gdesk 深色界面" width="49%">
</p>

## 为什么改一版？

RustDesk 的底层连接和画质很稳，但日常在 Windows 和 macOS 之间高频互控时，原版客户端的界面布局、悬浮工具栏、多地址切换和部分跨平台交互用起来不够顺手。Gdesk 只改动桌面 UI 与连接体验，协议完全兼容原版 RustDesk 客户端和自建 `hbbs/hbbr` 服务器。

## 主要改动

- **主界面重做**：固定 `960 × 650` 紧凑主窗口，支持浅色 / 深色双主题和对应壁纸封面；常用操作（进入桌面、文件传输、远程终端、线路与偏好）收在同一屏里，不用反复滚动或进多层菜单。
- **多线路自动择优**：同一台设备可以同时保存局域网 IP、Tailscale IP 和设备 ID，自动测速优先走直连，直连不可达时按顺序回退，并给出具体失败原因提示。
- **实时远控状态**：正在远程控制某台设备时，主窗口侧栏和设备页会同步显示远控时长，可以直接切回远控窗口或一键断开。
- **远控悬浮控制条**：重写了远控画面的顶部悬浮条，支持四边吸附、钉住常驻或悬停自动收起；点关闭按钮时默认二次确认（可勾选不再提示），避免误退远控。
- **多屏、文件与输入细节**：支持多显示器独立窗口、画布拖拽传文件、剪贴板文件开关；移除了容易在 macOS 上触发异常的盲输系统密码逻辑，修复锁屏断连后修饰键卡死的问题。

## 构建与打包

### Windows (x64)

```powershell
# 运行测试并编译 Release
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_linkdesk_win.ps1 -RunTests

# 快速更新 UI 资源到 D:\LinkDesk（不重启后台服务）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\deploy_linkdesk_win.ps1 -SyncUiOnly

# 完整部署（更新服务、主程序图标与桌面快捷方式，需要管理员权限）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\deploy_linkdesk_win.ps1 -SwitchService
```

### macOS

直接在 GitHub 仓库里跑云端打包即可，不需要在本机配 Xcode / Rust / vcpkg 环境：

1. 打开 **Actions → Build Gdesk macOS DMG → Run workflow**；
2. 选择架构（Apple Silicon 选 `aarch64`，Intel 选 `x86_64`）；
3. 构建完成后下载 Artifact 中的 `Gdesk-macos-<arch>.dmg` 安装。

云端包使用 ad-hoc 签名，首次在 macOS 打开如提示“无法验证开发者”或“已损坏”，在终端运行一次解除隔离属性：

```bash
xattr -cr /Applications/RustDesk.app
```

然后在「系统设置 → 隐私与安全性」里重新勾选 **屏幕录制、辅助功能、输入监控** 权限即可正常被控。

## 致谢与协议

本项目基于 [RustDesk](https://github.com/rustdesk/rustdesk) 二次开发，底层引擎归属 RustDesk 原作者及社区贡献者，继续遵循 [AGPL-3.0](LICENCE) 开源协议。请仅用于个人设备管理或经授权的远程协助。
