# 第三方版权与许可证声明

本仓库的 [Apache License 2.0](LICENSE) 适用于 Netel 和 NetelV 的原创部分。下列第三方内容继续适用各自的许可与归属声明。

## Delphi 构建和界面依赖

| 组件 | 用途及归属 | 许可和获取方式 |
| --- | --- | --- |
| **DaisyUI for Delphi** | Netel 界面控件和主题。Copyright © 2026 Antony Danby。 | MIT，见[使用版本的许可文本](docs/third-party/DaisyUI-LICENSE.txt)和[上游项目](https://github.com/antonydanby/DaisyUI)。单独获取源码。 |
| **Markdown4D** | Blog 的 Markdown 解析和 VCL 显示。Copyright © 2026 GDK Software。 | MIT，见[使用版本的许可文本](docs/third-party/Markdown4D-LICENSE.txt)和[上游项目](https://github.com/GDKsoftware/Markdown4D)。单独获取源码。若分发其附带字体、样式或其他资产，按对应文件许可保留声明。 |
| **Indy** | Netel 的 UDP 和 TCP 网络组件，由 Delphi 安装提供。归属 Indy Project 及其作者。 | 上游提供 Indy Modified BSD License 或 MPL 1.1，见[Indy 原始许可说明](https://github.com/IndySockets/Indy/blob/master/LICENSE.md)。 |
| **mORMot 2** | 随源码提供的基础类型、序列化和密码库子集。Copyright © 2026 Arnaud Bouchez。 | 上游提供 MPL 1.1 或更高版本、GPL 2.0 或更高版本、带链接例外的 LGPL 2.1 或更高版本三选一。保留[随附原始声明](source/ThirdParty/mORMot2/LICENCE.md)、各源码头和内嵌组件声明。上游见 [Synopse mORMot 2](https://github.com/synopse/mORMot2)。 |
| **Delphi RTL、VCL、FireDAC** | Embarcadero Technologies 的编译工具和库，由安装的 RAD Studio 提供。 | 适用 Embarcadero 的产品许可。见 [Embarcadero FireDAC](https://www.embarcadero.com/products/rad-studio/firedac)。 |

Netel 导航中的设置图标轮廓来自 Feather Icons，Copyright © 2013–2023 Cole Bemis，采用 MIT 许可证。 [Feather 许可文本](docs/third-party/Feather-LICENSE.txt) · [上游许可](https://github.com/feathericons/feather/blob/main/LICENSE)

## Firebird 嵌入式数据库运行库

`Firebird-x64` 是单独取得的 Firebird 5 Windows x64 运行目录。典型组件包括客户端 `fbclient.dll`、嵌入式引擎 `plugins/engine13.dll`、消息文件、国际化和时区数据，以及所选发行包附带的依赖。Firebird 自有组件的权利归 Firebird 项目、原始权利人及相关贡献者，依据 [Initial Developer’s Public License](docs/third-party/Firebird-IDPL.txt) 和 [InterBase Public License](docs/third-party/Firebird-IPL.txt) 中适用于各文件的条款分发。请保留所用官方包的许可文件。 [Firebird 官方许可说明](https://firebirdsql.org/en/licensing/) · [Firebird 5 官方下载](https://firebirdsql.org/en/firebird-5-0/)

Firebird 发行包可能附带 [ICU](https://icu.unicode.org/)、[zlib](https://zlib.net/zlib_license.html) 和 [Microsoft Visual C++ 运行库](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/)。这些组件分别适用其发行版本的许可。

`Netel.fdb` 是 Netel 首次初始化时创建的用户数据库。源代码仓库提供建库和升级逻辑，数据库文件由使用者在本地生成。

## NetelV 虚拟网卡驱动

NetelV 从同目录加载 Win64 `wintun.dll`。用户应从 [Wintun 官方下载页](https://www.wintun.net/) 取得签名预编译发行包，选择其中 AMD64 版 DLL。签名二进制归属 WireGuard LLC，适用 ZIP 中附带的[预编译二进制许可](https://github.com/WireGuard/wintun/blob/master/prebuilt-binaries-license.txt)。Wintun 驱动源码由上游按 GPL 2.0 提供。Windows 自带的系统组件随 Windows 提供并遵循 Microsoft 的条款。

## 可选的 Netel 语音运行库

| 组件 | 许可证与来源 |
| --- | --- |
| `opus.dll` | Opus 的各版权持有人按 BSD 风格条款提供，见 [Opus 许可证与专利声明](https://opus-codec.org/license/)。需要语音功能时单独取得 Win64 版本。 |
| `NetelAudio.dll` / WebRTC Audio Processing | Netel 原创封装源码保留在 [Voice/Native](source/Voice/Native/)。其可选运行时依赖来自 [MSYS2 WebRTC Audio Processing 软件包](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-webrtc-audio-processing-1)，应随该软件包的 COPYING 和适用的第三方声明一并分发。参见 [WebRTC 上游许可证](https://webrtc.googlesource.com/src/+/refs/heads/main/LICENSE)。 |
| MinGW 运行库 | 可选音频包所需的 `libstdc++-6.dll`、`libgcc_s_seh-1.dll`、`libwinpthread-1.dll` 分别适用实际发行包附带的许可与例外。依赖版本记录在 [Packages.txt](source/Voice/Native/Packages.txt)。 |
