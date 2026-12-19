# Netel

English · [简体中文](README.zh-CN.md)

Netel is a peer-to-peer desktop app for Windows. Use it to chat, send files, make voice calls, share your screen, and provide remote assistance. Your contacts, chat history, and other application data are stored in a local Firebird database.

## What you can do

- Chat one-to-one or in groups, send images and voice messages, and make voice calls.
- Send files directly, make files available for contacts to download, and publish posts on a peer-to-peer blog.
- Share a screen, invite a contact to control your desktop, or connect using Windows Remote Desktop (RDP).
- Use **NetelV**, the optional companion app, to set up a VPN link between peers and, when configured, reach devices on the other peer’s LAN.

## Quick start

1. Put the Win64 `Netel.exe` and the complete Firebird 5 x64 runtime directory, named `Firebird-x64`, in the same writable folder.
2. Run `Netel.exe`. On first launch, Netel creates `Netel.txt` with your peer ID and `Netel.fdb` for local application data.
3. Start Netel on a second Windows computer on the same LAN. The two clients can discover each other on the local network. Add each other as contacts to start chatting.

To discover peers across networks, run a Netel discovery node on a Windows host you manage with a publicly reachable UDP port. Set `DiscoveryServerIP` and `DiscoveryServerPort` in each client’s `Netel.txt`. Enable UDP relaying on the node if you need a fallback when peers cannot connect directly. See the [user guide (Chinese)](docs/Netel%20使用手册.md) for setup and optional runtime dependencies.

## Build from source

Use a Windows Delphi/RAD Studio installation with the Win64 compiler, VCL, Indy, and FireDAC support for Firebird. For Netel, place [DaisyUI for Delphi](https://github.com/antonydanby/DaisyUI) and [Markdown4D](https://github.com/GDKsoftware/Markdown4D) under `deps/DaisyUI` and `deps/Markdown4D`. Each directory should contain the dependency’s `Source` folder.

From the repository root, run the following in a PowerShell session with `dcc64` available:

```powershell
.\Build-Netel.ps1
.\Build-NetelV.ps1
```

The scripts produce `build/NetelWin64/Netel.exe` and `build/NetelVWin64/NetelV.exe`, respectively. The project entry points are [Netel.dproj](source/Netel.dproj) and [NetelV.dpr](source/Vpn/NetelV.dpr). See the [build guide (Chinese)](docs/构建说明.md) for custom dependency paths and the [NetelV guide (Chinese)](docs/Netel%20VPN%20使用指南.md) for VPN setup.

## License

The original Netel and NetelV code is available under the [Apache License 2.0](LICENSE). Third-party components are covered by their respective licenses. See the [third-party notices](THIRD-PARTY-NOTICES.md).
