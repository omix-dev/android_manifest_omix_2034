# LineageOS 23.2 for the OMIX X2034 (MT6835)

Unofficial LineageOS 23.2 (Android 16, `BP4A`) build for the OMIX X2034
(MediaTek MT6835, ARM64, GKI 2.0 5.15 kernel, virtual A/B).

This repository is a normal LineageOS source tree plus two local projects:

| Path | Repository | Notes |
|---|---|---|
| `device/omix/X2034` | `omix-dev/android_device_omix_x2034` (`lineage-23`) | board config, recovery, kernel build scripts |
| `vendor/omix/X2034` | `omix-dev/android_vendor_omix_x2034` (`lineage-23`) | proprietary blobs extracted from the stock ROM |
| `kernel/gki-5.15` | `kernel/common` @ `android13-5.15-2024-11_r4` | GKI 5.15.167 kernel source |
| `kernel/gki-build` | `kernel/build` @ `main-kernel-build-2023` | kernel build scripts (`build.config*`) |
| `kernel/gki-root` | *(local scratch workspace)* | symlinks + `out/` + `dist/`, not synced by repo |

The local manifest is `.repo/local_manifests/omix_x2034.xml`.  `run_build.sh`
and `lk_inc.mk` at the top level are local helper files, not part of any
synced project.

Stock base: vendor partition from Android 13 (`TP1A.220624.014`, VNDK 33),
system side rebuilt as Android 16 with the stock MTK vendor blobs and the
stock MTK SELinux policy.

## Requirements

- Linux x86_64 host (Ubuntu 22.04+ recommended), 16 GB RAM, ~400 GB disk
- `repo`, `git-lfs`, OpenJDK 21, `ccache`, standard AOSP build packages
- An unlocked X2034 for flashing (fastboot only, no recovery partition)

## Checkout

```bash
mkdir -p ~/android/lineage && cd ~/android/lineage

repo init -u https://github.com/LineageOS/android.git -b lineage-23.2 --git-lfs

mkdir -p .repo/local_manifests
cp omix_x2034.xml .repo/local_manifests/     # this file is shipped at the repo root

repo sync -c -j8 --force-sync --no-clone-bundle --no-tags
```

`repo sync --force-sync` overwrites local changes in `device/omix/X2034` and
`vendor/omix/X2034`; commit/push them first if you change the trees.

Validate the merged manifest without syncing:

```bash
repo manifest -o /tmp/merged.xml
grep -E 'omix|gki-5\.15|gki-build' /tmp/merged.xml
```

### One-time kernel workspace setup

`build-kernel.sh` runs AOSP's `build/build.sh` from `kernel/gki-root`.
`kernel/common` and `kernel/build` are synced by repo, but `gki-root` is a
scratch workspace that has to be assembled once (this tree already has it):

```bash
mkdir -p kernel/gki-root/build
ln -sfn ../gki-5.15     kernel/gki-root/common
ln -sfn ../../prebuilts kernel/gki-root/prebuilts
for f in kernel/gki-build/* kernel/gki-build/.gitignore; do
    b=$(basename "$f")
    [ "$b" = .git ] || ln -sfn "$PWD/$f" "kernel/gki-root/build/$b"
done
ln -sfn ../../gki-build kernel/gki-root/build/kernel

# main-kernel-build-2023 no longer ships the classic build.sh helpers, so use
# the copies kept in the device tree.
rm -f kernel/gki-root/build/_setup_env.sh kernel/gki-root/build/copy_symbols.sh
cp device/omix/X2034/kernel/build-legacy/{build.sh,_setup_env.sh,copy_symbols.sh} \
   kernel/gki-root/build/
chmod +x kernel/gki-root/build/build.sh kernel/gki-root/build/copy_symbols.sh
```

Why the external build: the GKI image is built by AOSP `build.sh`
(`gki_defconfig`, KMI symbol-list trimming, LTO/CFI) which Lineage's
`kernel.mk` cannot reproduce.  `BoardConfig.mk` consumes the resulting
`Image.lz4` as `TARGET_PREBUILT_KERNEL` and points
`TARGET_PREBUILT_KERNEL_HEADERS` at the matching
`kernel/gki-root/dist/kernel-uapi-headers.tar.gz`.  See
`device/omix/X2034/README.md` for details.

## Build

```bash
./run_build.sh            # JOBS=8 ./run_build.sh to parallelise
```

`run_build.sh` runs, in order:

1. `device/omix/X2034/build-kernel.sh` – GKI kernel from source
2. `mka bacon` – ROM images and OTA
3. `device/omix/X2034/patch-vendor-policy.sh` – stage the stock MTK policy
   and drop the stale images
4. one final `mka bacon` – rebuild `vendor.img`, `vbmeta*`, `super.img` and
   the OTA **in a single make invocation**

Step 4 must stay a single invocation.  Every make run regenerates
`vendor.img` with a new build timestamp; building e.g. `vendorimage` and
`superimage` separately leaves `vbmeta_vendor.img` signed against an image
that no longer exists, and the bootloader then rejects the slot.

Manual equivalent:

```bash
device/omix/X2034/build-kernel.sh -j8
source build/envsetup.sh
lunch lineage_X2034-bp4a-userdebug
mka bacon -j8
source device/omix/X2034/patch-vendor-policy.sh
mka bacon -j8
```

Outputs (`out/target/product/X2034/`):

```
boot.img  init_boot.img  vendor_boot.img  dtbo.img
vbmeta.img  vbmeta_system.img  vbmeta_vendor.img  super.img
lineage-23.2-<date>-UNOFFICIAL-X2034.zip
```

## Flash

The device has **no recovery partition**; Lineage recovery is merged into
`vendor_boot.img`.  Always flash the whole vbmeta chain together (our images
are signed with the AOSP test key, the stock chained vbmeta is not).

```bash
adb reboot bootloader
WIPE=1 device/omix/X2034/flash.sh a     # recommended when coming from stock
```

Then boot recovery with `fastboot reboot recovery` (or the bootloader menu).
`adb` works in recovery without authorization; the recovery-only properties
(`ro.debuggable=1`, `ro.adb.secure=0`, `ro.build.type=userdebug`) are
appended to the stock `prop.default` in the vendor ramdisk.

Notes:

- `super.img` contains only slot `_a`; slot `_b` is empty.
- Do **not** use `fastboot -w` (host `make_f2fs` rejects non-sparse mode);
  `flash.sh` uses `fastboot erase userdata` + `fastboot erase metadata`.
- To restore stock, use `device/omix/X2034/flash-stock.sh`.
- The A/B OTA zip can be sideloaded from recovery, but see the slot `_b`
  caveat above.

## Known limitations

- SELinux is permissive for both boot and recovery (Android 13 vendor policy
  vs. Android 16 platform); a production build needs a matching vendor policy
  and an enforcing kernel.
- The build has been validated offline (AVB chain, `super.img` contents,
  payload hashes, ELF/module closure) but not yet verified on a physical
  device.  Keep a stock ROM/fastboot image set for recovery from a bad
  flash.
- `dtbo.img` comes from the stock ROM (re-signed); `prebuilt/dtbo.img` differs
  from the `V.X2034.20250522.A` package only by one NFC I2C clock-frequency
  property.

## Further documentation

`device/omix/X2034/README.md` is the authoritative document for the device
tree: vendor blob staging, recovery layout, AVB details, build-kernel.sh,
`extract-vendor-boot.sh`, and the flash helpers.
