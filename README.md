# OMIX X2034 — LineageOS 23.2 local manifest

Local manifest, build driver and notes for an unofficial LineageOS 23.2
(Android 16, `BP4A`) build on the **OMIX X2034** (MediaTek MT6835, ARM64,
GKI 2.0 5.15 kernel, virtual A/B).

This repository is **not** a full LineageOS manifest.  It is meant to be
cloned into `.repo/local_manifests/` of a LineageOS 23.2 checkout, where it
adds the device/vendor trees and the GKI kernel sources.

| File | Purpose |
|---|---|
| `omix_x2034.xml` | the local manifest (device, vendor, kernel sources) |
| `run_build.sh` | one-shot kernel + ROM + vendor-policy + final OTA build |
| `README.md` | this file |

The device tree itself (`device/omix/X2034/README.md`) is the authoritative
document for the board config, recovery layout, AVB details and flashing.

## Projects added by the manifest

| Path | Repository | Revision |
|---|---|---|
| `device/omix/X2034` | `omix-dev/android_device_omix_x2034` | `lineage-23` |
| `vendor/omix/X2034` | `omix-dev/android_vendor_omix_x2034` | `lineage-23` |
| `kernel/gki-5.15` | `kernel/common` (AOSP) | `refs/tags/android13-5.15-2024-11_r4` |
| `kernel/gki-build` | `kernel/build` (AOSP) | `refs/heads/main-kernel-build-2023` |

`kernel/gki-root` is **not** a repo project: it is a small local scratch
workspace (symlinks + `out/` + `dist/`) created once, see below.

Stock base: vendor partition from Android 13 (`TP1A.220624.014`, VNDK 33);
the system side is rebuilt as Android 16 against the stock MTK vendor blobs
and the stock MTK SELinux policy.

## Install from a prebuilt release

Finished builds are published on the repository's Releases page:

<https://github.com/omix-dev/android_manifest_omix_2034/releases>

Download these files of the desired release into one directory:

| Asset | Purpose |
|---|---|
| `lineage-23.2-<date>-UNOFFICIAL-X2034.zip` | full ROM package for `adb sideload` (A/B Virtual A/B payload; updates boot chain and dynamic partitions) |
| `boot.img` | GKI 5.15 kernel (`boot_a`) |
| `init_boot.img` | generic first-stage ramdisk (`init_boot_a`) |
| `vendor_boot.img` | Lineage recovery + vendor ramdisk/fastbootd (`vendor_boot_a`) |
| `dtbo.img` | device tree overlay (`dtbo_a`) |
| `vbmeta.img` | top-level AVB metadata (`vbmeta_a`) |
| `vbmeta_system.img` | `system`/`system_ext`/`product` AVB metadata (`vbmeta_system_a`) |
| `vbmeta_vendor.img` | `vendor`/`vendor_dlkm`/`odm_dlkm` AVB metadata (`vbmeta_vendor_a`) |

If the release is packaged as one archive instead of separate assets, extract
it so the files are in one directory.  If the release includes a `SHA256SUMS`
file, verify the downloads first:

```bash
sha256sum -c SHA256SUMS
```

You need the bootloader **unlocked** and Android platform-tools (`adb`,
`fastboot`) installed.  A clean install erases all user data.

### 1. Flash the recovery / boot chain with fastboot

Boot into the bootloader with `adb reboot bootloader`, or power off and use
the hardware key combo / bootloader menu.  Confirm the device is connected and
identified as an X2034:

```bash
fastboot devices
fastboot getvar product             # should report X2034
```

Then flash the boot chain and Lineage recovery from the directory containing
the images:

```bash
fastboot set_active a
fastboot flash boot_a          boot.img
fastboot flash init_boot_a     init_boot.img
fastboot flash vendor_boot_a   vendor_boot.img
fastboot flash dtbo_a          dtbo.img
fastboot --disable-verity --disable-verification flash vbmeta_a        vbmeta.img
fastboot --disable-verity --disable-verification flash vbmeta_system_a vbmeta_system.img
fastboot --disable-verity --disable-verification flash vbmeta_vendor_a vbmeta_vendor.img
fastboot reboot recovery
```

The device has **no recovery partition**; Lineage recovery is merged into
`vendor_boot.img`, so the last command boots recovery directly.  Always flash
the whole vbmeta chain together (our images are signed with the AOSP test key,
the stock chained vbmeta is not).

### 2. Wipe data in recovery

In Lineage recovery (use the volume buttons to move and the power button to
select):

1. Select **Factory reset**, then **Format data/factory reset**. On the
   "Format user data?" confirmation screen select **Format data** (not
   Cancel). This removes encryption and erases all user data; it formats
   `/data`, `/metadata` and `/cache` if present.
2. Return to the main menu.

### 3. Sideload the ROM package

On the device select **Apply update**, then **Apply from ADB**.  On the host
machine run:

```bash
adb devices                         # shows the device in "sideload" state
adb -d sideload lineage-23.2-<date>-UNOFFICIAL-X2034.zip
```

The full OTA payload updates the complete boot chain (`boot`, `init_boot`,
`vendor_boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `vbmeta_vendor`) and all
dynamic partitions (`system`, `system_ext`, `product`, `vendor`,
`vendor_dlkm`, `odm_dlkm`, `system_dlkm`) on the inactive slot, then switches
the active slot on reboot.  The install is complete when recovery reports
success; if recovery asks whether to reboot to recovery to install additional
packages, choose **No** unless you have an add-on to install.  On the host,
`adb` may stop at 47% with `adb: failed to read command: Success` — this is
normal and the install succeeded when recovery says so.

Then select **Reboot system now**.  The active slot switches to the freshly
installed slot (`_b` if you started from `_a`); subsequent sideload updates
alternate slots.  First boot can take several minutes.

### 4. Verify the installation

After the device boots:

```bash
adb shell getprop sys.boot_completed   # 1
adb shell getenforce                   # Enforcing
adb shell getprop ro.boot.slot_suffix  # _b (if installed from _a)
```

Normal Android boot runs SELinux **enforcing**.  Recovery is intentionally
permissive for recovery domains (the stock MTK Android 13 recovery policy
lacks Android 16 entries); this does not affect normal Android boot.  Root
`adb` works in recovery without authorization.  (Note: `getenforce` in
recovery may still print `Enforcing` because the shared cmdline has no
permissive token; all recovery domains are marked permissive in the
recovery-only `/sepolicy`.)

Subsequent LineageOS updates use the same standard flow: boot Lineage
recovery (from the installed ROM) and sideload the new zip; no fastboot step
is needed.

## Build requirements

- Linux x86_64 host (Ubuntu 22.04+ recommended), 16 GB RAM, ~400 GB disk
- `repo`, `git-lfs`, OpenJDK 21, `ccache`, standard AOSP build packages
- An unlocked X2034 for flashing (there is no recovery partition; Lineage
  recovery lives in `vendor_boot.img`)

## Checkout

```bash
mkdir -p ~/android/lineage && cd ~/android/lineage

repo init -u https://github.com/LineageOS/android.git -b lineage-23.2 --git-lfs

# Add this repository as the local manifest (clone into the existing dir).
mkdir -p .repo/local_manifests
git clone https://github.com/omix-dev/android_manifest_omix_2034 .repo/local_manifests

repo sync -c -j8 --force-sync --no-clone-bundle
```

If you do not want to clone the manifest repo, copy `omix_x2034.xml` into
`.repo/local_manifests/` manually instead.

Validate the merged manifest without syncing:

```bash
repo manifest -o /tmp/merged.xml
grep -E 'omix|gki-5\.15|gki-build' /tmp/merged.xml
```

`repo sync --force-sync` overwrites local changes in `device/omix/X2034`
and `vendor/omix/X2034`; commit/push them first if you modify the trees.

Convenience: symlink the build driver to the tree root so `./run_build.sh`
works as the device docs describe:

```bash
ln -sfn .repo/local_manifests/run_build.sh run_build.sh
```

`run_build.sh` locates the repo root by walking up to `.repo`, so it works
both from `.repo/local_manifests/` and through the symlink.

### One-time kernel workspace setup

`device/omix/X2034/build-kernel.sh` runs AOSP's `build/build.sh` from
`kernel/gki-root`.  `kernel/gki-5.15` and `kernel/gki-build` are synced by
repo, but `gki-root` is a scratch workspace that has to be assembled once:

```bash
mkdir -p kernel/gki-root/build
ln -sfn ../gki-5.15      kernel/gki-root/common
ln -sfn ../../prebuilts  kernel/gki-root/prebuilts
for f in kernel/gki-build/* kernel/gki-build/.gitignore; do
    b=$(basename "$f")
    [ "$b" = .git ] || ln -sfn "../../gki-build/$b" "kernel/gki-root/build/$b"
done
ln -sfn ../../gki-build kernel/gki-root/build/kernel

# main-kernel-build-2023 no longer ships the classic build.sh helpers, so use
# the copies kept in the device tree (device/omix/X2034/kernel/build-legacy).
rm -f kernel/gki-root/build/build.sh \
      kernel/gki-root/build/_setup_env.sh \
      kernel/gki-root/build/copy_symbols.sh
cp device/omix/X2034/kernel/build-legacy/{build.sh,_setup_env.sh,copy_symbols.sh} \
   kernel/gki-root/build/
chmod +x kernel/gki-root/build/build.sh kernel/gki-root/build/copy_symbols.sh

# build.sh also needs the ABI helper that main-kernel-build-2023 dropped;
# build-kernel.sh installs it from the same build-legacy directory, or it can
# be copied by hand:
cp device/omix/X2034/kernel/build-legacy/compare_to_symbol_list \
   kernel/gki-root/build/abi/
chmod +x kernel/gki-root/build/abi/compare_to_symbol_list
```

## Build

```bash
./run_build.sh              # or .repo/local_manifests/run_build.sh
JOBS=8 ./run_build.sh       # parallelise
```

On a clean tree the script first builds the Android host tool `soong_zip`
(AOSP's kernel `build.sh` needs it) and only then the kernel.

`run_build.sh` runs, in order:

1. `device/omix/X2034/build-kernel.sh` — GKI kernel from source
2. `mka bacon` — ROM images and OTA
3. `device/omix/X2034/patch-vendor-policy.sh` — stage the stock MTK policy
   and drop the stale images
4. one final `mka bacon` — rebuild `vendor.img`, `vbmeta*`, `super.img` and
   the OTA **in a single make invocation**

Step 4 must stay a single invocation.  Every make run regenerates
`vendor.img` with a new build timestamp; building e.g. `vendorimage` and
`superimage` separately leaves `vbmeta_vendor.img` signed against an image
that no longer exists, and the bootloader then rejects the slot.

Why the kernel is built outside `kernel.mk`: the GKI image is produced by
AOSP `build.sh` (`gki_defconfig`, KMI symbol-list trimming, LTO/CFI), which
Lineage's `kernel.mk` cannot reproduce.  `BoardConfig.mk` consumes the
resulting `Image.lz4` as `TARGET_PREBUILT_KERNEL` and points
`TARGET_PREBUILT_KERNEL_HEADERS` at the matching
`kernel/gki-root/dist/kernel-uapi-headers.tar.gz`.  That is the documented
way to declare an externally built kernel, so `kernel.mk` no longer prints
its "deprecated prebuilt kernel" warning.

Manual equivalent:

```bash
device/omix/X2034/build-kernel.sh -j8
source build/envsetup.sh
lunch lineage_X2034-bp4a-userdebug
mka bacon -j8
device/omix/X2034/patch-vendor-policy.sh
mka bacon -j8
```

Outputs (`out/target/product/X2034/`):

```
boot.img  init_boot.img  vendor_boot.img  dtbo.img
vbmeta.img  vbmeta_system.img  vbmeta_vendor.img  super.img
lineage-23.2-<date>-UNOFFICIAL-X2034.zip
```

## Flash a local build

Build outputs are in `out/target/product/X2034/`.  Use the same standard
recovery + sideload flow as in *Install from a prebuilt release* above:

1. Flash `boot.img`, `init_boot.img`, `vendor_boot.img`, `dtbo.img` and the
   `vbmeta*.img` chain from `out/target/product/X2034/` with the fastboot
   commands from step 1 above (explicit `_a` targets slot A), then
   `fastboot reboot recovery`.
2. In recovery, select **Factory reset → Format data/factory reset**, then
   select **Format data** on the confirmation screen.
3. Select **Apply update → Apply from ADB**, then sideload the built package:

```bash
adb -d sideload out/target/product/X2034/lineage-23.2-<date>-UNOFFICIAL-X2034.zip
```

4. Reboot to system.

`adb` works in recovery without authorization; the recovery-only properties
(`ro.debuggable=1`, `ro.adb.secure=0`, `ro.build.type=userdebug`) are
appended to the stock `prop.default` in the vendor ramdisk.

The device has **no recovery partition**; Lineage recovery is merged into
`vendor_boot.img`.  Always flash the whole vbmeta chain together (our images
are signed with the AOSP test key, the stock chained vbmeta is not).

Notes:

- Do **not** use `fastboot -w` (host `make_f2fs` rejects non-sparse mode);
  recovery's Format data handles `/data` and `/metadata`.
- Full raw fastboot flashing (including `super.img` and
  `fastboot erase userdata` / `fastboot erase metadata`) is still possible
  for development/emergency recovery; see the device README's *Flash*
  section.  That is not the normal installation path.
- To restore stock, flash the stock package's `super` and boot chain.

## Known limitations

- SELinux: normal Android boot runs **enforcing** (the vendor policy is
  rebuilt with the Android 16 compatibility fixes and the `vendor_boot`
  cmdline has no `androidboot.selinux=permissive` token).  Recovery runs
  permissive for all recovery domains by design because the stock MTK
  Android 13 recovery policy cannot satisfy Android 16; this does not affect
  normal Android boot.
- The build has been verified on a physical X2034: Android boot enforcing
  (`getenforce=Enforcing`, `sys.boot_completed=1`), recovery/fastbootd/ADB
  re-entry, and flashing.  Keep a stock ROM/fastboot image set for recovery
  from a bad flash.  Known non-blocking boot AVCs: 7 `init_insmod_sh` denials
  from the MTK module-load helper (modules still load; no
  system_server/zygote/HAL denials).
- `dtbo.img` comes from the stock ROM (re-signed); `prebuilt/dtbo.img` differs
  from the `V.X2034.20250522.A` package only by one NFC I2C clock-frequency
  property.

## Further documentation

`device/omix/X2034/README.md` is the authoritative document for the device
tree: vendor blob staging, recovery layout, AVB details, `build-kernel.sh`,
`extract-vendor-boot.sh`, and the flashing steps.
