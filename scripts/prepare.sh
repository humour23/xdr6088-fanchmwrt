#!/usr/bin/env bash
# 生成适配树：feeds + 设备配置 + 已知坑修补
set -euo pipefail

SRC="${SRC:?SRC 未设置}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SRC"

echo "=== 1/6 设备定义检查 ==="
grep -q 'tplink_tl-xdr6088' target/linux/mediatek/image/filogic.mk \
  || { echo "ERROR: 该分支不含 TL-XDR6088 设备定义"; exit 1; }
grep -n 'KERNEL_PATCHVER' target/linux/mediatek/Makefile || true

echo "=== 2/6 feeds update ==="
./scripts/feeds update -a >feeds-update.log 2>&1 || { tail -60 feeds-update.log; exit 1; }
echo "=== 3/6 feeds install ==="
./scripts/feeds install -a >feeds-install.log 2>&1 || { tail -60 feeds-install.log; exit 1; }

echo "=== 4/6 修补：内核 6.x 已不支持 SUBDIRS= ==="
mapfile -t hits < <(grep -rl 'SUBDIRS="\$(PKG_BUILD_DIR)"' package feeds 2>/dev/null || true)
if [ "${#hits[@]}" -gt 0 ]; then
	sed -i 's|SUBDIRS="$(PKG_BUILD_DIR)"|M="$(PKG_BUILD_DIR)"|g' "${hits[@]}"
	echo "  已改 ${#hits[@]} 处"
else
	echo "  无需修改"
fi

echo "=== 5/6 生成 .config ==="
cat >.config <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y
CONFIG_TARGET_MULTI_PROFILE=n
EOF
make defconfig >/dev/null
cat "$KIT/config/xdr6088.fragment" >>.config
make defconfig >/dev/null

echo "=== 6/6 关键开关校核 ==="
must=(
	"CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y"
	"CONFIG_PACKAGE_luci-theme-fanchmwrt=y"
	"CONFIG_PACKAGE_kmod-fwx=y"
	"CONFIG_PACKAGE_kmod-shortcut-fe=y"
	"CONFIG_PACKAGE_kmod-nft-fullcone=y"
	"CONFIG_PACKAGE_libfwx_common=y"
	"CONFIG_PACKAGE_fwxd=y"
)
fail=0
for k in "${must[@]}"; do
	if grep -qx "$k" .config; then echo "  OK   $k"; else echo "  MISS $k"; fail=1; fi
done
fwxn=$(grep -c '^CONFIG_PACKAGE_luci-app-fwx-.*=y$' .config || true)
echo "  luci-app-fwx-* ：$fwxn (期望 19)"
if [ "$fail" -ne 0 ]; then
	echo "ERROR: 配置未生效"
	exit 1
fi
echo "  选中包总数: $(grep -c '^CONFIG_PACKAGE_.*=y$' .config || true)"
echo "=== 适配树就绪 ==="
