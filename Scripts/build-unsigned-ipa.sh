#!/bin/bash
# Build HarnessMobile thanh IPA unsigned tren macOS (may that hoac CI macos runner).
# Dat file nay vao repo Scripts/build-unsigned-ipa.sh roi chay:
#   ./Scripts/build-unsigned-ipa.sh
# Ket qua: HarnessMobile-unsigned.ipa o thu muc goc repo.
# Lenh nay KHONG dung Theos/ldid: repo la project Xcode/SwiftUI, nen build bang
# xcodebuild voi CODE_SIGNING_ALLOWED=NO roi dong Payload/ thanh .ipa.
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "error: script nay can macOS + Xcode (xcodebuild). Tren Linux/Windows hay dung GitHub Actions macos runner." >&2
  echo "       Xem .github/workflows/build-unsigned-ipa.yml" >&2
  exit 1
fi

command -v xcodebuild >/dev/null 2>&1 || { echo "error: khong thay xcodebuild. Hay cai Xcode (hoac Xcode-beta) roi xcode-select -p" >&2; exit 1; }

# build-ish-sandbox.sh goi cung /usr/bin/jq
if [ ! -x /usr/bin/jq ]; then
  if command -v brew >/dev/null 2>&1; then
    brew install jq meson ninja libarchive ripgrep || true
    if [ -x "$(brew --prefix jq)/bin/jq" ]; then
      sudo ln -sf "$(brew --prefix jq)/bin/jq" /usr/bin/jq || echo "warning: khong tao duoc /usr/bin/jq, build-ish co the dung o day" >&2
    fi
  else
    echo "error: thieu /usr/bin/jq va khong co Homebrew de cai" >&2; exit 1
  fi
fi

# rg bat buoc cho buoc audit trong Xcode project (Scripts/audit-no-remote-execution.sh)
if ! command -v rg >/dev/null 2>&1 && command -v brew >/dev/null 2>&1; then
  brew install ripgrep || true
fi

echo "==> Fetch upstream OpenMinis / ish-arm64 / deepseek-harness"
./Scripts/fetch-upstreams.sh

# LLVM clang + ld.lld cua Homebrew la bat buoc cho ARM64 Linux VDSO trong build-ish-sandbox.sh
if [ ! -x /opt/homebrew/opt/llvm/bin/clang ] && [ ! -x /usr/local/opt/llvm/bin/clang ] && [ ! -x /opt/local/bin/clang ]; then
  if command -v brew >/dev/null 2>&1; then
    echo "==> Cai LLVM (Homebrew) cho iSH VDSO"
    brew install llvm
  else
    echo "error: thieu LLVM clang Homebrew (/opt/homebrew/opt/llvm/bin/clang). Hay chay: brew install llvm" >&2
    exit 1
  fi
fi
if [ -x /opt/homebrew/opt/llvm/bin/clang ]; then
  export PATH="/opt/homebrew/opt/llvm/bin:$PATH"
elif [ -x /usr/local/opt/llvm/bin/clang ]; then
  export PATH="/usr/local/opt/llvm/bin:$PATH"
fi

# ld.lld: tren Homebrew moi no nam o formula "lld" rieng, khong con trong "llvm"
if ! command -v ld.lld >/dev/null 2>&1; then
  if [ -x /opt/homebrew/opt/lld/bin/ld.lld ]; then
    export PATH="/opt/homebrew/opt/lld/bin:$PATH"
  elif [ -x /usr/local/opt/lld/bin/ld.lld ]; then
    export PATH="/usr/local/opt/lld/bin:$PATH"
  elif command -v brew >/dev/null 2>&1; then
    echo "==> Cai lld (Homebrew) cho iSH VDSO"
    brew install lld
    export PATH="$(brew --prefix lld)/bin:$PATH"
  else
    echo "error: thieu ld.lld. Hay chay: brew install lld" >&2
    exit 1
  fi
fi

echo "==> Build HarnessISH.xcframework + alpine rootfs (bat buoc, repo khong kem san)"
./Scripts/build-ish-sandbox.sh all

# Artifact vua build bang toolchain cua CI (khac may tac gia) se khac hash trong
# Dependencies/artifacts.lock.json nen buoc audit trong Xcode se bao mismatch.
# Cap nhat lock bang chinh script cua repo (chi sua file trong CI workspace).
echo "==> Refresh artifact locks cho dung hash vua build"
./Scripts/record-artifact.sh Vendor/OpenMinisISH/Artifacts/HarnessISH.xcframework.zip openminis-ishArm64
./Scripts/record-artifact.sh Vendor/OpenMinisISH/Artifacts/RootfsPatch.bundle.zip ishArm64
./Scripts/record-artifact.sh Vendor/OpenMinisISH/Artifacts/alpine-rootfs.zip alpineRootfs-openminis-ishArm64

echo "==> xcodebuild unsigned (arm64, iphoneos)"
DERIVED="$(mktemp -d /tmp/harnessmobile-deriveddata.XXXXXX)"
xcodebuild \
  -project HarnessMobile.xcodeproj \
  -scheme HarnessMobile \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build

APP="$(find "$DERIVED/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' | head -n 1)"
[ -n "$APP" ] || { echo "error: khong tim thay .app trong $DERIVED" >&2; exit 1; }
echo "==> App: $APP"

# Bo moi chu ky (unsigned that) truoc khi dong IPA
find "$APP" -name _CodeSignature -type d -prune -exec rm -rf {} + 2>/dev/null || true
find "$APP" -name SC_Info -type d -prune -exec rm -rf {} + 2>/dev/null || true
rm -rf "$APP/embedded.mobileprovision" 2>/dev/null || true

rm -rf Payload HarnessMobile-unsigned.ipa
mkdir -p Payload
cp -R "$APP" Payload/

# Kem file entitlements vao trong .app (application.entitlements + entitlements.plist)
# de TrollStore/tool ky lai doc duoc App Group, HealthKit, Keychain groups.
# Mach-O unsigned khong mang blob entitlements.
APP_BUNDLE="$(find Payload -maxdepth 1 -name '*.app' | head -n 1)"
if [ -n "$APP_BUNDLE" ] && [ -f HarnessMobile/HarnessMobile.entitlements ]; then
  cp HarnessMobile/HarnessMobile.entitlements "$APP_BUNDLE/application.entitlements"
  cp HarnessMobile/HarnessMobile.entitlements "$APP_BUNDLE/entitlements.plist"
  echo "==> Da kem entitlements vao $APP_BUNDLE"
fi

# Kem entitlements cho cac appex (Share/LiveActivity) neu co trong ban build.
if [ -d "$APP_BUNDLE/PlugIns" ]; then
  for appex_bundle in "$APP_BUNDLE"/PlugIns/*.appex; do
    [ -d "$appex_bundle" ] || continue
    case "$(basename "$appex_bundle")" in
      *Share*) src_ent="HarnessMobileShare/HarnessMobileShare.entitlements" ;;
      *LiveActivity*) src_ent="HarnessMobileLiveActivity/HarnessMobileLiveActivity.entitlements" ;;
      *) continue ;;
    esac
    if [ -f "$src_ent" ]; then
      cp "$src_ent" "$appex_bundle/application.entitlements"
      cp "$src_ent" "$appex_bundle/entitlements.plist"
      echo "==> Da kem entitlements vao $appex_bundle"
    fi
  done
fi

# Ky ad-hoc (nhung entitlements vao Mach-O) de TrollStore doc duoc quyen khi cai.
# Neu codesign loi thi van dung ban chua ky (TrollStore se tu ky lai).
for appex_bundle in "$APP_BUNDLE"/PlugIns/*.appex; do
  [ -d "$appex_bundle" ] || continue
  case "$(basename "$appex_bundle")" in
    *Share*) appex_ent="HarnessMobileShare/HarnessMobileShare.entitlements" ;;
    *LiveActivity*) appex_ent="HarnessMobileLiveActivity/HarnessMobileLiveActivity.entitlements" ;;
    *) appex_ent="" ;;
  esac
  if [ -n "$appex_ent" ] && [ -f "$appex_ent" ]; then
    codesign --force --sign - --timestamp=none --entitlements "$appex_ent" "$appex_bundle" \
      && echo "==> Da ky nhung entitlements: $appex_bundle" \
      || { echo "error: codesign appex loi ($appex_bundle) - dung build de tranh IPA mat entitlements" >&2; exit 1; }
  fi
done
if [ -f "$APP_BUNDLE/application.entitlements" ]; then
  codesign --force --sign - --timestamp=none --entitlements "$APP_BUNDLE/application.entitlements" "$APP_BUNDLE" \
    && echo "==> Da ky nhung entitlements: $APP_BUNDLE" \
    || { echo "error: codesign app loi - dung build de tranh IPA mat entitlements" >&2; exit 1; }
fi

zip -qry HarnessMobile-unsigned.ipa Payload
rm -rf Payload
ls -lh HarnessMobile-unsigned.ipa
echo "Xong. Mang file nay di ky lai bang AltStore/SideStore/Sideloadly (Apple ID free) hoac chung chi Developer cua ban."
