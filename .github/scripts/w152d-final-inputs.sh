#!/usr/bin/env bash
set -euo pipefail
linux_base=131027d61ac73655513d51cc7881bcdd4e793374
linux_phy=8b735ee0ac0ef094c4bc40d16b657b53efbef725
linux_hs200=779c35516d7a73e26b74112f22807c9d4c7ef035
armbian=2c0e55f737ec25ebdc2a398e4e3925cec26a0616
firmware=d341ba74576f8ea9b11776c98f881f5e867eaefe
uboot=779759cfc39dcfe2ca1f3e9e72653b83c7350062
stage=$(mktemp -d)
base=Armbian_26.11.0-trunk_bookworm_arm64_6.18.64.img.gz
base_url=https://github.com/ophub/amlogic-s9xxx-armbian/releases/download/Armbian_bookworm_arm64_server_2026.11
kernel=6.12.119
kernel_archive=$stage/$kernel.tar.gz
dest=$PWD/build-armbian/kernel/stable/$kernel
tree=arch/arm64/boot/dts/amlogic
mkdir -p build/output/images "$dest"
curl -fsSL --retry 3 "$base_url/$base" -o "build/output/images/$base"
echo "f28cfcd7cef82f2eb4b650adbd4b1126cef7f07a692e03d50005cba8b740ff32  build/output/images/$base" | sha256sum -c -
curl -fsSL --retry 3 "https://github.com/ophub/kernel/releases/download/kernel_stable/$kernel.tar.gz" -o "$kernel_archive"
echo "6cb635eed12b5a73dcd0b93899af8deda362444ac42c065de11ab64d05dd7b87  $kernel_archive" | sha256sum -c -
tar -xf "$kernel_archive" --strip-components=1 -C "$dest"
(cd "$dest" && sha256sum -c sha256sums)
rm "$kernel_archive"
mkdir -p "$stage/dts/include/dt-bindings/"{gpio,interrupt-controller} "$stage/dtbs" /tmp/w152d-candidate-dtbs
raw=https://raw.githubusercontent.com
for binding in gpio/gpio.h interrupt-controller/arm-gic.h interrupt-controller/irq.h; do
    curl -fsSL --retry 3 "$raw/ophub/linux-6.12.y/$linux_base/include/dt-bindings/$binding" -o "$stage/dts/include/dt-bindings/$binding"
done
curl -fsSL --retry 3 "$raw/Zlion-Y/linux-6.12.y/$linux_phy/$tree/meson-gxlx4-w152d.dts" -o "$stage/dts/meson-gxlx4-w152d.dts"
curl -fsSL --retry 3 "$raw/Zlion-Y/linux-6.12.y/$linux_hs200/$tree/meson-gxlx4-w152d-emmc.dts" -o "$stage/dts/meson-gxlx4-w152d-emmc.dts"
for board in meson-gxlx4-w152d meson-gxlx4-w152d-emmc; do
    cpp -P -nostdinc -undef -D__DTS__ -x assembler-with-cpp -I "$stage/dts/include" "$stage/dts/$board.dts" |
        dtc -I dts -O dtb -o "/tmp/w152d-candidate-dtbs/$board.dtb"
done
shopt -s nullglob
archives=("$dest"/dtb-amlogic-*.tar.gz)
test "${#archives[@]}" = 1
archive="${archives[0]}"
tar -xf "$archive" -C "$stage/dtbs"
board_dir=$(dirname "$(find "$stage/dtbs" -name meson-gxlx4-w152d.dtb -type f -print -quit)")
test -s "$board_dir/meson-gxlx4-w152d-emmc.dtb"
cp /tmp/w152d-candidate-dtbs/*.dtb "$board_dir/"
tar --owner=0 --group=0 -czf "$archive" -C "$stage/dtbs" .
(
    cd "$dest"
    awk '{print $2}' sha256sums | xargs -r sha256sum > sha256sums.new
    mv sha256sums.new sha256sums
)
git init -q "$stage/firmware"
git -C "$stage/firmware" fetch -q --depth=1 https://github.com/ophub/firmware.git "$firmware"
git -C "$stage/firmware" checkout -q --detach FETCH_HEAD
git init -q "$stage/uboot"
git -C "$stage/uboot" fetch -q --depth=1 https://github.com/ophub/u-boot.git "$uboot"
git -C "$stage/uboot" checkout -q --detach FETCH_HEAD
fw=build-armbian/armbian-files/common-files/usr/lib/firmware
mkdir -p "$fw" build-armbian/u-boot
cp -af --update=none --no-preserve=ownership "$stage/firmware/firmware/." "$fw/"
cp -af --update=none --no-preserve=ownership "$stage/uboot/u-boot/." build-armbian/u-boot/
git merge-base --is-ancestor "$armbian" HEAD
printf '%s\n' "linux_base=$linux_base" "linux_phy=$linux_phy" "linux_hs200=$linux_hs200" "armbian_cp2=$armbian" "firmware=$firmware" "uboot=$uboot" > /tmp/w152d-pinned-inputs
