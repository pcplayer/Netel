# Netel

[English](README.md) · 简体中文

Netel 是面向 Windows 的点对点通讯客户端，支持聊天、文件传输、语音通话、屏幕分享和远程协助。联系人、聊天记录和其他应用数据保存在本地 Firebird 数据库中。

当前程序基于 Delphi VCL 开发，只能用于 Windows 环境。使用者只需要把界面部分从 VCL 替换为 FMX，理论上可以跨平台使用。当然当前内置的 RDP,  Audio，远程屏幕使用的 H.264 等功能使用了 Windows 系统功能，不能直接使用到其它平台。

## 主要功能

- 支持私聊、群聊、图片、语音消息和实时语音通话。
- 直接发送文件，向好友共享可下载的文件，在点对点 Blog 发布文章。
- 分享屏幕、邀请好友操作本机桌面，或通过 Windows 远程桌面（RDP）连接。
- 通过可选的 **NetelV** 在两端之间建立 VPN，并可按需配置访问对端局域网。

## 开始使用

1. 将 Win64 版 `Netel.exe` 和完整的 Firebird 5 x64 运行目录 `Firebird-x64` 放在同一个可写目录中。
2. 启动 `Netel.exe`。程序首次运行时会创建保存本机 Peer ID 的 `Netel.txt`，以及保存本地应用数据的 `Netel.fdb`。
3. 在同一局域网的另一台 Windows 电脑上启动 Netel。两端可以通过局域网发现彼此，添加好友后即可聊天。

跨网发现时，在自己管理的、具有公网 UDP 可达性的 Windows 主机上运行 Netel 发现节点。在各客户端的 `Netel.txt` 中设置 `DiscoveryServerIP` 和 `DiscoveryServerPort`。两端无法直连时，可以通过发现节点上启用的 UDP 中继连接。配置步骤和可选运行库见[用户手册](docs/Netel%20使用手册.md)。

## 从源码构建

在 Windows 上使用带有 Win64 编译器、VCL、Indy 和 FireDAC Firebird 驱动的 Delphi/RAD Studio。构建 Netel 时，将 [DaisyUI for Delphi](https://github.com/antonydanby/DaisyUI) 和 [Markdown4D](https://github.com/GDKsoftware/Markdown4D) 分别放在 `deps/DaisyUI` 和 `deps/Markdown4D`。两个目录下都应直接包含对应的 `Source` 文件夹。

在可以调用 `dcc64` 的 PowerShell 中，从仓库根目录执行：

```powershell
.\Build-Netel.ps1
.\Build-NetelV.ps1
```

产物分别为 `build/NetelWin64/Netel.exe` 和 `build/NetelVWin64/NetelV.exe`。工程入口见 [Netel.dproj](source/Netel.dproj) 和 [NetelV.dpr](source/Vpn/NetelV.dpr)。自定义依赖路径见[构建说明](docs/构建说明.md)，VPN 配置见 [NetelV 使用指南](docs/Netel%20VPN%20使用指南.md)。

## 许可证

Netel 和 NetelV 的原创代码采用 [Apache License 2.0](LICENSE)。第三方组件适用各自的许可证，详见[第三方版权声明](THIRD-PARTY-NOTICES.md)。
