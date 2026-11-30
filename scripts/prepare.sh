#!/usr/bin/env bash
# 生成适配树：feeds + 设备配置 + 已知坑修补
set -euo pipefail

SRC="${SRC:?SRC 未设置}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SRC"

echo "=== 1/8 设备定义检查 ==="
grep -q 'tplink_tl-xdr6088' target/linux/mediatek/image/filogic.mk \
  || { echo "ERROR: 该分支不含 TL-XDR6088 设备定义"; exit 1; }
grep -n 'KERNEL_PATCHVER' target/linux/mediatek/Makefile || true

echo "=== 2/8 feeds update ==="
./scripts/feeds update -a >feeds-update.log 2>&1 || { tail -60 feeds-update.log; exit 1; }
echo "=== 3/8 feeds install ==="
./scripts/feeds install -a >feeds-install.log 2>&1 || { tail -60 feeds-install.log; exit 1; }

echo "=== 4/8 修补：内核 6.x 已不支持 SUBDIRS= ==="
mapfile -t hits < <(grep -rl 'SUBDIRS="$(PKG_BUILD_DIR)"' package feeds 2>/dev/null || true)
if [ "${#hits[@]}" -gt 0 ]; then
	sed -i 's|SUBDIRS="$(PKG_BUILD_DIR)"|M="$(PKG_BUILD_DIR)"|g' "${hits[@]}"
	echo "  已改 ${#hits[@]} 处"
else
	echo "  无需修改"
fi

echo "=== 5/8 叠加客制化 files（11v 默认配置） ==="
if [ -d "$KIT/files" ]; then
	mkdir -p files
	cp -a "$KIT/files/." files/
	chmod 0755 files/etc/uci-defaults/* 2>/dev/null || true
	echo "  已叠加 $(find files -type f | wc -l) 个文件"
else
	echo "  ERROR: 套件缺少 files/，11v 默认配置不会被带进固件"
	exit 1
fi

echo "=== 6/8 hostapd full 的 WNM 能力自检 ==="
# 11v 是 hostapd 的 CONFIG_WNM 编译开关，只有 full 变体打开；basic 没有。
if grep -qx 'CONFIG_WNM=y' package/network/services/hostapd/files/hostapd-full.config; then
	echo "  OK   hostapd-full.config 已启用 CONFIG_WNM（11v）"
else
	echo "  ERROR: hostapd-full.config 没有 CONFIG_WNM，wpad-openssl 也起不来 11v"
	exit 1
fi

echo "=== 7/8 生成 .config ==="
cat >.config <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y
CONFIG_TARGET_MULTI_PROFILE=n
EOF
make defconfig >/dev/null
cat "$KIT/config/xdr6088.fragment" >>.config
make defconfig >/dev/null

echo "=== 8/8 关键开关校核 ==="
must=(
	"CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y"
	"CONFIG_PACKAGE_luci-theme-fanchmwrt=y"
	"CONFIG_PACKAGE_kmod-fwx=y"
	"CONFIG_PACKAGE_kmod-shortcut-fe=y"
	"CONFIG_PACKAGE_kmod-nft-fullcone=y"
	"CONFIG_PACKAGE_libfwx_common=y"
	"CONFIG_PACKAGE_fwxd=y"
	"CONFIG_PACKAGE_wpad-openssl=y"
)
fail=0
for k in "${must[@]}"; do
	if grep -qx "$k" .config; then echo "  OK   $k"; else echo "  MISS $k"; fail=1; fi
done

# 同一个 virtual wpad 只能有一个 provider，basic 混进来会直接冲突并
# 让 hostapd 退回无 WNM 的精简版，这里必须硬性拦截。
if grep -qx 'CONFIG_PACKAGE_wpad-basic-mbedtls=y' .config; then
	echo "  ERROR: wpad-basic-mbedtls 仍被选中，会与 wpad-openssl 冲突"
	fail=1
else
	echo "  OK   wpad-basic-mbedtls 已排除"
fi

fwxn=$(grep -c '^CONFIG_PACKAGE_luci-app-fwx-.*=y$' .config || true)
echo "  luci-app-fwx-* ：$fwxn (期望 19)"
if [ "$fail" -ne 0 ]; then
	echo "ERROR: 配置未生效"
	exit 1
fi
echo "  选中包总数: $(grep -c '^CONFIG_PACKAGE_.*=y$' .config || true)"
echo "=== 适配树就绪 ==="
