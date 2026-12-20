# Third-Party Copyright and License Notices

[简体中文](THIRD-PARTY-NOTICES.md)

This repository's [Apache License 2.0](LICENSE) applies to the original work in Netel and NetelV. The third-party materials below remain subject to their own licenses and attribution notices.

## Delphi Build and UI Dependencies

| Component | Use and attribution | License and source |
| --- | --- | --- |
| **DaisyUI for Delphi** | Netel UI controls and themes. Copyright © 2026 Antony Danby. | MIT. Obtain the source separately. [License used by Netel](docs/third-party/DaisyUI-LICENSE.txt) · [Upstream project](https://github.com/antonydanby/DaisyUI) |
| **Markdown4D** | Markdown parsing and VCL rendering for Blog. Copyright © 2026 GDK Software. | MIT. Obtain the source separately. When distributing bundled fonts, styles, or other assets, retain the notices required by their licenses. [License used by Netel](docs/third-party/Markdown4D-LICENSE.txt) · [Upstream project](https://github.com/GDKsoftware/Markdown4D) |
| **Indy** | Netel's UDP and TCP components, supplied with Delphi. Attribution belongs to the Indy Project and its authors. | Upstream offers the Indy Modified BSD License or MPL 1.1. [Original Indy license notice](https://github.com/IndySockets/Indy/blob/master/LICENSE.md) |
| **mORMot 2** | The source tree includes a subset of the framework's core types, serialization, and cryptographic libraries. Copyright © 2026 Arnaud Bouchez. | Choose MPL 1.1 or later, GPL 2.0 or later, or LGPL 2.1 or later with a linking exception. Retain the original notice, source headers, and embedded component notices. [Bundled license notice](source/ThirdParty/mORMot2/LICENCE.md) · [Upstream project](https://github.com/synopse/mORMot2) |
| **Delphi RTL, VCL, and FireDAC** | Embarcadero Technologies build tools and libraries supplied with RAD Studio. | Embarcadero product license. [Embarcadero FireDAC](https://www.embarcadero.com/products/rad-studio/firedac) |

The outline of Netel's navigation settings icon comes from Feather Icons. Copyright © 2013–2023 Cole Bemis, under the MIT License. [Bundled Feather license](docs/third-party/Feather-LICENSE.txt) · [Upstream license](https://github.com/feathericons/feather/blob/main/LICENSE)

## Firebird Embedded Database Runtime

Obtain the Firebird 5 Windows x64 runtime separately and place it in the `Firebird-x64` directory. Typical components include the `fbclient.dll` client library, the `plugins/engine13.dll` embedded engine, message files, internationalization and time zone data, and dependencies included in the chosen distribution. Copyright in Firebird's own components belongs to the Firebird project, the original rights holders, and relevant contributors. The components are distributed under the applicable terms of the [Initial Developer's Public License](docs/third-party/Firebird-IDPL.txt) and the [InterBase Public License](docs/third-party/Firebird-IPL.txt). Retain the license files from the official package you use. [Firebird licensing](https://firebirdsql.org/en/licensing/) · [Official Firebird 5 downloads](https://firebirdsql.org/en/firebird-5-0/)

The Firebird distribution may include [ICU](https://icu.unicode.org/), [zlib](https://zlib.net/zlib_license.html), and the [Microsoft Visual C++ Runtime](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/). Each component is covered by the license for the version distributed.

Netel creates the user database, `Netel.fdb`, during first-run initialization. The source repository contains the logic to create and upgrade the database. Users generate the database locally.

## NetelV Virtual Network Adapter Driver

NetelV loads Win64 `wintun.dll` from its own directory. Obtain the signed prebuilt release from the [official Wintun downloads](https://www.wintun.net/) and use the AMD64 DLL. The signed binaries belong to WireGuard LLC and are covered by the [prebuilt binary license](https://github.com/WireGuard/wintun/blob/master/prebuilt-binaries-license.txt) included in the ZIP package. The upstream Wintun driver source is available under GPL 2.0. Built-in Windows components ship with Windows and are subject to Microsoft's terms.

## Optional Netel Audio Runtime

| Component | License and source |
| --- | --- |
| `opus.dll` | Opus copyright holders provide it under BSD-style terms. Obtain the Win64 build separately for voice features. [Opus license and patent notices](https://opus-codec.org/license/) |
| `NetelAudio.dll` / WebRTC Audio Processing | Netel's original wrapper source is under [Voice/Native](source/Voice/Native/). Its optional runtime dependency comes from the [MSYS2 WebRTC Audio Processing package](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-webrtc-audio-processing-1). Distribute it with the package's COPYING file and applicable third-party notices. [Upstream WebRTC license](https://webrtc.googlesource.com/src/+/refs/heads/main/LICENSE) |
| MinGW runtime | The optional audio package requires `libstdc++-6.dll`, `libgcc_s_seh-1.dll`, and `libwinpthread-1.dll`. Each follows the licenses and exceptions bundled with its actual release package. [Pinned dependency versions](source/Voice/Native/Packages.txt) |
