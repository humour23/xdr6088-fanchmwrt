#!/usr/bin/env bash
# 生成适配树：feeds + 设备配置 + 已知坑修补
set -euo pipefail

SRC="${SRC:?SRC 未设置}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SRC"

echo "=== 1/9 设备定义检查 ==="
grep -q 'tplink_tl-xdr6088' target/linux/mediatek/image/filogic.mk \
  || { echo "ERROR: 该分支不含 TL-XDR6088 设备定义"; exit 1; }
grep -n 'KERNEL_PATCHVER' target/linux/mediatek/Makefile || true

echo "=== 2/9 追加第三方 feeds（PassWall / OpenClash / iStore） ==="
add_feed() {
	local key="$1" line="$2"
	if grep -q "^src-git ${key} " feeds.conf.default; then
		echo "  已存在 ${key}"
	else
		printf '%s\n' "$line" >>feeds.conf.default
		echo "  追加 ${key}"
	fi
}
# PassWall 已从 xiaorouji 个人账号迁到 openwrt-passwall 组织；
# main 分支对应 24.10 及以后的 LuCI（26.11 snapshot 用这个）。
add_feed passwall_luci "src-git passwall_luci https://github.com/openwrt-passwall/openwrt-passwall.git;main"
add_feed passwall_packages "src-git passwall_packages https://github.com/openwrt-passwall/openwrt-passwall-packages.git;main"
# OpenClash 只有 luci-app-openclash 一个包，master 即发布分支
add_feed openclash "src-git openclash https://github.com/vernesong/OpenClash.git;master"
# iStore（luci-app-store）在仓库的 luci/ 子目录里，feeds 会递归索引
add_feed istore "src-git istore https://github.com/linkease/istore.git;main"
tail -6 feeds.conf.default

echo "=== 3/9 feeds update ==="
./scripts/feeds update -a >feeds-update.log 2>&1 || { tail -80 feeds-update.log; exit 1; }

echo "=== 4/9 feeds install ==="
./scripts/feeds install -a >feeds-install.log 2>&1 || { tail -80 feeds-install.log; exit 1; }

echo "=== 4.1/9 第三方包索引自检 ==="
missing=0
for p in luci-app-passwall luci-app-openclash luci-app-store luci-lib-taskd taskd xray-core; do
	if find package/feeds -maxdepth 3 -name "$p" -print -quit | grep -q .; then
		echo "  OK   $p"
	else
		echo "  MISS $p（feeds 未索引到该包）"
		missing=1
	fi
done
[ "$missing" -eq 0 ] || { echo "ERROR: 第三方包缺失，检查 feeds 分支/仓库是否改名"; exit 1; }

echo "=== 5/9 修补：内核 6.x 已不支持 SUBDIRS= ==="
mapfile -t hits < <(grep -rl 'SUBDIRS="$(PKG_BUILD_DIR)"' package feeds 2>/dev/null || true)
if [ "${#hits[@]}" -gt 0 ]; then
	sed -i 's|SUBDIRS="$(PKG_BUILD_DIR)"|M="$(PKG_BUILD_DIR)"|g' "${hits[@]}"
	echo "  已改 ${#hits[@]} 处"
else
	echo "  无需修改"
fi

echo "=== 6/9 叠加客制化 files（11v 默认配置） ==="
if [ -d "$KIT/files" ]; then
	mkdir -p files
	cp -a "$KIT/files/." files/
	chmod 0755 files/etc/uci-defaults/* 2>/dev/null || true
	echo "  已叠加 $(find files -type f | wc -l) 个文件"
else
	echo "  ERROR: 套件缺少 files/，11v 默认配置不会被带进固件"
	exit 1
fi

echo "=== 7/9 hostapd full 的 WNM 能力自检 ==="
# 11v 是 hostapd 的 CONFIG_WNM 编译开关，只有 full 变体打开；basic 没有。
if grep -qx 'CONFIG_WNM=y' package/network/services/hostapd/files/hostapd-full.config; then
	echo "  OK   hostapd-full.config 已启用 CONFIG_WNM（11v）"
else
	echo "  ERROR: hostapd-full.config 没有 CONFIG_WNM，wpad-openssl 也起不来 11v"
	exit 1
fi

echo "=== 8/9 生成 .config ==="
cat >.config <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y
CONFIG_TARGET_MULTI_PROFILE=n
EOF
make defconfig >/dev/null
cat "$KIT/config/xdr6088.fragment" >>.config
make defconfig >/dev/null

echo "=== 9/9 关键开关校核 ==="
must=(
	"CONFIG_TARGET_mediatek_filogic_DEVICE_tplink_tl-xdr6088=y"
	"CONFIG_PACKAGE_kmod-fwx=y"
	"CONFIG_PACKAGE_kmod-shortcut-fe=y"
	"CONFIG_PACKAGE_kmod-nft-fullcone=y"
	"CONFIG_PACKAGE_libfwx_common=y"
	"CONFIG_PACKAGE_fwxd=y"
	"CONFIG_PACKAGE_wpad-openssl=y"
	"CONFIG_PACKAGE_luci-app-passwall=y"
	"CONFIG_PACKAGE_luci-app-openclash=y"
	"CONFIG_PACKAGE_luci-app-store=y"
)
fail=0
for k in "${must[@]}"; do
	if grep -qx "$k" .config; then echo "  OK   $k"; else echo "  MISS $k"; fail=1; fi
done

if [ "$fail" -ne 0 ]; then
	echo "--- 诊断：luci-app-store 的 kconfig 定义与依赖选中情况 ---"
	awk '/^config PACKAGE_luci-app-store$/{f=1} f{print} f&&/^$/{exit}' tmp/.config-package.in | head -20
	for s in PACKAGE_luci-app-store PACKAGE_luci-lib-taskd PACKAGE_luci-lib-xterm \
		PACKAGE_taskd PACKAGE_mount-utils PACKAGE_script-utils PACKAGE_coreutils \
		PACKAGE_coreutils-stty PACKAGE_libuci-lua PACKAGE_tar PACKAGE_curl; do
		printf '  %-30s %s\n' "$s" "$(grep -c "^CONFIG_${s}=y$" .config)"
	done
	grep -n "^config PACKAGE_luci-app-store" tmp/.config-package.in | head -3
	echo "--- 诊断结束 ---"
fi

# 主题只做软校验：luci-theme-fanchmwrt 在部分 luci feed 版本里会被
# 元数据阶段丢弃（Provides 冲突），不该因为它让整轮构建失败
if grep -qx 'CONFIG_PACKAGE_luci-theme-fanchmwrt=y' .config; then
	echo "  OK   luci-theme-fanchmwrt"
elif grep -q '^CONFIG_PACKAGE_luci-theme-.*=y$' .config; then
	echo "  WARN luci-theme-fanchmwrt 未选中，回落到 $(grep -o '^CONFIG_PACKAGE_luci-theme-[^=]*' .config | head -1)"
else
	echo "  WARN 未选中任何 luci 主题"
fi

# 同一个 virtual wpad 只能有一个 provider，basic 混进来会直接冲突并
# 让 hostapd 退回无 WNM 的精简版，这里必须硬性拦截。
if grep -qx 'CONFIG_PACKAGE_wpad-basic-mbedtls=y' .config; then
	echo "  ERROR: wpad-basic-mbedtls 仍被选中，会与 wpad-openssl 冲突"
	fail=1
else
	echo "  OK   wpad-basic-mbedtls 已排除"
fi

# dnsmasq 精简版与 dnsmasq-full 同占 /usr/sbin/dnsmasq，必须二选一
if grep -qx 'CONFIG_PACKAGE_dnsmasq=y' .config; then
	echo "  ERROR: dnsmasq 与 dnsmasq-full 同时选中，安装阶段会文件冲突"
	fail=1
else
	echo "  OK   dnsmasq 精简版已排除（dnsmasq-full）"
fi

for p in xray-core sing-box geoview; do
	if grep -qx "CONFIG_PACKAGE_$p=y" .config; then echo "  OK   $p"; else echo "  WARN $p 未选中"; fi
done

fwxn=$(grep -c '^CONFIG_PACKAGE_luci-app-fwx-.*=y$' .config || true)
echo "  luci-app-fwx-* ：$fwxn (期望 19)"
if [ "$fail" -ne 0 ]; then
	echo "ERROR: 配置未生效"
	exit 1
fi
echo "  选中包总数: $(grep -c '^CONFIG_PACKAGE_.*=y$' .config || true)"
echo "=== 适配树就绪 ==="
