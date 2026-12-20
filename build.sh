#!/usr/bin/env bash
# NadbineOS 构建入口：在 Debian/Ubuntu 主机（或 docker/ 容器）中生成可引导 ISO。
# 用法：
#   ./build.sh            完整构建（默认 amd64）
#   ARCH=arm64 ./build.sh 指定架构
#   ./build.sh --all      依次构建 amd64 与 arm64 两个 ISO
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
DO_ALL_ARCH=0

for arg in "$@"; do
  case "$arg" in
    --clean)   DO_CLEAN=1 ;;
    --resume)  DO_CLEAN=0 ;;
    --config)  DO_BUILD=0; DO_CLEAN=0 ;;
    --all)     DO_ALL_ARCH=1 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

log() { printf '\033[1;34m[NadbineOS]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- 前置检查
[ "$(uname -s)" = "Linux" ] || die "live-build 只能在 Linux 上运行。macOS 请用: make docker-build"
command -v lb >/dev/null 2>&1 || die "未找到 live-build，请先执行: sudo apt install live-build"
[ "$(id -u)" -eq 0 ] || die "需要 root 权限（debootstrap/chroot）: sudo ./build.sh"

# ---------------------------------------------------------------- 双架构构建
# 注意：每轮都会 lb clean --purge，因此 amd64 与 arm64 必须串行，不能共用工作目录
if [ "$DO_ALL_ARCH" -eq 1 ]; then
  FAILED=""
  for a in amd64 arm64; do
    log "==== 开始构建 ${a} ===="
    if ! ARCH="$a" "$0" --clean; then
      FAILED="${FAILED} ${a}"
    fi
  done
  if [ -n "$FAILED" ]; then
    die "以下架构构建失败:${FAILED}"
  fi
  log "双架构构建完成"
  ls -lh "$OUT_DIR"/*.iso 2>/dev/null || true
  exit 0
fi

# ---------------------------------------------------------------- 架构差异
# amd64：BIOS(isolinux) + UEFI(GRUB)，内核 linux-image-amd64
# arm64：仅 UEFI(GRUB AA64)，内核 linux-image-arm64（syslinux 不支持 arm64）
# 说明：除 *-bin（生成引导器用）外，还必须包含可「安装」的 grub 元包，
# 否则 calamares-bootloader-config 在目标系统里 apt install 会失败，
# 目标也缺少 /etc/default/grub 与 /boot/grub（安装阶段会报 Directory nonexistent）。
case "$ARCH" in
  amd64)
    ARCH_PKGS="linux-image-amd64 grub-efi-amd64-bin grub-efi-amd64 grub-pc-bin grub-pc grub-common"
    BOOTLOADERS="syslinux grub-efi"
    GRUB_EFI_PKG="grub-efi-amd64"
    ;;
  arm64)
    ARCH_PKGS="linux-image-arm64 grub-efi-arm64-bin grub-efi-arm64 grub-common"
    BOOTLOADERS="grub-efi"
    GRUB_EFI_PKG="grub-efi-arm64"
    ;;
  *)
    die "不支持的架构: $ARCH（可选 amd64 / arm64）"
    ;;
esac
log "目标架构: ${ARCH}（内核/引导包 ${ARCH_PKGS}，ISO 引导器 ${BOOTLOADERS}）"

# 内核与目标机 grub 工具由架构决定（安装器要把 GRUB 写到目标硬盘），构建前动态生成包列表
mkdir -p config/package-lists
cat > config/package-lists/nadbine-arch.list.chroot <<EOF
# 由 build.sh 按目标架构生成，请勿手工编辑
$(printf '%s\n' $ARCH_PKGS)
EOF

# ---------------------------------------------------------------- 1. 生成品牌资源
log "生成品牌资源（壁纸 / Logo / Plymouth）"
mkdir -p config/includes.chroot
python3 tools/gen-assets.py

# ---------------------------------------------------------------- 1b. 备用安装器（d-i 引导镜像）
# debian-installer-launcher 通过 kexec 从 live 介质根目录的 /install/ 启动 Debian 官方安装器，
# 因此需要把 d-i 的 netboot 内核与 initrd 放进 ISO 根目录（download 到 includes.binary）。
# 该安装器在安装过程中需联网下载软件包；失败不影响主构建（Calamares 仍是主安装器）。
if [ "${DI_FALLBACK:-1}" = "1" ]; then
  log "准备备用安装器：下载 d-i netboot 引导镜像（${ARCH}）"
  DI_DIR="config/includes.binary/install"
  mkdir -p "$DI_DIR"
  DI_BASE="https://deb.debian.org/debian/dists/${DIST}/main/installer-${ARCH}/current/images/netboot/debian-installer/${ARCH}"
  if curl -fsSL --retry 3 --connect-timeout 20 -o "$DI_DIR/vmlinuz" "${DI_BASE}/linux" \
     && curl -fsSL --retry 3 --connect-timeout 20 -o "$DI_DIR/initrd.gz" "${DI_BASE}/initrd.gz"; then
    log "备用安装器镜像就绪：$(du -h "$DI_DIR/vmlinuz" | cut -f1) + $(du -h "$DI_DIR/initrd.gz" | cut -f1)"
  else
    rm -f "$DI_DIR/vmlinuz" "$DI_DIR/initrd.gz"
    log "警告：d-i 镜像下载失败，备用安装器将不可用（不影响主构建）"
  fi
fi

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
  --bootloaders "$BOOTLOADERS" \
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
