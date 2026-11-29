# FanchmWrt for TP-Link TL-XDR6088

TP-Link TL-XDR6088（MT7986A / Filogic 830）的 FanchmWrt 云端编译配方。

## 用法

Actions → **Build FanchmWrt for TL-XDR6088** → Run workflow：

| 参数 | 默认 | 说明 |
|---|---|---|
| `repo_url` | `fanchmwrt/fanchmwrt-snapshot.git` | 换 `fanchmwrt/fanchmwrt.git` 即可走 25.12.x 正式线 |
| `ref` | `fanchmwrt-26.11` | 最新 snapshot 分支（内核 6.18） |
| `jobs` | 4 | 并行数，跑公开仓库 4 核足矣 |
| `budget_min` | 315 | 单次编译时间预算，留足上传余量 |

产物：`fanchmwrt-xdr6088` artifact 内的 `*-squashfs-sysupgrade.itb`，刷机：

```sh
sysupgrade -n /tmp/openwrt-mediatek-filogic-tplink_tl-xdr6088-squashfs-sysupgrade.itb
```

首刷/救砖用同目录的 `preloader.bin` + `bl31-uboot.fip` + `*-initramfs-recovery.itb`（TFTP 恢复）。

## 脚本

- `scripts/env.sh`：腾磁盘、装依赖、加 8G swap
- `scripts/prepare.sh`：feeds + 设备配置 + 已知坑修补（`SUBDIRS=`→`M=`）
- `scripts/build.sh`：带时间预算的 `make world`，内置 obstack / fullconenat `_init` / SUBDIRS 自修复重试
- `scripts/summarize.sh`：汇总产物并算 SHA256
- `config/xdr6088.fragment`：fwx 三件套 + shortcut-fe + nft-fullcone + 19 个 luci-app-fwx + FanchmWrt 主题

## 已知坑（前代 25.12.6 实编总结）

1. `tools/elfutils` 生成 `obstack.h` 时 `SMALL_PTRDIFF_T` 为空 → 空 `#if`
2. `libipt_FULLCONENAT` 的 `_init` 与 musl `crti.o` 撞名
3. 6.12+ 内核不支持 `SUBDIRS=`，`.ko` 静默不编
4. 2018 年的 legacy iptables fullconenat 在 6.12+ API 全变 → 不选，FullCone 走 `kmod-nft-fullcone`
