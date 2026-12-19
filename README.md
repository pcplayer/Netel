# Netel

Netel 是面向 Windows 的点对点通讯客户端。它把聊天、传文件、共享、Blog、语音和远程协助放在同一个应用里。聊天、联系人、身份及本机设置保存在本地 Firebird 数据库中。

| 程序 | 用途 |
| --- | --- |
| **Netel** | Windows 桌面客户端。支持好友和群聊、图片和语音消息、文件传输、共享文件、Blog、屏幕分享、远程协助及 Windows 远程登录。 |
| **NetelV** | 可选的 VPN 辅助程序。用于好友之间的虚拟网卡连接，也可按需配置访问对端局域网。 |

## 开始使用

1. 从可信来源取得 Win64 `Netel.exe`。把它和完整的 `Firebird-x64` 文件夹放在同一个可写目录。
2. 双击 `Netel.exe`。首次初始化会在程序旁生成 `Netel.txt`、`Netel.fdb` 和本机 Peer GUID。常规使用可先在同一局域网做双机测试。
3. 跨网络使用时，在你自己管理、具有公网 UDP 可达性的 Windows 电脑上运行一个 Netel 发现节点，并把该节点的 IPv4 和 UDP 端口填到用户端。需要中继时，在节点上同时启用中继服务。

[用户手册](docs/Netel%20使用手册.md) · [VPN 使用指南](docs/Netel%20VPN%20使用指南.md) · [从源码构建](docs/构建说明.md)

## 源码

- [Netel 工程](source/Netel.dproj)及[程序入口](source/Netel.dpr)。
- [NetelV 工程入口](source/Vpn/NetelV.dpr)。
- [Netel Win64 构建脚本](Build-Netel.ps1)和 [NetelV Win64 构建脚本](Build-NetelV.ps1)。

项目原创部分采用 [Apache License 2.0](LICENSE)。第三方源码、控件、运行库和驱动的授权见[第三方版权声明](THIRD-PARTY-NOTICES.md)。
