#!/bin/bash
#
# Full X2034 build:
#   1. build the GKI 2.0 kernel from kernel/gki-5.15 (no prebuilt kernel blob)
#   2. build the ROM (boot.img consumes the kernel built in step 1)
#   3. stage the stock MTK vendor SELinux policy and drop the stale images
#   4. one final make invocation rebuilds vendor/vbmeta/super and the OTA so
#      every AVB digest matches the image that is actually shipped
#
# This script lives in .repo/local_manifests (the manifest repo) and is often
# symlinked to the tree root.  Walk up until we find the repo root instead of
# assuming the script directory is it.
_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOP="$_here"
while [ ! -d "$TOP/.repo" ] || [ ! -f "$TOP/build/envsetup.sh" ]; do
    if [ "$TOP" = "/" ]; then
        echo "error: cannot locate the LineageOS tree root from $_here" >&2
        exit 1
    fi
    TOP="$(dirname "$TOP")"
done
cd "$TOP" || exit 1
export LC_ALL=C
export LANG=C
export LANGUAGE=C
export GOMAXPROCS=4
export GOGC=50
JOBS="${JOBS:-4}"

# On a clean tree the kernel build would fail: AOSP's build.sh calls soong_zip,
# an Android host tool that does not exist yet.  Build it once in a subshell so
# the Android build environment does not leak into the kernel build (which is
# designed to run in a plain shell).
if [ ! -x "$TOP/out/host/linux-x86/bin/soong_zip" ]; then
    echo "==> building host tool soong_zip (first build)"
    (
        source build/envsetup.sh
        lunch lineage_X2034-bp4a-userdebug
        m soong_zip -j"${JOBS}"
    ) || exit 1
fi

# 1) GKI kernel from source.  BoardConfig.mk hard-fails if this is missing.
device/omix/X2034/build-kernel.sh -j"${JOBS}" || exit 1

source build/envsetup.sh
lunch lineage_X2034-bp4a-userdebug || exit 1

# 2) ROM
mka bacon -j"${JOBS}" || exit 1

# 3) Vendor policy patch: stage the stock policy and remove the stale images.
#    Run it as a subprocess: it sets up its own environment and must not leak
#    `set -e` into this script.
device/omix/X2034/patch-vendor-policy.sh || exit 1

# 4) Final pass: rebuild vendor.img, the chained vbmeta images, super.img and
#    the OTA zip in one invocation.  Everything must be rebuilt together: a
#    separate `m vendorimage` / `m superimage` regenerates vendor.img with a
#    new build timestamp, so vbmeta_vendor would no longer match it.
mka bacon -j"${JOBS}" || exit 1

# super.img is built by the final bacon itself because BoardConfig.mk sets
# BOARD_BUILD_SUPER_IMAGE_BY_DEFAULT := true.  Do NOT run a separate
# `m superimage` afterwards: every make invocation re-generates vendor.img
# with a new build timestamp, so it would overwrite the vendor image that
# vbmeta_vendor was signed against, breaking the AVB chain for fastboot
# flashing.
