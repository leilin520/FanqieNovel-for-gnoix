#!/usr/bin/env bash
# 编译 lvguo-core 真机 arm64 静态库（只编 device，不编模拟器，省 CI 时间）。
# 源码来自 Vendor/lvguo/upstream 固定提交 + Vendor/lvguo/0*.patch，
# 与上游 build_ios.sh 相同步骤，仅去掉模拟器构建。
# 产物：Vendor/lvguo/ios/liblvguo_core.a
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/lvguo" && pwd)"
cd "$ROOT"

TARBALL="upstream/lvguo-core-b6a23b0.tar.gz"
WORK="$ROOT/.build/src"

echo "==> 校验上游源码包"
shasum -a 256 -c SHA256SUMS

echo "==> 解压并应用补丁"
# 保留上次的 cargo target（CI 缓存恢复的就在这里），否则每次全量重编依赖。
TARGET_CACHE="$ROOT/.build/target-cache"
rm -rf "$TARGET_CACHE"
if [ -d "$WORK/target" ]; then
    mv "$WORK/target" "$TARGET_CACHE"
fi
rm -rf "$WORK"
mkdir -p "$WORK"
tar -xzf "$TARBALL" -C "$WORK" --strip-components=1
if [ -d "$TARGET_CACHE" ]; then
    mv "$TARGET_CACHE" "$WORK/target"
fi
for patch_file in "$ROOT"/0*.patch; do
    [ -f "$patch_file" ] || continue
    echo "    - $(basename "$patch_file")"
    (cd "$WORK" && patch -p1 --batch --forward < "$patch_file")
done

echo "==> 为 lvguo-core 增加 staticlib 产物"
python3 - "$WORK/core/Cargo.toml" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
if "staticlib" in text:
    raise SystemExit(0)
old = 'crate-type = ["cdylib", "rlib"]'
new = 'crate-type = ["cdylib", "rlib", "staticlib"]'
if old not in text:
    raise SystemExit("未找到预期的 crate-type 配置，请检查上游 Cargo.toml")
path.write_text(text.replace(old, new, 1), encoding="utf-8")
PY

command -v cargo >/dev/null 2>&1 || { echo "未找到 cargo，请先安装 Rust"; exit 1; }
if command -v rustup >/dev/null 2>&1; then
    rustup target add aarch64-apple-ios
fi
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"

echo "==> 编译真机 arm64 (aarch64-apple-ios, release)"
(cd "$WORK" && cargo build -p lvguo-core --release --target aarch64-apple-ios)

mkdir -p "$ROOT/ios"
cp "$WORK/target/aarch64-apple-ios/release/liblvguo_core.a" "$ROOT/ios/liblvguo_core.a"
echo "==> 完成 $ROOT/ios/liblvguo_core.a"
ls -lh "$ROOT/ios/liblvguo_core.a"
