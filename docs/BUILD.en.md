# Build Netel and NetelV from Source

[简体中文](构建说明.md) · [Project home](../README.md)

## Tools and Dependencies

- Use Windows x64 and Delphi 10 or later (RAD Studio) with the Win64 compiler, VCL, Indy, and the FireDAC driver for Firebird.
- Obtain the source for [DaisyUI for Delphi](https://github.com/antonydanby/DaisyUI) and [Markdown4D](https://github.com/GDKsoftware/Markdown4D). Put them in `deps/DaisyUI` and `deps/Markdown4D` respectively, with the `Source` folder directly inside each directory. Use the script parameters or the corresponding environment variables to specify other locations.
- The repository includes the mORMot 2 subset used by both projects under `source/ThirdParty/mORMot2`. NetelV builds without DaisyUI or Markdown4D.
- To run Netel, install the Firebird 5 x64 embedded runtime alongside it. NetelV requires signed AMD64 `wintun.dll` for virtual network adapter functionality. See the [user guide](Netel-User-Guide.en.md) for downloads and directory layout.

From the repository root, run these commands in a PowerShell session configured for Delphi builds.

~~~powershell
.\Build-Netel.ps1
.\Build-NetelV.ps1
~~~

For custom dependency locations, pass the paths on the command line.

~~~powershell
.\Build-Netel.ps1 -DaisyUIRoot 'D:\deps\DaisyUI' -Markdown4DRoot 'D:\deps\Markdown4D'
~~~

Both scripts accept `-Compiler` with the absolute path to `dcc64.exe`. Their outputs are `build/NetelWin64/Netel.exe` and `build/NetelVWin64/NetelV.exe`.

You can also open [Netel.dproj](../source/Netel.dproj) in RAD Studio and select the Windows 64-bit platform. The NetelV command-line entry point is [NetelV.dpr](../source/Vpn/NetelV.dpr).

## Verify the Build

1. Place the newly built `Netel.exe` and `Firebird-x64` together in a new writable directory.
2. Run `Netel.exe`, or run `Start-Process .\Netel.exe -ArgumentList '--check-startup' -Wait -PassThru` in PowerShell and inspect the process exit code.
3. Confirm that Netel creates `Netel.txt` and `Netel.fdb` and records a new `PeerId` in the configuration file. For everyday use, double-click the executable.
4. To use the VPN, install `wintun.dll` and verify both endpoints with the [Netel VPN guide](Netel-VPN-Guide.en.md).

See the [third-party notices](../THIRD-PARTY-NOTICES.en.md) for dependency attributions.
