#!/usr/bin/env bash
# 汇总产物到 out/，供 artifact 上传
set -uo pipefail

SRC="${SRC:?SRC 未设置}"
WS="${GITHUB_WORKSPACE:-$PWD}"
OUT="$WS/out"
mkdir -p "$OUT"
cd "$SRC" || exit 0

cp -v bin/targets/mediatek/filogic/*xdr6088* "$OUT"/ 2>/dev/null || true
cp -v bin/targets/mediatek/filogic/profiles.json "$OUT"/ 2>/dev/null || true
cp -v bin/targets/mediatek/filogic/sha256sums "$OUT"/ 2>/dev/null || true
cp -v bin/targets/mediatek/filogic/*.manifest "$OUT"/ 2>/dev/null || true
cp -v .config "$OUT/config.final" 2>/dev/null || true

echo "=== 源码 ==="
git log -1 --format='%H %ci %s' | tee "$OUT/source.txt"

echo "=== 产物列表 ==="
ls -l "$OUT"

echo "=== SHA256 ==="
sha256sum "$OUT"/*.itb "$OUT"/*.bin "$OUT"/*.fip 2>/dev/null || true

echo "=== 选中包数 ==="
grep -c '^CONFIG_PACKAGE_.*=y$' .config 2>/dev/null || true
