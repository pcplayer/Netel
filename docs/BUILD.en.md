# Build Netel and NetelV from Source

[简体中文](构建说明.md) · [Project home](../README.md)

## Tools and Dependencies

- Use Windows x64 and Delphi 10 or later (RAD Studio) with the Win64 compiler, VCL, Indy, and the FireDAC driver for Firebird.
- Obtain the source for [DaisyUI for Delphi](https://github.com/antonydanby/DaisyUI) and [Markdown4D](https://github.com/GDKsoftware/Markdown4D). Put them in `deps/DaisyUI` and `deps/Markdown4D` respectively, with the `Source` folder directly inside each directory.
- The projects include the required mORMot 2 sources. NetelUpdater and NetelV do not need DaisyUI or Markdown4D.

## Build in Delphi

Open each project in RAD Studio, select Windows 64-bit and choose Project → Build. For custom dependency locations, adjust the project search path.

| Project | Output |
| --- | --- |
| [Netel](../source/Netel.dproj) | `build/NetelWin64/Netel.exe` |
| [NetelUpdater](../source/NetelUpdater.dproj) | `build/NetelWin64/NetelUpdater.exe` |
| [Optional VPN](../source/Vpn/NetelV.dproj) | `build/NetelVWin64/NetelV.exe` |

Keep the updater beside the client. To use your own Netel public key, set `PublisherKey` in [Netel.Update.pas](../source/Netel.Update.pas) and rebuild both projects. Netel requires the Firebird 5 x64 embedded runtime. VPN requires a signed AMD64 `wintun.dll`. See the [user guide](Netel-User-Guide.en.md).

## Verify the Build

1. Place the newly built `Netel.exe` and `Firebird-x64` together in a new writable directory.
2. Run `Netel.exe`, or run `Start-Process .\Netel.exe -ArgumentList '--check-startup' -Wait -PassThru` in PowerShell and inspect the process exit code.
3. Confirm that Netel creates `Netel.txt` and `Netel.fdb` and records a new `PeerId` in the configuration file. For everyday use, double-click the executable.
4. To use the VPN, install `wintun.dll` and verify both endpoints with the [Netel VPN guide](Netel-VPN-Guide.en.md).

See the [third-party notices](../THIRD-PARTY-NOTICES.en.md) for dependency attributions.
