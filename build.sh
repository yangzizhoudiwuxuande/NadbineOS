#!/usr/bin/env bash
# NadbineOS 构建入口：在 Debian/Ubuntu 主机（或 docker/ 容器）中生成可引导 ISO。
# 用法：
#   ./build.sh            完整构建（先清理旧产物）
#   ./build.sh --resume   复用已有 chroot 继续构建（中断后重试）
#   ./build.sh --config   只生成 live-build 配置，不执行构建
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

VERSION="$(tr -d '[:space:]' < VERSION)"
CODENAME="Dorado"
DIST="trixie"          # Debian 13
ARCH="${ARCH:-amd64}"
OUT_DIR="$ROOT_DIR/dist"
ISO_NAME="NadbineOS-${VERSION}-${ARCH}.iso"

DO_CLEAN=1
DO_BUILD=1

for arg in "$@"; do
  case "$arg" in
    --clean)   DO_CLEAN=1 ;;
    --resume)  DO_CLEAN=0 ;;
    --config)  DO_BUILD=0; DO_CLEAN=0 ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

log() { printf '\033[1;34m[NadbineOS]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- 前置检查
[ "$(uname -s)" = "Linux" ] || die "live-build 只能在 Linux 上运行。macOS 请用: make docker-build"
command -v lb >/dev/null 2>&1 || die "未找到 live-build，请先执行: sudo apt install live-build"
[ "$(id -u)" -eq 0 ] || die "需要 root 权限（debootstrap/chroot）: sudo ./build.sh"

# ---------------------------------------------------------------- 1. 生成品牌资源
log "生成品牌资源（壁纸 / Logo / Plymouth）"
mkdir -p config/includes.chroot
python3 tools/gen-assets.py

# ---------------------------------------------------------------- 2. 清理
if [ "$DO_CLEAN" -eq 1 ]; then
  log "清理历史构建产物"
  lb clean --purge >/dev/null 2>&1 || true
  rm -rf cache/ *.iso
fi

# ---------------------------------------------------------------- 3. 配置
log "写入 live-build 配置（Debian ${DIST} / ${ARCH}）"
lb config noauto \
  --distribution "$DIST" \
  --architectures "$ARCH" \
  --binary-images iso-hybrid \
  --bootloaders "syslinux grub-efi" \
  --archive-areas "main contrib non-free non-free-firmware" \
  --mode debian \
  --system live \
  --debian-installer none \
  --memtest none \
  --apt-indices false \
  --apt-recommends true \
  --mirror-bootstrap "http://deb.debian.org/debian/" \
  --mirror-chroot "http://deb.debian.org/debian/" \
  --mirror-chroot-security "http://security.debian.org/debian-security/" \
  --mirror-binary "http://deb.debian.org/debian/" \
  --mirror-binary-security "http://security.debian.org/debian-security/" \
  --bootappend-live "boot=live components quiet splash \
locales=zh_CN.UTF-8 keyboard-layouts=us,cn timezone=Asia/Shanghai \
noeject noprompt" \
  --iso-application "NadbineOS ${VERSION} (${CODENAME}) - Debian ${DIST} based GNU/Linux" \
  --iso-preparer "NadbineOS Build System" \
  --iso-publisher "NadbineOS Project" \
  --iso-volume "NADBINEOS_${VERSION}"

# ---------------------------------------------------------------- 4. 构建
if [ "$DO_BUILD" -eq 1 ]; then
  log "开始构建（首次构建需下载约 2~3 GB 软件包，请保持网络畅通）"
  lb build 2>&1 | tee build.log
fi

# ---------------------------------------------------------------- 5. 产物汇总
ISO_SRC="$(ls -1t ./*.iso 2>/dev/null | head -n1 || true)"
[ -n "$ISO_SRC" ] || die "未生成 ISO，请检查 build.log"

mkdir -p "$OUT_DIR"
mv -f "$ISO_SRC" "$OUT_DIR/$ISO_NAME"
( cd "$OUT_DIR" && sha256sum "$ISO_NAME" > "${ISO_NAME}.sha256" )

log "构建完成"
log "  ISO    : $OUT_DIR/$ISO_NAME"
log "  大小   : $(du -h "$OUT_DIR/$ISO_NAME" | cut -f1)"
log "  校验值 : $(cut -d' ' -f1 "$OUT_DIR/${ISO_NAME}.sha256")"
log "写入U盘: sudo dd if=$OUT_DIR/$ISO_NAME of=/dev/sdX bs=4M status=progress oflag=sync"
