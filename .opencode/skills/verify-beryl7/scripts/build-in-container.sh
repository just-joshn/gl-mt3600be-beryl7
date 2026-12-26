set -eu
id=$1
out=/work/out/$id
rm -rf "$out"
mkdir -p "$out"
exec > "$out/build.log" 2>&1
exec 9> /work/build.lock
flock 9

cd /work/openwrt
git checkout -q -f --detach "refs/verify/$id"
[ -d feeds ] || { ./scripts/feeds update -a && ./scripts/feeds install -a; }
printf '%s\n' \
	CONFIG_TARGET_mediatek=y \
	CONFIG_TARGET_mediatek_filogic=y \
	CONFIG_TARGET_mediatek_filogic_DEVICE_glinet_gl-mt3600be=y \
	CONFIG_PACKAGE_kmod-mac80211-hwsim=m > .config
make defconfig
make -j"$(nproc)" download
make package/base-files/clean
make -j"$(nproc)" || make -j1 V=s

cp bin/targets/mediatek/filogic/*gl-mt3600be*sysupgrade.bin "$out/sysupgrade.bin"
cp bin/targets/mediatek/filogic/*gl-mt3600be.manifest "$out/manifest"
target=$(echo build_dir/target-*/linux-mediatek_filogic)
cp "$target/image-mt7987a-glinet-gl-mt3600be.dtb" "$out/board.dtb"

linux=$(echo "$target"/linux-6.*)
overlay=$(mktemp -d)
modules=$overlay/upper/lib/modules/${linux##*/linux-}
mkdir -p "$modules" "$overlay/upper/etc/modules.d" "$overlay/upper/usr/lib/beryl7-verify" "$overlay/work"
cp "$target"/mac80211-regular/backports-*/.pkgdir/kmod-mac80211-hwsim/lib/modules/*/mac80211_hwsim.ko "$modules/"
# Two cards, each one phy with a radio per band like the MT7990: phy0 is the router's, phy1 a client's.
echo 'mac80211_hwsim radios=2 multi_radio=1' > "$overlay/upper/etc/modules.d/zz-beryl7-verify"
# Claim the client's card and the 6 GHz radio that the MT7990 does not have. OpenWrt
# then detects radio0 (2.4 GHz) and radio1 (5 GHz) on first boot, as on the router.
mkdir -p "$overlay/upper/etc/config"
for radio in 0:2 1:0 1:1 1:2; do
	printf "config wifi-device 'simulated_%s'\n\toption type mac80211\n\toption path %s\n\toption radio %s\n\toption disabled 1\n\n" \
		"${radio%:*}_${radio#*:}" "virtual/mac80211_hwsim/hwsim${radio%:*}" "${radio#*:}"
done > "$overlay/upper/etc/config/wireless"
cp /bin/busybox "$overlay/upper/usr/lib/beryl7-verify/"
ln -s 2 "$overlay/.fs_state" # fstools: this overlay is ready, do not erase it

rm -rf /work/vm-kernel
cp -a "$linux" /work/vm-kernel
PATH=$(echo "$PWD"/staging_dir/toolchain-*/bin):$PATH
export PATH STAGING_DIR="$PWD/staging_dir" ARCH=arm64 CROSS_COMPILE=aarch64-openwrt-linux-musl-
cd /work/vm-kernel
./scripts/config -e VIRTIO_MMIO -e VIRTIO_BLK -e VIRTIO_NET \
	-e SERIAL_AMBA_PL011 -e SERIAL_AMBA_PL011_CONSOLE -e GPIO_PL061 -e VETH
make olddefconfig
make -j"$(nproc)" Image
cp arch/arm64/boot/Image "$out/Image"

/usr/sbin/mke2fs -q -t ext4 -d "$overlay" "$out/overlay.ext4" 128M
rm -rf "$overlay"
