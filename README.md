# FanchmWrt for TP-Link TL-XDR6088

TP-Link TL-XDR6088（MT7986A / Filogic 830）的 FanchmWrt 云端编译配方。

## 用法

Actions → **Build FanchmWrt for TL-XDR6088** → Run workflow（改动 `config/`、`scripts/`、`files/` 时也会自动触发）：

| 参数 | 默认 | 说明 |
|---|---|---|
| `repo_url` | `fanchmwrt/fanchmwrt-snapshot.git` | 换 `fanchmwrt/fanchmwrt.git` 即可走 25.12.x 正式线 |
| `ref` | `fanchmwrt-26.11` | 最新 snapshot 分支（内核 6.18） |
| `jobs` | 4 | 并行数，跑公开仓库 4 核足矣 |
| `budget_min` | 315 | 单次编译时间预算，留足上传余量 |

产物：`fanchmwrt-xdr6088` artifact 与同名 Release 内的 `*-squashfs-sysupgrade.itb`，刷机：

```sh
sysupgrade -n /tmp/openwrt-mediatek-filogic-tplink_tl-xdr6088-squashfs-sysupgrade.itb
```

首刷/救砖用同目录的 `preloader.bin` + `bl31-uboot.fip` + `*-initramfs-recovery.itb`（TFTP 恢复）。

## 无线：全功能 wpad + 802.11k/v

上游 `target/linux/mediatek/filogic/target.mk` 默认带的是 `wpad-basic-mbedtls`，它只编译了 11r/11w，hostapd 里没有 `CONFIG_WNM`，所以 11v（BSS Transition Management）根本起不来，LuCI 里也没有对应的 k/v 选项。

本配方做了两件事：

1. `config/xdr6088.fragment` 显式选 `wpad-openssl`（hostapd full，`CONFIG_WNM=y`），并排除 `wpad-basic-mbedtls`；
2. `files/etc/uci-defaults/99-wifi-11v` 在首次启动时给所有 AP 模式的 `wifi-iface` 补上 `bss_transition=1`、`ieee80211k=1`（已有值不覆盖）。

刷完检查：

```sh
uci get wireless.@wifi-iface[0].bss_transition   # 1
uci get wireless.@wifi-iface[0].ieee80211k       # 1
hostapd -v                                        # full 版
 grep -i bss_transition /var/run/hostapd-phy0.conf # bss_transition=1
```

说明：11v 是“网络辅助漫游”，AP 会发 BSS Transition Management Request，最终跳不跳由客户端决定（iPhone、Android 新机型支持较好）。需要 11r 快速切换时，把 `99-wifi-11v` 里 `ieee80211r` 三行取消注释重新编译，或在现网执行：

```sh
uci set wireless.@wifi-iface[0].ieee80211r='1'
uci set wireless.@wifi-iface[0].mobility_domain='4f42'
uci set wireless.@wifi-iface[0].ft_over_ds='1'
uci commit wireless && wifi reload
```

## 脚本

- `scripts/env.sh`：腾磁盘、装依赖、加 8G swap
- `scripts/prepare.sh`：feeds + 设备配置 + `files/` 叠加 + 已知坑修补（`SUBDIRS=`→`M=`）+ wpad 校核
- `scripts/build.sh`：带时间预算的 `make world`，内置 obstack / fullconenat `_init` / SUBDIRS 自修复重试
- `scripts/summarize.sh`：汇总产物并算 SHA256
- `config/xdr6088.fragment`：全功能 wpad + fwx 三件套 + shortcut-fe + nft-fullcone + 19 个 luci-app-fwx + FanchmWrt 主题
- `files/etc/uci-defaults/99-wifi-11v`：首次启动开启 11k/11v

## 已知坑（前代 25.12.6 实编总结）

1. `tools/elfutils` 生成 `obstack.h` 时 `SMALL_PTRDIFF_T` 为空 → 空 `#if`
2. `libipt_FULLCONENAT` 的 `_init` 与 musl `crti.o` 撞名
3. 6.12+ 内核不支持 `SUBDIRS=`，`.ko` 静默不编
4. 2018 年的 legacy iptables fullconenat 在 6.12+ API 全变 → 不选，FullCone 走 `kmod-nft-fullcone`
5. `wpad-basic-mbedtls` 与 `wpad-openssl` 同属一个 virtual provider，必须二选一
