#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WINEPREFIX="${WINEPREFIX:-$HOME/.wine}"
MSVC_DIR="${MSVC_DIR:-$HOME/opt/msvc}"
TOOLS_DIR="$WINEPREFIX/drive_c/tools"
FLUTTER_WIN_DIR="${FLUTTER_WIN_DIR:-$TOOLS_DIR/flutter}"
VSWHERE_DIR="$WINEPREFIX/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer"
NUGET_DIR="$TOOLS_DIR/nuget"

export WINEPREFIX

for cmd in wine go curl unzip python3; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required command: $cmd" >&2; exit 1; }
done

if [ ! -d "$MSVC_DIR/VC" ] || [ ! -d "$MSVC_DIR/Windows Kits/10" ]; then
  echo "msvc-wine not found at $MSVC_DIR (expected VC/ and Windows Kits/10/)." >&2
  exit 1
fi
MSVC_DIR="$(cd "$MSVC_DIR" && pwd)"
mkdir -p "$WINEPREFIX"

echo "==> [1/6] Checking Windows Flutter SDK at $FLUTTER_WIN_DIR"
if [ ! -f "$FLUTTER_WIN_DIR/bin/flutter.bat" ]; then
  if [ -z "${FLUTTER_VERSION:-}" ]; then
    if command -v flutter >/dev/null 2>&1; then
      FLUTTER_VERSION="$(flutter --version | head -n1 | awk '{print $2}')"
    else
      FLUTTER_VERSION="3.50.3"
    fi
  fi
  echo "Downloading flutter_windows_${FLUTTER_VERSION}-stable.zip..."
  mkdir -p "$TOOLS_DIR"
  curl -fSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_${FLUTTER_VERSION}-stable.zip" -o /tmp/flutter_windows.zip
  unzip -q -o /tmp/flutter_windows.zip -d "$TOOLS_DIR"
  rm -f /tmp/flutter_windows.zip
fi

echo "==> [2/6] Patching Flutter shared.bat for Wine cmd.exe"
python3 - "$FLUTTER_WIN_DIR/bin/internal/shared.bat" <<'EOF'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text(errors="ignore")
if "Patched for Wine cmd.exe" in txt:
    print("shared.bat already patched.")
    sys.exit(0)

lines = txt.splitlines(keepends=True)
out = []
i = 0
patched = False
while i < len(lines):
    if lines[i].strip() == ":acquire_lock":
        out.append(":acquire_lock\r\n")
        out.append("REM Patched for Wine cmd.exe (no 9> handle lock loop)\r\n")
        out.append("CALL :subroutine %*\r\n")
        i += 1
        while i < len(lines) and "GOTO :after_subroutine" not in lines[i]:
            i += 1
        patched = True
        continue
    out.append(lines[i])
    i += 1
assert patched, "Failed to find :acquire_lock in shared.bat"
p.write_text("".join(out))
print("Patched shared.bat successfully.")
EOF

echo "==> [3/6] Installing config-driven vswhere.exe"
mkdir -p "$VSWHERE_DIR"
GOOS=windows GOARCH=amd64 go build -ldflags="-s -w" -o "$VSWHERE_DIR/vswhere.exe" "$SCRIPT_DIR/src/vswhere/main.go"
MSVC_WIN_PATH="Z:${MSVC_DIR//\//\\}"
python3 - "$SCRIPT_DIR/src/vswhere/vswhere.json" "$VSWHERE_DIR/vswhere.json" "$MSVC_WIN_PATH" <<'EOF'
import json, pathlib, sys
data = json.loads(pathlib.Path(sys.argv[1]).read_text())
msvc_win = sys.argv[3]
data[0]["installationPath"] = msvc_win
data[0]["productPath"] = msvc_win + "\\Common7\\IDE\\devenv.exe"
pathlib.Path(sys.argv[2]).write_text(json.dumps(data, indent=2) + "\n")
EOF

echo "==> [4/6] Installing Windows CMake (4.x) into $MSVC_DIR"
CMAKE_BIN="$MSVC_DIR/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe"
if [ ! -f "$CMAKE_BIN" ]; then
  CMAKE_DIR="$MSVC_DIR/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake"
  mkdir -p "$CMAKE_DIR"
  CMAKE_URL="$(curl -fsSL https://api.github.com/repos/Kitware/CMake/releases/latest 2>/dev/null | grep -o 'https://github.com/Kitware/CMake/releases/download/[^"]*windows-x86_64\.zip' | head -n 1 || true)"
  CMAKE_URL="${CMAKE_URL:-https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-windows-x86_64.zip}"
  curl -fSL "$CMAKE_URL" -o /tmp/cmake-win.zip
  rm -rf /tmp/cmake-win-ext
  unzip -q -o /tmp/cmake-win.zip -d /tmp/cmake-win-ext
  cp -a /tmp/cmake-win-ext/cmake-*/* "$CMAKE_DIR/"
  rm -rf /tmp/cmake-win.zip /tmp/cmake-win-ext
fi

echo "==> [5/6] Registering Windows 10 SDK in Wine registry & fixing Platform.xml"
SDK_VER="$(ls -1 "$MSVC_DIR/Windows Kits/10/Include" | sort -V | tail -n 1)"
if [ -z "$SDK_VER" ]; then
  echo "No Windows Kits 10 Include version found under $MSVC_DIR/Windows Kits/10/Include" >&2
  exit 1
fi
KITS_ROOT_WIN="Z:${MSVC_DIR//\//\\}\\Windows Kits\\10\\"
WINEDEBUG=-all wine reg add "HKLM\\SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots" /v KitsRoot10 /t REG_SZ /d "$KITS_ROOT_WIN" /f >/dev/null
WINEDEBUG=-all wine reg add "HKLM\\SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots\\$SDK_VER" /f >/dev/null
WINEDEBUG=-all wine reg add "HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\Windows Kits\\Installed Roots" /v KitsRoot10 /t REG_SZ /d "$KITS_ROOT_WIN" /f >/dev/null
WINEDEBUG=-all wine reg add "HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\Windows Kits\\Installed Roots\\$SDK_VER" /f >/dev/null

PLAT_XML="$MSVC_DIR/Windows Kits/10/Platforms/UAP/$SDK_VER/Platform.xml"
if [ -f "$PLAT_XML" ]; then
  cp -n "$PLAT_XML" "$PLAT_XML.bak"
  python3 - "$MSVC_DIR/Windows Kits/10" "$SDK_VER" "$PLAT_XML" <<'EOF'
import xml.etree.ElementTree as ET, pathlib, sys
kits = pathlib.Path(sys.argv[1])
sdk_ver = sys.argv[2]
plat = pathlib.Path(sys.argv[3])
tree = ET.parse(plat)
missing = set()
for el in tree.getroot().findall(".//ApiContract"):
    name, ver = el.attrib["name"], el.attrib["version"]
    if not (kits / "References" / sdk_ver / name / ver / f"{name}.winmd").exists():
        missing.add(name)
if missing:
    lines = plat.read_text().splitlines(keepends=True)
    plat.write_text("".join(l for l in lines if not any(m in l for m in missing)))
    print(f"Filtered missing winmd contracts from Platform.xml: {sorted(missing)}")
EOF
fi

echo "==> [6/6] Installing Go nuget.exe wrapper at $NUGET_DIR/nuget.exe"
mkdir -p "$NUGET_DIR"
GOOS=windows GOARCH=amd64 go build -ldflags="-s -w" -o "$NUGET_DIR/nuget.exe" "$SCRIPT_DIR/src/nuget/main.go"

echo "Done! Run ./flutter-win.sh build windows --release inside your Flutter project."
