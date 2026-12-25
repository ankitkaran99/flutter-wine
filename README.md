# flutter-wine

Run `flutter build windows --release` natively on Linux using **Wine** + **[msvc-wine](https://github.com/mstorsjo/msvc-wine)**.

`flutter-wine` automates every compatibility shim needed so the official Windows Flutter SDK, `cmake.exe`, `MSBuild.exe`, `cppwinrt.exe`, and `nuget.exe` work seamlessly under Wine without a Windows VM.

---

## Requirements

### Linux Host Tools
- **Wine** (`wine`, 64-bit prefix)
- **Go** (`go`, 1.20+ — used to compile `vswhere.exe` and `nuget.exe`)
- **[msvc-wine](https://github.com/mstorsjo/msvc-wine)** installed at `~/opt/msvc` (or set `MSVC_DIR`) with `VC/` and `Windows Kits/10/`
- **curl**, **unzip**, **python3**
- *(Optional)* Linux `flutter` in `PATH` (used to auto-detect matching `FLUTTER_VERSION`)

---

## Repository Contents

| Path | Purpose |
| --- | --- |
| `setup.sh` | Idempotent one-time setup script for Wine + `msvc-wine` |
| `flutter-win.sh` | Wrapper to invoke Windows `flutter.bat` under Wine and sync the release bundle |
| `src/vswhere/main.go` | Config-driven `vswhere.exe` source (reads `vswhere.json` in same directory) |
| `src/vswhere/vswhere.json` | Default Visual Studio Community 2026 (`18.13.2.0`) metadata |
| `src/nuget/main.go` | Pure-Go `nuget.exe` wrapper (avoids Wine Mono TLS/CRL failures) |
| `bin/vswhere.exe`, `bin/vswhere.json`, `bin/nuget.exe` | Prebuilt Windows x64 executables ready to run on Wine |

---

## How to Setup

1. Ensure [msvc-wine](https://github.com/mstorsjo/msvc-wine) is installed at `~/opt/msvc` (or export `MSVC_DIR=/path/to/msvc`).
2. Run `setup.sh`:

```bash
git clone https://github.com/ankitkaran99/flutter-wine.git
cd flutter-wine
chmod +x setup.sh flutter-win.sh
./setup.sh
```

### What `setup.sh` does
1. **Windows Flutter SDK**: Downloads and extracts `flutter_windows_<version>-stable.zip` into `~/.wine/drive_c/tools/flutter` (auto-matches your Linux `flutter --version` or defaults to `3.50.3`).
2. **Patches `shared.bat`**: Updates `bin/internal/shared.bat` (`:acquire_lock`) to bypass `9> flutter.bat.lock`, which otherwise loops infinitely in Wine's `cmd.exe`.
3. **Config-driven `vswhere.exe`**: Compiles `src/vswhere/main.go` and installs `vswhere.exe` + `vswhere.json` into `C:\Program Files (x86)\Microsoft Visual Studio\Installer\`, pointing `installationPath` to `Z:\<MSVC_DIR>`.
4. **Windows CMake 4.x**: Downloads Windows CMake (`4.x`, supporting `Visual Studio 18 2026` / `v145`) into `$MSVC_DIR/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/`.
5. **Windows 10 SDK Registry & `Platform.xml`**: Registers `KitsRoot10` in Wine's registry (`HKLM\SOFTWARE\Microsoft\Windows Kits\Installed Roots` and `WOW6432Node`) for `cppwinrt.exe`, and removes any `<ApiContract>` entries from `Platform.xml` whose `.winmd` is absent (backing up `Platform.xml.bak`).
6. **Go `nuget.exe` wrapper**: Compiles `src/nuget/main.go` into `C:\tools\nuget\nuget.exe` to download, cache (`cache/`), and extract `.nupkg` dependencies using Go's `net/http` instead of Wine Mono.

### Optional Environment Variables
| Variable | Default | Description |
| --- | --- | --- |
| `WINEPREFIX` | `$HOME/.wine` | Wine prefix path |
| `MSVC_DIR` | `$HOME/opt/msvc` | Path to `msvc-wine` installation |
| `FLUTTER_WIN_DIR` | `$WINEPREFIX/drive_c/tools/flutter` | Windows Flutter SDK location |
| `FLUTTER_VERSION` | Auto-detected (or `3.50.3`) | Flutter Windows SDK version to download |

---

## How to Use

Run `flutter-win.sh` from inside any Flutter project directory:

```bash
cd /path/to/your_flutter_app

# Check environment
/path/to/flutter-wine/flutter-win.sh doctor -v

# Build Windows Release (.exe + DLLs + data/)
/path/to/flutter-wine/flutter-win.sh build windows --release
```

### What `flutter-win.sh` does
- Cleans Linux-created `linux/flutter/ephemeral` and `windows/flutter/ephemeral` symlinks that Wine's `Directory.deleteSync` cannot remove.
- Sets `WINEPATH` with `C:\tools\nuget`, `mingit\cmd`, and `flutter\bin`.
- Runs `flutter.bat` inside Wine.
- After `build windows`, syncs CMake's `INSTALL` output (`C:\Program Files\<project_name>\`) into `build/windows/x64/runner/<Config>/` so the full runnable bundle (`<app>.exe`, `flutter_windows.dll`, `data/`, and all plugin DLLs) is in one place.

---

## Running the Prebuilt Windows Executables Directly on Wine

```bash
wine bin/vswhere.exe -format json -products "*" -latest
wine bin/nuget.exe install Microsoft.Windows.ImplementationLibrary -Version 1.0.240803.1 -ExcludeVersion -OutputDirectory packages
```
