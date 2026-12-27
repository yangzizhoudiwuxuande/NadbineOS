#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NadbineOS 品牌位图生成器

仅依赖 Python 标准库（zlib/struct），无需安装 Pillow。
产出物直接写入 config/includes.chroot/，构建时随 chroot 一起打包：

    usr/share/backgrounds/nadbine/wallpaper.png          桌面壁纸 (2560x1440)
    usr/share/backgrounds/nadbine/wallpaper-1080p.png    GRUB 背景 (1920x1080)
    usr/share/plymouth/themes/nadbine/background.png     启动画面背景
    usr/share/plymouth/themes/nadbine/logo.png           启动画面 Logo
    usr/share/nadbine/branding/nadbine-logo.png          品牌 Logo (512)
    usr/share/pixmaps/nadbine-logo.png                   系统图标

用法：python3 tools/gen-assets.py
"""

from __future__ import annotations

import math
import os
import shutil
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "config", "includes.chroot")

# 自定义壁纸：存在 assets/wallpaper.png 时优先使用它，不再生成渐变壁纸
CUSTOM_WALLPAPER = os.path.join(ROOT, "assets", "wallpaper.png")

# NadbineOS 品牌色
BG_TOP = (0x06, 0x0A, 0x18)
BG_BOTTOM = (0x12, 0x1B, 0x3E)
ACCENT_A = (0x5B, 0x8C, 0xFF)   # 星蓝
ACCENT_B = (0xB0, 0x6C, 0xFF)   # 星紫


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else hi if v > hi else v


def mix(c1, c2, t: float):
    t = clamp(t)
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
    )


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge0 == edge1:
        return 0.0
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def write_png(path: str, width: int, height: int, pixel_fn) -> None:
    """pixel_fn(x, y) -> (r, g, b, a)，逐像素写入 8bit RGBA PNG。"""
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter: None
        row = bytearray(width * 4)
        for x in range(width):
            r, g, b, a = pixel_fn(x, y)
            i = x * 4
            row[i] = r & 0xFF
            row[i + 1] = g & 0xFF
            row[i + 2] = b & 0xFF
            row[i + 3] = a & 0xFF
        raw += row

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")

    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as fh:
        fh.write(png)
    print("  生成 %-58s %5.1f KB" % (os.path.relpath(path, ROOT), len(png) / 1024))


# --------------------------------------------------------------------------- 壁纸
def wallpaper_pixel(width: int, height: int):
    """深空渐变 + 中心辉光 + 同心轨道环的抽象壁纸。"""
    gw, gh = float(width), float(height)
    glow_cx, glow_cy, glow_r = 0.34 * gw, 0.28 * gh, 0.85 * gw
    ring_cx, ring_cy = 0.72 * gw, 0.66 * gh
    ring_unit = 0.16 * gw

    def pixel(x: int, y: int):
        u, v = x / gw, y / gh

        # 1. 垂直渐变底
        base = mix(BG_TOP, BG_BOTTOM, v)

        # 2. 左上角辉光（品牌双色叠加）
        d = math.hypot(x - glow_cx, y - glow_cy) / glow_r
        halo = (1.0 - clamp(d)) ** 2.4
        glow = mix(ACCENT_A, ACCENT_B, u * 0.6 + v * 0.4)
        col = mix(base, glow, halo * 0.42)

        # 3. 同心轨道环
        rd = math.hypot(x - ring_cx, y - ring_cy) / ring_unit
        for k in range(1, 5):
            ring = abs(rd - k)
            if ring < 0.05:
                alpha = (1.0 - ring / 0.05) * 0.30 * (1.0 - k * 0.16)
                col = mix(col, mix(ACCENT_A, ACCENT_B, k / 5.0), alpha)

        # 4. 斜向光带
        band = abs((u * 0.55 + v * 0.84) - 0.52)
        if band < 0.22:
            col = mix(col, ACCENT_A, (1.0 - band / 0.22) ** 3 * 0.10)

        # 5. 暗角
        vig = math.hypot(u - 0.5, v - 0.5) / 0.72
        col = mix(col, (0, 0, 0), clamp((vig - 0.55) * 0.85))

        return (col[0], col[1], col[2], 255)

    return pixel


# --------------------------------------------------------------------------- Logo
def logo_pixel(size: int):
    """NadbineOS 标识：环形外框 + 字母 N 的抽象骨架。"""
    half = size / 2.0
    thickness = 0.115
    ring_r = 0.955

    def seg_dist(px, py, ax, ay, bx, by):
        dx, dy = bx - ax, by - ay
        denom = dx * dx + dy * dy
        t = 0.0 if denom == 0 else clamp(((px - ax) * dx + (py - ay) * dy) / denom)
        return math.hypot(px - (ax + t * dx), py - (ay + t * dy))

    def pixel(x: int, y: int):
        # 归一化到 [-1, 1]
        u = (x + 0.5 - half) / half
        v = (y + 0.5 - half) / half

        color = mix(ACCENT_A, ACCENT_B, (u + v) * 0.35 + 0.5)

        # 外环：半径落在 [ring_r - 2t, ring_r] 的窄带内
        r = math.hypot(u, v)
        ring_alpha = smoothstep(ring_r - 2 * thickness - 0.012, ring_r - 2 * thickness + 0.012, r) * \
                     smoothstep(ring_r + 0.012, ring_r - 0.012, r)

        # 字母 N 骨架：左竖、右竖、斜杠
        bar = thickness * 0.72
        d_left = seg_dist(u, v, -0.44, -0.52, -0.44, 0.52) - bar
        d_right = seg_dist(u, v, 0.44, -0.52, 0.44, 0.52) - bar
        d_diag = seg_dist(u, v, -0.44, -0.52, 0.44, 0.52) - bar * 0.92
        d = min(d_left, d_right, d_diag)

        n_alpha = smoothstep(0.02, -0.02, d)

        alpha = max(ring_alpha, n_alpha)
        if alpha <= 0.004:
            return (0, 0, 0, 0)
        return (color[0], color[1], color[2], int(clamp(alpha) * 255))

    return pixel


def solid_pixel(size: int):
    """Plymouth 用的 Logo：带一圈柔光，便于叠在深色背景上。"""
    inner = logo_pixel(size)

    def pixel(x: int, y: int):
        r, g, b, a = inner(x, y)
        if a > 0:
            return (r, g, b, a)
        # 极淡的外圈辉光
        half = size / 2.0
        u = (x + 0.5 - half) / half
        v = (y + 0.5 - half) / half
        d = math.hypot(u, v)
        glow = smoothstep(1.35, 1.0, d) * 0.10 * (1.0 - smoothstep(1.0, 1.02, d))
        if glow <= 0.004:
            return (0, 0, 0, 0)
        c = mix(ACCENT_A, ACCENT_B, (u + v) * 0.35 + 0.5)
        return (c[0], c[1], c[2], int(clamp(glow) * 255))

    return pixel


def main() -> None:
    print("NadbineOS 品牌资源生成：")

    brand_dir = os.path.join(OUT, "usr/share/nadbine/branding")
    wall_dir = os.path.join(OUT, "usr/share/backgrounds/nadbine")
    ply_dir = os.path.join(OUT, "usr/share/plymouth/themes/nadbine")

    # 目录可能不存在：backgrounds 目录里的历史文件都被 .gitignore 排除，
    # 全新克隆的仓库里没有该目录，直接 copyfile 会报 FileNotFoundError
    for d in (brand_dir, wall_dir, ply_dir, os.path.join(OUT, "usr/share/pixmaps")):
        os.makedirs(d, exist_ok=True)

    # 壁纸：优先使用 assets/wallpaper.png（用户提供的成品图），否则生成渐变图
    custom = os.path.isfile(CUSTOM_WALLPAPER)
    if custom:
        for name in ("wallpaper.png", "wallpaper-1080p.png"):
            shutil.copyfile(CUSTOM_WALLPAPER, os.path.join(wall_dir, name))
        print("  复制   assets/wallpaper.png → 桌面壁纸 / GRUB 背景")
    else:
        write_png(os.path.join(wall_dir, "wallpaper.png"), 2560, 1440, wallpaper_pixel(2560, 1440))
        write_png(os.path.join(wall_dir, "wallpaper-1080p.png"), 1920, 1080, wallpaper_pixel(1920, 1080))

    # Plymouth 素材
    if custom:
        shutil.copyfile(CUSTOM_WALLPAPER, os.path.join(ply_dir, "background.png"))
    else:
        write_png(os.path.join(ply_dir, "background.png"), 1920, 1080, wallpaper_pixel(1920, 1080))
    write_png(os.path.join(ply_dir, "logo.png"), 240, 240, solid_pixel(240))

    # 品牌 Logo
    write_png(os.path.join(brand_dir, "nadbine-logo.png"), 512, 512, logo_pixel(512))
    write_png(os.path.join(OUT, "usr/share/pixmaps/nadbine-logo.png"), 256, 256, logo_pixel(256))

    # 壁纸冗余副本，供 Docker/无图形化环境兜底
    for name in ("wallpaper.png", "wallpaper-1080p.png"):
        src = os.path.join(wall_dir, name)
        dst = os.path.join(brand_dir, name)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(src, dst)

    # 矢量源文件（可被桌面环境直接引用）
    src_svg = os.path.join(ROOT, "branding", "nadbine-logo.svg")
    if os.path.isfile(src_svg):
        shutil.copyfile(src_svg, os.path.join(brand_dir, "nadbine-logo.svg"))
        print("  复制   branding/nadbine-logo.svg")

    print("完成。")


if __name__ == "__main__":
    main()
