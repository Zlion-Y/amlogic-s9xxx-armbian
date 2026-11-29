#!/usr/bin/env bash
set -euo pipefail

stage=$(mktemp -d)
trap 'rm -r "$stage"' EXIT
base=Armbian_26.11.0-trunk_bookworm_arm64_6.18.64.img.gz
base_url=https://github.com/ophub/amlogic-s9xxx-armbian/releases/download/Armbian_bookworm_arm64_server_2026.11
release=6.12.119-ophub
dest=$PWD/build-armbian/kernel/stable/6.12.119
firmware=d341ba74576f8ea9b11776c98f881f5e867eaefe
uboot=779759cfc39dcfe2ca1f3e9e72653b83c7350062

test "$(git rev-parse HEAD^)" = "$ARMBIAN_REF"
grep -Fx "linux=$LINUX_REF" candidate/source-refs.txt
grep -Fx "config=$CONFIG_REF" candidate/source-refs.txt
grep -Fx "armbian=$ARMBIAN_REF" candidate/source-refs.txt
grep -Fx "workflow=$GITHUB_SHA" candidate/source-refs.txt
(cd candidate && sha256sum -c SHA256SUMS)

mkdir -p build/output/images "$dest" /tmp/w152d-candidate-dtbs
curl -fsSL --retry 3 "$base_url/$base" -o "build/output/images/$base"
echo "f28cfcd7cef82f2eb4b650adbd4b1126cef7f07a692e03d50005cba8b740ff32  build/output/images/$base" | sha256sum -c -
tar -xf "candidate/$release.tar.gz" --strip-components=1 -C "$dest"
(cd "$dest" && sha256sum -c sha256sums)
tar -xf "$dest/dtb-amlogic-$release.tar.gz" -C "$stage"
for board in meson-gxlx4-w152d meson-gxlx4-w152d-emmc; do
    dtb=$(find "$stage" -type f -name "$board.dtb")
    test -f "$dtb"
    cp "$dtb" "/tmp/w152d-candidate-dtbs/$board.dtb"
done

fetch_pinned_tree() {
    local name=$1 sha=$2
    git init -q "$stage/$name"
    git -C "$stage/$name" fetch -q --depth=1 "https://github.com/ophub/$name.git" "$sha"
    git -C "$stage/$name" checkout -q --detach FETCH_HEAD
}
fetch_pinned_tree firmware "$firmware"
fetch_pinned_tree u-boot "$uboot"
fw=build-armbian/armbian-files/common-files/usr/lib/firmware
mkdir -p "$fw" build-armbian/u-boot
cp -af --update=none --no-preserve=ownership "$stage/firmware/firmware/." "$fw/"
cp -af --update=none --no-preserve=ownership "$stage/u-boot/u-boot/." build-armbian/u-boot/
printf '%s\n' "firmware=$firmware" "uboot=$uboot" >> candidate/source-refs.txt
