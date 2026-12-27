#!/bin/bash
# Doi bundle ID hang loat (pbxproj + entitlements + Info.plist + Swift hard-code)
# de tu ky IPA bang Apple ID free, va tuy chon go App Group/HealthKit.
#
# Dung:
#   ./Scripts/fix-for-free-signing.sh --bundle-id com.tenban.harnessmobile
#   ./Scripts/fix-for-free-signing.sh --bundle-id com.tenban.harnessmobile --strip-entitlements
#   ./Scripts/fix-for-free-signing.sh --strip-entitlements
#
# Mac dinh repo dung: com.llf.harnessmobile / group.com.llf.harnessmobile.share
# Luu y: --strip-entitlements se lam mat tinh nang dung chung du lieu qua App Group
#        (Share/Live Activity) va HealthKit. Chi dung khi ky free bi loi provisioning.
set -euo pipefail

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"

NEW_ID=""
STRIP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bundle-id) NEW_ID="$2"; shift 2 ;;
    --strip-entitlements) STRIP=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

OLD_PREFIX="com.llf.harnessmobile"

if [ -n "$NEW_ID" ]; then
  echo "==> Doi $OLD_PREFIX -> $NEW_ID (kem group.$NEW_ID.share)"
  # Thay trong pbxproj, plist, entitlements va Swift (gom ca appGroupID hard-code
  # va BGTask identifier khop voi Info.plist). Khong dung vao Vendor/ upstream.
  grep -rl "$OLD_PREFIX" \
    --include='*.pbxproj' --include='*.plist' --include='*.entitlements' --include='*.swift' \
    HarnessMobile.xcodeproj HarnessMobile HarnessMobileShare HarnessMobileLiveActivity HarnessMobileTests HarnessMobileUITests 2>/dev/null \
  | while IFS= read -r f; do
      perl -pi -e "s/\Q$OLD_PREFIX\E/$NEW_ID/g" "$f"
    done
  echo "==> Da thay xong. Kiem tra nhanh:"
  grep -rn "$NEW_ID" HarnessMobile.xcodeproj/project.pbxproj | head -5 || true
fi

if [ "$STRIP" = "1" ]; then
  echo "==> Go App Group + HealthKit khoi cac file entitlements"
  for f in HarnessMobile/HarnessMobile.entitlements \
           HarnessMobileShare/HarnessMobileShare.entitlements \
           HarnessMobileLiveActivity/HarnessMobileLiveActivity.entitlements; do
    [ -f "$f" ] || continue
    plutil -remove com.apple.security.application-groups "$f" 2>/dev/null || true
    plutil -remove com.apple.developer.healthkit "$f" 2>/dev/null || true
    echo "  stripped: $f"
  done
fi

echo "Xong. Nho xem lai git diff truoc khi build."
