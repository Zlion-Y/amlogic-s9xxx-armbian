#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "Image check failed at line $LINENO: $BASH_COMMAND" >&2' ERR

image=$1
source_tree=$2
release=6.12.119-ophub
work=$(mktemp -d)
loop=
cleanup() {
    for path in "$work/root/boot" "$work/root"; do
        if mountpoint -q "$path"; then umount "$path" || return; fi
    done
    if [[ -n "$loop" ]]; then losetup -d "$loop" || return; fi
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir -p "$work/root" "$work/kernel"
gzip -dc -- "$image" | dd of="$work/image.img" bs=4M iflag=fullblock conv=sparse status=none
loop=$(losetup --find --show --read-only --partscan "$work/image.img")
fsck.fat -n "${loop}p1"
e2fsck -fn "${loop}p2"
root=$work/root
mount -o ro,noload "${loop}p2" "$root"
mount -o ro "${loop}p1" "$root/boot"
boot=$root/boot

board=$source_tree/build-armbian/armbian-files/different-files/w152d
cmp "$boot/aml_autoscript" "$board/bootfs/aml_autoscript"
dumpimage -T script -p 0 -o "$work/aml_autoscript.cmd" "$boot/aml_autoscript"
cmp -i 8:0 "$work/aml_autoscript.cmd" "$board/bootfs/aml_autoscript.cmd"
grep -Fx 'LINUX=/zImage' "$boot/uEnv.txt"
grep -Fx 'INITRD=/uInitrd' "$boot/uEnv.txt"
grep -Fx 'FDT=/dtb/amlogic/meson-gxlx4-w152d.dtb' "$boot/uEnv.txt"
uuid=$(blkid -p -s UUID -o value "${loop}p2")
grep -E "^APPEND=.*root=UUID=$uuid .*console=ttyAML0,921600n8 .*console=tty1([[:space:]]|$)" "$boot/uEnv.txt"
grep -E "^UUID=$uuid[[:space:]]+/[[:space:]]+ext4" "$root/etc/fstab"
test "$(stat -c %s "$boot/zImage")" -le 52428800
test "$(stat -c %s "$boot/uInitrd")" -le 25165824
cmp "$boot/uInitrd" "$boot/uInitrd-$release"
cmp "$boot/zImage" "$boot/vmlinuz-$release"
grep -Ex "KERNEL_REPO='(https://github.com/)?ophub/kernel'" "$root/etc/ophub-release"
grep -Fx "BOARD='w152d'" "$root/etc/ophub-release"

for symbol in AMLOGIC_W152D_THERMAL ARM_W152D_CPUFREQ COMMON_CLK_W152D_MALI DRM_W152D DRM_LIMA; do
    grep -Fx "CONFIG_$symbol=m" "$boot/config-$release"
done
grep -Fx CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y "$boot/config-$release"
grep -Fx CONFIG_THERMAL_HWMON=y "$boot/config-$release"
tar -xf "$source_tree/candidate/$release.tar.gz" -C "$work/kernel"
kernel_packages=$(find "$work/kernel" -name "modules-$release.tar.gz")
test -f "$kernel_packages"
mkdir "$work/modules"
tar -xf "$kernel_packages" -C "$work/modules"
modroot="$root/usr/lib/modules/$release"
for name in w152d_gpu_clk w152d_drm w152d_thermal w152d_cpufreq lima sprdwl_ng; do
    module=$(find "$modroot" -name "$name.ko*" -type f)
    generated=$(find "$work/modules/$release" -name "$name.ko*" -type f)
    test -f "$module"
    test -f "$generated"
    cmp "$module" "$generated"
    read -r module_release extra < <(modinfo -F vermagic "$module")
    test "$module_release" = "$release"
    sha256sum "$module" | sed "s|  $root/|  |"
    modprobe -d "$root" -S "$release" --show-depends "$name"
done
test -x "$root/etc/init.d/sysfsutils"
for relative in modules-load.d/w152d-dvfs.conf modules-load.d/w152d-display.conf modules-load.d/w152d-thermal.conf \
                modprobe.d/w152d-gpu-hdmi.conf sysfs.d/50-w152d-cpufreq.conf default/cpufrequtils \
                systemd/system/console-setup.service.d/10-w152d-boot-order.conf unisoc_cp2log_config.txt; do
    cmp "$root/etc/$relative" "$board/rootfs/etc/$relative"
done
test "$(cat "$root/etc/modules-load.d/w152d.conf")" = sprdwl_ng
test "$(readlink "$root/etc/systemd/system/multi-user.target.wants/armbian-front-panel.service")" = ../armbian-front-panel.service
dash -n "$root/usr/libexec/armbian-front-panel"
grep -F armbian-tf "$root/etc/custom_service/start_service.sh"
(
    cd "$root/usr/lib/firmware"
    for file in wcnmodem.bin wifi_56630001_3ant.ini; do
        test "$(readlink "$file")" = "uwe5622_sc3255/$file"
        cmp "$file" "uwe5622_sc3255/$file"
    done
    sha256sum -c <<'SUMS'
2515a0a09d8e94da63aa2769b6457eee3c56c300641675da3aeb5ede09dacfaf  wcnmodem.bin
4c95dac0bf3681e1af31e89d6bd54494ce183839cf4a2e19c5953e2b243398f7  wifi_56630001_3ant.ini
119b87ce30875734a67462f7293fb8fe85acf3270fe8b78c978ae24be7715a80  uwe5622/wcnmodem.bin
SUMS
)

for name in meson-gxlx4-w152d meson-gxlx4-w152d-emmc; do
    dtb=$boot/dtb/amlogic/$name.dtb
    cmp "$dtb" "/tmp/w152d-candidate-dtbs/$name.dtb"
    test "$(fdtget -t s "$dtb" /soc/mdio-multiplexer@fe360000/mdio@1/ethernet-phy@8 compatible)" = "ethernet-phy-id0180.3301 ethernet-phy-ieee802.3-c22"
    test "$(fdtget -t s "$dtb" /soc/thermal-sensor@fe020000 compatible)" = amlogic,gxlx4-tsensor
    test "$(fdtget -t s "$dtb" /soc/display@ff000000 compatible)" = amlogic,w152d-vpu-drm
    test "$(fdtget -t s "$dtb" /soc/gpu@fe400000 compatible)" = "amlogic,meson-gxl-mali arm,mali-450"
done
emmc="$boot/dtb/amlogic/meson-gxlx4-w152d-emmc.dtb"
test "$(fdtget -t u "$emmc" /soc/mmc@fe08c000 max-frequency)" = 200000000
fdtget -p "$emmc" /soc/mmc@fe08c000 | grep -Fx mmc-hs200-1_8v
test -z "$(find "$root/home" "$root/root" -name authorized_keys -print -quit)"
(cd "$boot" && sha256sum aml_autoscript zImage uInitrd dtb/amlogic/meson-gxlx4-w152d{,-emmc}.dtb)
(cd "$root" && sha256sum etc/default/cpufrequtils etc/sysfs.d/50-w152d-cpufreq.conf etc/unisoc_cp2log_config.txt)
echo W152D_COMBINED_ACTION_IMAGE_VERIFIED
