#!/usr/bin/env bash
# NadbineOS ISO 下载助手：支持 GitHub 加速前缀、多线程分卷下载、断点续传与校验
#
# 用法：
#   ./tools/fetch-iso.sh amd64                          # 直连
#   ./tools/fetch-iso.sh amd64 https://ghproxy.net/      # 走加速前缀
#   ./tools/fetch-iso.sh arm64 https://ghfast.top/
#
# 说明：
#   - 需要仓库已推送 v<VERSION> 标签（Release 附件才可匿名下载）
#   - 分卷（超过 2 GB 的镜像）会自动依次下载并合并
#   - 优先使用 aria2c 多线程，否则退回 curl 断点续传
set -euo pipefail

ARCH="${1:-amd64}"
PROXY="${2:-}"
REPO="${REPO:-yangzizhoudiwuxuande/NadbineOS}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
TAG="v${VERSION}"
NAME="NadbineOS-${VERSION}-${ARCH}.iso"
API="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"
RAW="https://github.com/${REPO}/releases/download/${TAG}"
OUT="$ROOT_DIR/dist"

log() { printf '\033[1;34m[下载]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

mkdir -p "$OUT"

# ---------------------------------------------------------------- 列出 Release 附件
log "查询 ${REPO} 的 Release ${TAG}"
ASSETS="$(curl -fsSL -H 'Accept: application/vnd.github+json' "$API" |
    python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for a in data.get("assets", []):
    print(a["name"])
')" || die "无法读取 Release（仓库需公开，且已推送 ${TAG} 标签）"

[ -n "$ASSETS" ] || die "Release ${TAG} 下没有附件"

# 优先下载分卷；未分卷时下载整包
PARTS="$(printf '%s\n' "$ASSETS" | grep -E "^${NAME}\.part-" | sort || true)"
if [ -z "$PARTS" ]; then
    printf '%s\n' "$ASSETS" | grep -qx "$NAME" || die "Release 中找不到 ${NAME}"
    PARTS="$NAME"
fi
COUNT="$(printf '%s\n' "$PARTS" | wc -l | tr -d ' ')"
log "共 ${COUNT} 个文件待下载，保存目录: $OUT"

# ---------------------------------------------------------------- 下载函数
download() {
    local file="$1"
    local url="${PROXY}${RAW}/${file}"
    if command -v aria2c >/dev/null 2>&1; then
        aria2c -x 16 -s 16 -k 1M --continue=true --auto-file-renaming=false \
               --console-log-level=warn --summary-interval=5 \
               -d "$OUT" -o "$file" "$url"
    else
        curl -fL --retry 5 --retry-delay 2 -C - -o "$OUT/$file" "$url"
    fi
}

# ---------------------------------------------------------------- sha256
verify() {
    local file="$1"
    local expected
    expected="$(cut -d' ' -f1 "$OUT/${NAME}.sha256")"
    local actual
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$file" | cut -d' ' -f1)"
    else
        actual="$(shasum -a 256 "$file" | cut -d' ' -f1)"
    fi
    [ "$expected" = "$actual" ] || die "校验失败: $file（期望 ${expected:0:16}…，实际 ${actual:0:16}…）"
    log "校验通过: $(basename "$file")"
}

# ---------------------------------------------------------------- 执行
download "${NAME}.sha256"

if [ "$PARTS" = "$NAME" ]; then
    download "$NAME"
else
    for p in $PARTS; do
        [ -f "$OUT/$p" ] && log "已存在，跳过: $p"
        [ -f "$OUT/$p" ] || download "$p"
    done
    log "合并分卷 → ${NAME}"
    # 按 part-aa / part-ab ... 顺序拼接
    cat "$OUT/${NAME}".part-* > "$OUT/$NAME"
    rm -f "$OUT/${NAME}".part-*
fi

verify "$OUT/$NAME"

log "完成: $OUT/$NAME"
log "写入U盘: sudo dd if=$OUT/$NAME of=/dev/sdX bs=4M status=progress oflag=sync"
