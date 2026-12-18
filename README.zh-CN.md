<p align="center">
  <img src="branding/besiro-lockup-1600x520.png" alt="Besiro" width="720">
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/leoncheng2030/besiro" alt="许可证"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50.1-02569B?logo=flutter&logoColor=white" alt="Flutter 3.50.1">
  <img src="https://img.shields.io/badge/status-early%20development-orange" alt="早期开发">
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Android%20%7C%20HarmonyOS-1F6FEB" alt="Windows、Android 与 HarmonyOS">
</p>

<p align="center">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

# Besiro

Besiro 是一个开源、可自托管的远程桌面项目。它通过 WebRTC 连接 Windows
被控端与控制器，并使用一个小型信令服务完成设备在线状态、授权以及
SDP/ICE 交换。

> **项目状态：**早期开发阶段。屏幕共享与远程输入已经能够端到端工作，
> 但 Besiro 尚未成为可用于生产环境的远程协助产品。

## 主要功能

- 通过 DXGI 与 Media Foundation 硬件 H.264 编码采集 Windows 桌面。
- 使用 WebRTC 传输画面，并通过 DataChannel 发送鼠标、键盘和触摸转鼠标输入。
- 优先尝试 ICE 直连，并支持可配置的 STUN、TURN 回退。
- 自托管 Python/FastAPI 信令服务，支持账号与设备配对。
- 支持可信控制器一键重连、同账号自动批准以及本地撤销。
- 根据接收端遥测动态调整码率与帧率。
- 支持会话中的多显示器选择、触摸输入和缩放控制。
- Windows、Android 与 HarmonyOS 控制器共享 Flutter UI。

## 平台支持

| 平台 | 角色 | 状态 |
| --- | --- | --- |
| Windows 10/11 x64 | 被控端与控制器 | 已实现；Windows 被控端是主要验证目标 |
| Android | 控制器 | 支持调试构建；尚未配置正式发布签名 |
| HarmonyOS NEXT ARM64 | 控制器 | 已在华为 Mate 60 Pro 上验证 |
| macOS、iOS、Linux | Flutter 工程骨架 | 尚未实现或完成设备验证，暂不能作为被控端 |

## 快速开始

Besiro 不提供公共信令服务，每位使用者都需要自行部署并管理自己的服务器。

客户端默认使用本地开发地址 `http://127.0.0.1:8000`。如果服务器部署在远端，
请在登录/注册页填写自己的 `http://` 或 `https://` 服务器地址，再登录账号。

1. 按照 [server/README.md](server/README.md) 部署信令服务器。
2. 在被控电脑和控制器设备上分别启动 Besiro。
3. 在两台设备上填写自己的信令服务器地址，并注册或登录。
4. 确认两台设备均显示在线。
5. 在控制器上输入被控端的九位设备 ID 和八位链接密钥，然后发起会话。
6. 在被控端确认请求。WebRTC 会协商直连路径或已配置的 TURN 中继。

仓库不提交预编译二进制文件。目前请从源码构建，后续发布的安装包将放在
GitHub Releases。

### Windows

环境要求：

- Windows 10/11 x64
- 安装了“使用 C++ 的桌面开发”工作负载的 Visual Studio
- 官方 Flutter `3.50.1`

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" pub get
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" run -d windows
```

在仓库根目录构建 Windows 安装包：

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\package_windows_installer.ps1
```

安装包构建还需要 Inno Setup 6/7。被控模式、诊断工具和 STUN/TURN
配置见 [Windows 构建与验证](docs/WINDOWS.md)。

### Android 控制器

```powershell
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" build apk --debug
```

输出文件为 `build\app\outputs\flutter-apk\app-debug.apk`。调试构建使用
Flutter 模板签名密钥，不属于正式发布文件。

### HarmonyOS NEXT 控制器

HarmonyOS 构建使用 `app\ohos\local.properties` 或 `OHOS_FLUTTER_SDK`
中配置的 OHOS Flutter 分支：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\build_ohos.ps1 -Mode debug -Install
```

签名、设备配置和兼容性说明见 [HARMONYOS.md](docs/HARMONYOS.md)。

## 自托管信令服务器

信令服务保存账号、设备注册、在线状态和会话授权元数据。屏幕视频与输入
始终走加密的 WebRTC 路径，不会通过信令 API 传输。

本地开发：

```powershell
Set-Location server
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[test]"
Copy-Item .env.example .env
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload --env-file .env
```

启动前请在 `.env` 中配置自己的数据库、注册密钥和可选 TURN 凭据。完整服务端
与部署说明见 [server/README.md](server/README.md) 和
[SERVER-DEPLOYMENT.md](docs/SERVER-DEPLOYMENT.md)。

发布者也可以在构建时预配置默认地址：

```powershell
flutter build windows --release `
  --dart-define=BESIRO_SIGNALING_URL=https://remote.example.com
```

## 系统架构

```text
Controller
   |
   | WebSocket: presence, authorization, SDP, ICE
   v
Signaling server
   ^
   |
Windows host  <==== WebRTC H.264 video ====  Controller
              <==== Control DataChannel ===>
```

ICE 会优先尝试 P2P 直连。STUN 用于发现公网候选地址，只有无法直连时才会
使用 TURN 中继。详见 [ARCHITECTURE.md](docs/ARCHITECTURE.md) 与
[MEDIA-ENGINE.md](docs/MEDIA-ENGINE.md)。

## 项目结构

```text
app/lib/core/       媒体与控制输入协议类型
app/lib/media/      WebRTC 主控/被控会话与自适应控制
app/lib/platform/   Windows 采集、显示器和输入适配
app/lib/signaling/  设备身份、账号与会话信令
app/lib/settings/   持久化设置与兼容迁移
app/lib/ui/         Flutter 产品界面与 Besiro 标志
app/native/         Media Foundation 编码器与 Win32 输入焦点辅助组件
app/tool/           构建、打包和硬件诊断脚本
branding/           Besiro 矢量母版与图标预览
docs/               架构、安全、路线图与平台文档
server/             FastAPI 信令与在线状态服务
```

`third_party/` 等大型本地依赖目录、虚拟环境、数据库和构建产物均有意排除在
版本控制之外。

## 安全与当前限制

默认的 `http://127.0.0.1:8000` 仅用于本地开发，传输使用明文 HTTP。
只要服务器位于远端或用于正式环境，就必须：

- 使用域名和证书启用 HTTPS/WSS；
- 使用独立密钥并限制数据库访问；
- 在公开服务前阅读 [docs/SECURITY.md](docs/SECURITY.md)。

当前限制包括：

- 尚无可用于生产的签名安装包或更新通道；
- 尚不支持剪贴板同步、文件传输和音频；
- 尚未实现 Windows 服务隔离与安全桌面/UAC 方案；
- 每个会话仅支持一个控制器；
- Android 与 HarmonyOS 仍属于测试阶段的控制器平台；
- macOS、iOS 与 Linux 尚未实现被控端支持。

## 文档

- [开发指南](docs/DEVELOPMENT.md)
- [系统架构](docs/ARCHITECTURE.md)
- [自适应媒体引擎](docs/MEDIA-ENGINE.md)
- [Windows 构建与验证](docs/WINDOWS.md)
- [HarmonyOS NEXT 构建](docs/HARMONYOS.md)
- [信令服务器](server/README.md)
- [安全说明](docs/SECURITY.md)
- [路线图](docs/ROADMAP.md)
- [Logo 与品牌资源](branding/README.md)

## 参与贡献

欢迎提交 Issue 和范围明确的 Pull Request。提交前请阅读
[CONTRIBUTING.md](CONTRIBUTING.md)，了解测试、安全和平台验证要求。

## 许可证

Besiro 使用 [MIT License](LICENSE) 开源。

项目使用 Flutter、WebRTC、FastAPI 等开源组件，这些依赖仍遵循各自的许可证。
