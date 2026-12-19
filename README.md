# NadbineOS

基于 **Debian 13（trixie）** 的 GNU/Linux 发行版，代号 **Dorado**，1.0 版本。
默认桌面为 GNOME（Wayland），预置完整中文环境（`zh_CN.UTF-8` + Noto CJK 字体 + fcitx5 输入法），
并带有独立品牌标识：启动菜单、Plymouth 开机动画、GDM 登录界面、桌面壁纸与系统图标。

> 这是一个**可构建的真实发行版工程**，不是示例代码：执行一条命令即可产出可 U 盘启动的 `iso-hybrid` 镜像。

---

## 1. 发行版构成

| 项目 | 取值 |
| --- | --- |
| 上游基础 | Debian GNU/Linux 13 `trixie` |
| 支持架构 | `amd64` + `arm64`（`ARCH=arm64` 或 `make docker-build-all`） |
| 镜像形态 | `iso-hybrid`，同时支持 BIOS 与 UEFI 启动 |
| 引导器 | BIOS：isolinux / syslinux　UEFI：GRUB EFI |
| 压缩格式 | squashfs + xz |
| 桌面环境 | GNOME（`task-gnome-desktop`）+ GDM3 |
| 中文环境 | `zh_CN.UTF-8`、Noto CJK、fcitx5 + 中文输入法 |
| live 账号 | 用户名 `user`，密码 `live`（`sudo` 免密切换 root） |
| 默认时区 | `Asia/Shanghai` |
| 软件源 | `deb.debian.org`（含 `non-free-firmware` 固件） |

## 2. 目录结构

```
NadbineOS/
├── build.sh                    构建入口（唯一需要执行的脚本）
├── Makefile                    make 封装：资产 / 构建 / Docker / 清理
├── VERSION                     发行版版本号
├── branding/
│   └── nadbine-logo.svg        矢量 Logo 源文件
├── docker/
│   └── Dockerfile              构建容器（Debian 13 + live-build 全套依赖）
├── .github/workflows/
│   └── build-iso.yml           CI：手动触发构建 / 打 tag 自动发布 Release
├── tools/
│   └── gen-assets.py           品牌位图生成器（纯标准库，产出壁纸/Logo/开机画面）
└── config/                     live-build 配置（核心资产）
    ├── common                  通用：镜像名称、APT 行为、ISO 元信息
    ├── bootstrap               debootstrap 阶段的软件源
    ├── chroot                  chroot 阶段：overlay + squashfs
    ├── binary                  binary 阶段：混合启动、内核参数
    ├── package-lists/
    │   ├── nadbine-base.list.chroot       内核/固件/live 运行时/命令行工具
    │   ├── nadbine-desktop.list.chroot    GNOME 桌面与常用应用
    │   └── nadbine-cjk.list.chroot        中文字体与输入法
    ├── includes.chroot/        直接覆盖进根文件系统的文件（品牌化的关键）
    │   ├── etc/os-release                 系统标识（NAME/ID/PRETTY_NAME）
    │   ├── etc/lsb-release、etc/nadbine-release
    │   ├── etc/issue、etc/issue.net       终端欢迎信息
    │   ├── etc/default/grub.d/99-nadbine.cfg
    │   ├── etc/gdm3/greeter.dconf-defaults 登录界面壁纸
    │   ├── etc/dconf/db/nadbine.d/00-nadbine-defaults  桌面默认值
    │   ├── etc/xdg/autostart/             隐藏 GNOME 初始设置向导
    │   ├── etc/skel/.config/autostart/    fcitx5 自启
    │   └── usr/share/plymouth/themes/nadbine/  开机动画主题
    └── hooks/live/
        ├── 0100-nadbine-branding.hook.chroot   Plymouth / GRUB / 图标缓存
        ├── 0200-nadbine-locale.hook.chroot     locale / 时区 / 输入法
        ├── 0300-nadbine-desktop.hook.chroot    dconf / skel / 字体缓存
        ├── 0400-nadbine-cleanup.hook.chroot    裁剪体积
        ├── 0100-nadbine-bootmenu.hook.binary   改写引导菜单标题
        └── 0200-nadbine-iso-info.hook.binary   写入介质标识
```

## 3. 构建

### 3.1 方式一：Docker（推荐，macOS / 任意主机）

```bash
make docker-build-all      # 一次产出 amd64 + arm64 两个 ISO（推荐）
make docker-build          # 只构建 amd64
ARCH=arm64 make docker-build   # 只构建 arm64
```

等价于用 `docker/Dockerfile` 起一个 Debian 13 容器，挂载当前目录后执行 `./build.sh`。
`iso-hybrid` 需要 loop 设备，因此容器以 `--privileged` 运行。
`docker-build-all` 按 `ARCHS`（默认 `amd64 arm64`）串行构建：两个架构的 `lb clean --purge` 会互相覆盖工作目录，不能并行。

在 Apple Silicon 上，arm64 是原生速度，amd64 经 QEMU 模拟会慢 2~3 倍，建议先跑 arm64 验证流程。

### 3.2 方式二：Debian / Ubuntu 主机

```bash
sudo apt install live-build debootstrap xorriso squashfs-tools isolinux syslinux-common \
                 grub-efi-amd64-bin grub-pc-bin grub-efi-arm64-bin mtools dosfstools python3
sudo ./build.sh              # 仅 amd64
sudo ./build.sh --all        # amd64 + arm64 串行构建
```

首次构建需下载约 2~3 GB 软件包，耗时主要取决于网络速度。

### 3.3 arm64 镜像

`build.sh` 已按架构参数化，切换 `ARCH` 即可，无需改配置：

```bash
# Apple Silicon 上为原生构建（快）；Intel 主机则走 QEMU（明显变慢）
ARCH=arm64 make docker-build

# 在 arm64 主机（如树莓派/arm 服务器）本机构建
sudo ARCH=arm64 ./build.sh
```

自动发生的变化：

| 项 | amd64 | arm64 |
| --- | --- | --- |
| 内核 | `linux-image-amd64` | `linux-image-arm64` |
| 引导器 | `syslinux` + `grub-efi`（BIOS/UEFI 双启） | 仅 `grub-efi`（UEFI AA64，syslinux 不支持 arm64） |
| 产物 | `dist/NadbineOS-1.0-amd64.iso` | `dist/NadbineOS-1.0-arm64.iso` |

**arm64 镜像的启动边界（重要）**：ISO 只含 UEFI/AA64 引导，无法在 Apple Silicon Mac 的裸机上直接启动。

- 可用：QEMU/UTM（UEFI 固件）虚拟机、树莓派 4/5（需刷 UEFI 固件）、ARM 服务器、`virt` 机型
- QEMU 验证示例：

```bash
qemu-system-aarch64 -M virt -cpu max -m 4096 -smp 4 \
  -bios /usr/share/qemu-efi-aarch64/QEMU_EFI.fd \
  -device virtio-gpu-pci -device usb-kbd -device usb-tablet \
  -cdrom dist/NadbineOS-1.0-arm64.iso
```

- 想让 Apple Silicon 裸机启动，需要 Asahi Linux 的 UEFI 环境（m1n1），不属于本项目的支持范围。

### 3.4 产物

```
dist/NadbineOS-1.0-amd64.iso   + .sha256     # BIOS + UEFI
dist/NadbineOS-1.0-arm64.iso   + .sha256     # 仅 UEFI (AA64)
```

写入 U 盘与虚拟机验证：

```bash
sudo dd if=dist/NadbineOS-1.0-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
make verify                          # 校验 amd64 的 sha256
make verify ARCH=arm64               # 校验 arm64 的 sha256
qemu-system-x86_64 -enable-kvm -m 4096 -cdrom dist/NadbineOS-1.0-amd64.iso
```

## 4. 定制指南

| 想改什么 | 改哪里 |
| --- | --- |
| 增删软件包 | `config/package-lists/*.list.chroot`，一行一个包名 |
| 版本号 | `VERSION`、`config/includes.chroot/etc/os-release`、`build.sh` 中的 `CODENAME` |
| 壁纸 / Logo / 开机画面 | `tools/gen-assets.py` 中的配色常量与绘制函数，改完 `make assets` |
| 默认壁纸、主题、任务栏图标 | `config/includes.chroot/etc/dconf/db/nadbine.d/00-nadbine-defaults` |
| 登录界面 | `config/includes.chroot/etc/gdm3/greeter.dconf-defaults` |
| 终端欢迎语 | `config/includes.chroot/etc/issue` |
| 内核启动参数、语言、时区 | `config/binary` 的 `LB_BOOTAPPEND_LIVE` |
| 软件源（国内加速） | `config/bootstrap` 替换为 `mirrors.tuna.tsinghua.edu.cn/debian/` 等 |
| live 用户名/密码 | `config/binary` 的 `LB_BOOTAPPEND_LIVE` 增加 `username=`、`user-password=` |
| 引导菜单文字 | `config/hooks/live/0100-nadbine-bootmenu.hook.binary` |
| 构建后处理 | `config/hooks/live/`（`.hook.chroot` 在根文件系统内，`.hook.binary` 在镜像目录内） |

## 5. 持续集成（GitHub Actions）

工作流文件：`.github/workflows/build-iso.yml`

- **手动触发**：仓库 Actions 页 → `Build NadbineOS ISO` → Run workflow，产物作为 artifact 保留 7 天。
- **打标签自动发布**：`git tag v1.0 && git push origin v1.0`，构建成功后自动创建 Release 并附加 ISO 与 sha256。
- **双架构并行**：matrix 同时构建 `amd64`（`ubuntu-latest`）与 `arm64`（`ubuntu-24.04-arm`，原生速度），单个架构失败不影响另一个（`fail-fast: false`）。
- **合并发布**：两个任务都往同一个 tag 追加产物（`gh release create ... || true` + `gh release upload --clobber`），最终 Release 里同时有 amd64 与 arm64 的 ISO。
- 构建器与本地一致：CI 复用 `docker/Dockerfile` + `make docker-build`，因此 CI 与本地产出的行为可复现。
- 两个平台细节已处理：GitHub Release 单附件上限 2 GB（超过时自动按 1.9 GB 分卷，Release 说明里给出 `cat` 合并命令）；runner 磁盘需先清理（工作流第一步释放约 20 GB）。

首次跑 CI 建议先手动触发一次，确认 `dist/` 里两个 ISO 都在再打标签。

> `ubuntu-24.04-arm` 是 GitHub 官方的 arm64 托管运行器，目前**公共仓库可用**。若你的仓库是私有的导致该运行器不可用，把 matrix 里 arm64 的 `runner` 改成 `ubuntu-latest` 即可（x86 上经 QEMU 模拟，构建时间成倍增加）。

## 6. 已知限制与后续路线

当前版本是**可启动的 live 系统**，尚未包含：

- **图形安装器**：未打包 `debian-installer` / Calamares。下一步可在 binary 阶段接入 Calamares（已有 Ubuntu 系参考实现），或启用 `--debian-installer live` 并保留安装菜单项。
- **签名与校验链**：未做 ISO 的 GPG 签名，`apt` 仍使用 Debian 官方密钥。后续可自建 `nadbine-archive-keyring`。
- **自有软件仓库**：目前全部软件来自 Debian 官方源；品牌包（如 `nadbine-desktop`、`nadbine-wallpaper`）建议后续拆成独立 `.deb`，用 `reprepro` 托管。
- **安全启动**：UEFI 引导为未签名 GRUB，部分主板需关闭 Secure Boot；尚未接入 shim 签名链。
- **多架构扩展**：目前支持 amd64 与 arm64；`riscv64`、`i386` 等需在 `build.sh` 的架构分支中补充内核与引导器映射（riscv64 还需 U-Boot/EFI 适配）。

## 7. 许可

- 构建脚本、配置与品牌素材：由 NadbineOS 项目提供，可按需选择 MIT 或 GPL-3.0 发布（建议仓库根目录补充 `LICENSE`）。
- 镜像内 Debian 组件遵循各自的自由软件许可；`non-free-firmware` 组件请遵守其原始授权，仅用于硬件驱动。
- `Debian`、`GNOME` 等名称与标识归各自权利人所有，NadbineOS 与其无隶属关系。
