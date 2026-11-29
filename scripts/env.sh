#!/usr/bin/env bash
# 构建机环境准备：腾磁盘、装依赖、加 swap
set -euo pipefail

echo "=== 清理前磁盘 ==="
df -h / /mnt 2>/dev/null || df -h /

sudo rm -rf \
  /usr/share/dotnet \
  /usr/local/lib/android \
  /opt/ghc \
  /opt/hostedtoolcache/CodeQL \
  /usr/local/share/boost \
  /usr/local/share/powershell \
  /usr/share/swift \
  /opt/az \
  /usr/lib/jvm \
  /opt/microsoft \
  /usr/local/aws-sam-cli 2>/dev/null || true

if [ -n "${AGENT_TOOLSDIRECTORY:-}" ] && [ -d "$AGENT_TOOLSDIRECTORY" ]; then
  sudo rm -rf "$AGENT_TOOLSDIRECTORY" 2>/dev/null || true
fi

sudo apt-get clean || true
sudo rm -rf /var/lib/apt/lists/* || true

echo "=== 加 8G swap ==="
if [ ! -f /swapfile ]; then
  sudo fallocate -l 8G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=8192 status=none
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile >/dev/null
fi
sudo swapon /swapfile 2>/dev/null || true
free -h

echo "=== 安装编译依赖 ==="
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext libncurses-dev libssl-dev python3-setuptools python3-dev python3-pip \
  rsync swig unzip zlib1g-dev file wget cpio ccache subversion \
  libelf-dev device-tree-compiler bc

echo "=== 清理后磁盘 ==="
df -h /
nproc
