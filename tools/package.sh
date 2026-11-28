#!/bin/sh
# Builds a .deb without fakeroot (useful in sandboxes / CI where libfakeroot cannot run).
# Normal route: `make package`.
#
#   tools/package.sh [variant]
#
#   universal (default)  armv6 + armv7 in one fat binary; installs on every iPod touch 2G-5G.
#                        The postinst enables the background service only on devices that cannot multitask.
#   armv6                iPod touch 2G only (iOS 4.2.1): smallest armv6 build, includes the tempod service.
#   armv7                iPod touch 3G / 4G / 5G (iOS 5 - 9): armv7 only, no tempod service (not needed there).
#
# Output: packages/com.ios4music.tempo_<version>_iphoneos-arm[_armv6|_armv7].deb
set -e
cd "$(dirname "$0")/.."
export THEOS="${THEOS:-$HOME/theos}"

VARIANT="${1:-universal}"
case "$VARIANT" in
    universal|all)              ARCHS_="armv6 armv7"; SUFFIX="";        WANT="armv6,armv7"; SERVICE=1 ;;
    armv6|ipod2g|ipod2)         ARCHS_="armv6";       SUFFIX="_armv6";  WANT="armv6";       SERVICE=1 ;;
    armv7|ipod3|ipod4|ipod5)    ARCHS_="armv7";       SUFFIX="_armv7";  WANT="armv7";       SERVICE=0 ;;
    *) echo "usage: $0 [universal|armv6|armv7]" >&2; exit 2 ;;
esac

rm -rf .theos                                  # never reuse binaries built for another variant
# Stages .theos/_ (the final fakeroot step may fail; that's fine). Theos' own .deb goes to a scratch dir
# so a failed fakeroot step can never leave a stub in packages/.
make ARCHS="$ARCHS_" THEOS_PACKAGE_DIR="$PWD/.theos/pkg-scratch" package >/dev/null 2>&1 || true
[ -f .theos/_/DEBIAN/control ] || { echo "staging failed - run 'make ARCHS=\"$ARCHS_\"' to see why" >&2; exit 1; }

if [ "$SERVICE" = 0 ]; then
    rm -f .theos/_/usr/libexec/tempod .theos/_/Library/LaunchDaemons/com.ios4music.tempod.plist
    rmdir .theos/_/usr/libexec .theos/_/usr .theos/_/Library/LaunchDaemons .theos/_/Library 2>/dev/null || true
fi

python3 tools/verify_binary.py .theos/_/Applications/Tempo.app/Tempo "$WANT" >/dev/null \
    || { python3 tools/verify_binary.py .theos/_/Applications/Tempo.app/Tempo "$WANT"; exit 1; }
if [ "$SERVICE" = 1 ]; then
    python3 tools/verify_binary.py .theos/_/usr/libexec/tempod "$WANT" >/dev/null \
        || { python3 tools/verify_binary.py .theos/_/usr/libexec/tempod "$WANT"; exit 1; }
fi

mkdir -p packages
VER=$(sed -n 's/^Version: //p' .theos/_/DEBIAN/control)
OUT="packages/com.ios4music.tempo_${VER}_iphoneos-arm${SUFFIX}.deb"
rm -f "$OUT"
dpkg-deb --root-owner-group -Zgzip -b .theos/_ "$OUT" >/dev/null
echo "built $OUT ($(du -k "$OUT" | cut -f1) KB, slices: $WANT, service: $([ "$SERVICE" = 1 ] && echo included || echo none))"
