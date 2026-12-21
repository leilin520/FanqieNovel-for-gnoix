#!/usr/bin/env bash
# 预构建：确保 lvguo-core 静态库存在。旧 workflow 没有拉 Vendor/装 Rust/
# 编核心的步骤时靠这个脚本补齐，新 workflow 已编好则直接跳过。
set -euo pipefail
cd "${SRCROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

if [ -f Vendor/lvguo/ios/liblvguo_core.a ]; then
  echo "lvguo-core 已存在，跳过"
  exit 0
fi

if [ ! -f Vendor/lvguo/upstream/lvguo-core-b6a23b0.tar.gz ]; then
  echo "拉取 Vendor 源码包（Gnoix-HongGuoPlugin）"
  rm -rf /tmp/HongGuoPluginSrc
  git clone --depth 1 https://github.com/oilycn/Gnoix-HongGuoPlugin.git /tmp/HongGuoPluginSrc
  mkdir -p Vendor/lvguo
  cp -R /tmp/HongGuoPluginSrc/Vendor/lvguo/. Vendor/lvguo/
  rm -rf /tmp/HongGuoPluginSrc
fi

export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  echo "安装 Rust"
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
  export PATH="$HOME/.cargo/bin:$PATH"
fi

bash Vendor/build-core.sh
