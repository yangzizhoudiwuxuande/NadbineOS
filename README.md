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
| 安装方式 | live 直接运行，或使用 Calamares 图形安装器写入硬盘 |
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
    │   ├── nadbine-base.list.chroot       固件/live 运行时/命令行工具
    │   ├── nadbine-desktop.list.chroot    GNOME 桌面与常用应用
    │   ├── nadbine-cjk.list.chroot        中文字体与输入法
    │   ├── nadbine-installer.list.chroot  Calamares 及分区/引导工具
    │   └── nadbine-arch.list.chroot       内核与 grub 工具（build.sh 按架构生成）
    ├── includes.chroot/        直接覆盖进根文件系统的文件（品牌化的关键）
    │   ├── etc/os-release                 系统标识（NAME/ID/PRETTY_NAME）
    │   ├── etc/lsb-release、etc/nadbine-release
    │   ├── etc/issue、etc/issue.net       终端欢迎信息
    │   ├── etc/default/grub.d/99-nadbine.cfg
    │   ├── etc/gdm3/greeter.dconf-defaults 登录界面壁纸
    │   ├── etc/dconf/db/nadbine.d/00-nadbine-defaults  桌面默认值
    │   ├── etc/xdg/autostart/             隐藏 GNOME 初始设置向导
    │   ├── etc/skel/.config/autostart/    fcitx5 自启
    │   ├── etc/skel/Desktop/              桌面「安装 NadbineOS」图标
    │   ├── etc/calamares/                 安装器 settings + 模块配置 + 品牌
    │   ├── etc/polkit-1/rules.d/49-nadbine-installer.rules  安装器免密授权
    │   ├── usr/local/bin/nadbine-install  安装器启动器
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

### 3.5 下载已发布的镜像（国内加速）

CI 产物有两种取用方式，速度差别很大：

- **Actions artifact**：需要登录 + API token，且是签名 URL，代理加速不通用，**不推荐**用于下载 4 GB 镜像。
- **Release 附件**：匿名可直链，可套任意 GitHub 加速前缀，配合 `tools/fetch-iso.sh` 自动分卷下载 / 续传 / 校验。

```bash
# 先让 CI 发布 Release（生成公开附件）
git tag v1.0 && git push origin v1.0

# 走加速前缀下载（脚本会自动处理分卷合并与 sha256 校验）
brew install aria2                      # 可选，装上后自动多线程
./tools/fetch-iso.sh amd64 https://ghproxy.net/
./tools/fetch-iso.sh arm64 https://ghfast.top/
```

加速前缀可自选，常见的有 `https://ghproxy.net/`、`https://ghfast.top/`、`https://gh-proxy.com/`（第三方服务，稳定性会变化，可换用）。

更彻底的做法是**本地直接构建**，完全不依赖 GitHub 下载，只从 Debian 源拉包：

```bash
# 先在 config/bootstrap 里换成国内镜像（tuna / 阿里云），再本地构建
make docker-build-all
```

## 4. 安装到硬盘（Calamares）

live 桌面里自带图形安装器 Calamares，可以把系统写进硬盘：

| 入口 | 说明 |
| --- | --- |
| 桌面图标「安装 NadbineOS」 | live 用户首次登录即可见（GNOME 首次双击可能需右键「允许启动」） |
| 应用菜单 → 系统 → 安装 NadbineOS | 等同桌面图标 |
| 终端 `sudo nadbine-install` | 排查问题时用，会打印详细日志 |

安装流程：语言/时区 → 键盘 → 分区（支持「擦除磁盘」与手动分区、LUKS 加密、ext4/btrfs/xfs/f2fs）→ 创建用户 → 摘要 → 写入。

实现要点：

- **配置底座是 `calamares-settings-debian`**：Debian 的 `calamares` 包本身不含任何 `settings.conf` / 模块配置，且模块安装在 `/usr/lib/<multiarch>/calamares/modules`（例如 `x86_64-linux-gnu`）。因此必须依赖 `calamares-settings-debian` 提供的 `/etc/calamares`，仓库只覆盖品牌目录和启动器。手写 settings 极易因 `modules-search` 路径不对导致「打开即失败」。
- 品牌切换由 `0100-nadbine-branding.hook.chroot` 完成：把 `/etc/calamares/settings.conf` 的 `branding:` 改成 `nadbine`，并把 Logo / 欢迎图复制进 `/etc/calamares/branding/nadbine/`；构建日志会打印实际模块目录与模块数量，便于提前发现问题。
- `unpackfs` 从 `/run/live/rootfs/filesystem.squashfs` 解包到目标分区（Debian 官方配置即此路径），安装速度接近磁盘写入速度，无需联网重装软件包。
- `bootloader` 模块调用 `grub-install`：amd64 自动区分 UEFI / BIOS，arm64 走 `arm64-efi`；Debian 提供的 EFI helper 会处理无 NVRAM 的 fallback。
- 免密启动靠 `/etc/polkit-1/rules.d/49-nadbine-installer.rules`（`sudo` 组 + `/usr/bin/calamares`、`/usr/bin/env ... calamares` 放行）。
- 启动器 `/usr/local/bin/nadbine-install` **不依赖 Debian 的启动脚本**：依次尝试 `sudo -n`（live 默认免密，最可靠）→ `pkexec`（已配免密规则）→ 失败弹窗；全过程写 `/tmp/nadbine-install.log`。启动器在 git 里就是 `100755`，不依赖钩子补权限。
- 桌面图标由 `calamares-settings-debian` 的 autostart 放置，`nadbine-trust-desktop` 负责 `gio set metadata::trusted true`，避免 GNOME「不受信任的启动器」导致双击无效。
- 登录时 `nadbine-diag` 会自动把环境信息写入 `/tmp/nadbine-diag.txt`，排查时优先看它。

**备用安装器（Debian 官方 d-i）**

镜像同时打包了 `debian-installer-launcher`（应用菜单中显示为「安装 NadbineOS（传统安装器）」）。它通过 `kexec` 从 live 会话切换到 Debian 官方安装器，用于 Calamares 不可用时兜底：

- 引导镜像由 `build.sh` 自动从 `deb.debian.org` 下载到 ISO 根目录的 `/install/vmlinuz` 与 `/install/initrd.gz`（`DI_FALLBACK=0` 可关闭）
- 安装过程**需要联网**从 Debian 源下载软件包，界面为传统的文本/GTK 风格，品牌定制空间很小
- 依赖 `kexec-tools`；虚拟机中若 kexec 失败，可重启后在引导菜单选择正常启动再重装

**排查安装器启动问题**

```bash
cat /tmp/nadbine-diag.txt                        # 登录后自动生成的诊断快照
sudo nadbine-install -d                          # 前台运行，报错直接可见
tail -50 /tmp/nadbine-install.log
ls -d /usr/lib/*/calamares/modules               # 模块必须在这里
grep '^branding:' /etc/calamares/settings.conf   # 应为 branding: nadbine
sudo -n true && echo "免密 sudo 正常"            # 启动器首选通道
```

**首次实测建议**：先装到虚拟机（UTM/QEMU）验证 GRUB 与 GDM 正常，再装真机；分区步骤里若不确定就选「擦除磁盘」，它会自动建 ESP + 根分区。

## 5. 专属应用

### Surfing 浏览器 1.0

NadbineOS 自带浏览器，应用菜单/Dock 中名为 **Surfing**，并已设为系统默认浏览器。

- **引擎**：Debian 自带的 WebKitGTK（`gir1.2-webkit2-4.1`，GTK3 API）。渲染与 JS 由 WebKit 负责，兼容性等同于 GNOME Web/Safari 系
- **外壳自研**：标签页、地址栏（自动识别网址/搜索词）、前进后退、刷新、起始页、快捷键均由本仓库代码实现
- **起始页**：深色品牌渐变 + 搜索框 + 常用链接，纯 data URI 渲染，无需联网资源
- **快捷键**：`Ctrl+T` 新标签页、`Ctrl+W` 关闭标签、`Ctrl+L` 聚焦地址栏、`Ctrl+R` 刷新、`Ctrl+Q` 退出

代码位置：`config/includes.chroot/usr/local/bin/surfing`（Python + PyGObject）
包依赖：`config/package-lists/nadbine-apps.list.chroot`

自定义外观只改文件顶部的 `HOME_HTML` 常量即可；换搜索引擎改 `SEARCH_ENGINE`。

### Nadbine 文件（文件管理器）

应用菜单 → 「文件管理器」，并已注册为 `inode/directory` 的默认处理程序（在浏览器里点「打开文件夹」会用它）。

- 侧边栏书签：主目录、桌面、文档、下载、音乐、图片、视频、回收站、根目录
- 历史前进/后退、路径栏直接输入跳转、上级目录、显示隐藏文件
- 列表显示图标、名称、大小、修改时间；双击打开文件夹或用默认程序打开文件
- 右键菜单：打开、用 Surfing 打开、重命名、移到回收站（调用 `gio trash`）、复制路径、新建文件夹、刷新
- 快捷键：`Alt+←/→`、`F5` 刷新、`F2` 重命名、`Delete` 移到回收站

### Wave（音乐播放器）

应用菜单 → 「音乐播放器」。GStreamer `playbin` 负责解码，界面与播放列表自研。

- 添加单个/多个音乐文件或整个文件夹（递归扫描 mp3/flac/ogg/opus/m4a/wav/wma/ape 等）
- 播放/暂停、上一首/下一首、进度拖动、音量；播放结束自动下一首
- 自动读取标签里的标题与艺术家并更新列表与窗口标题
- 快捷键：`空格` 播放暂停、`←/→` 上下首
- 依赖 `gstreamer1.0-plugins-{base,good,ugly}`、`gstreamer1.0-libav`、`gstreamer1.0-pulseaudio`，保证 mp3/aac 等专有格式可播

### 关于本机

应用菜单 → 「关于本机」，或命令行 `nadbine-about`。显示发行版、内核、架构、主机名、处理器型号与线程数、内存、根分区占用、图形设备、桌面会话类型、运行时间、设备型号，并支持「复制信息」到剪贴板。

数据全部来自 `/proc`、`/sys` 与 Python 标准库，不依赖 gnome-control-center。代码：`config/includes.chroot/usr/local/bin/nadbine-about`。

> 注意：WebKitGTK 会额外占用约 150–250 MB 镜像空间（依赖 gstreamer 等），如需极小镜像可从 `nadbine-apps.list.chroot` 移除 `gir1.2-webkit2-4.1`（届时 Surfing 无法启动，「关于本机」不受影响）。

## 6. 定制指南

| 想改什么 | 改哪里 |
| --- | --- |
| 增删软件包 | `config/package-lists/*.list.chroot`，一行一个包名 |
| 版本号 | `VERSION`、`config/includes.chroot/etc/os-release`、`build.sh` 中的 `CODENAME` |
| 壁纸 / Logo / 开机画面 | 换壁纸：替换 `assets/wallpaper.png`（构建时自动用于桌面、GRUB、Plymouth）；Logo 与配色在 `tools/gen-assets.py` |
| 默认壁纸、主题、任务栏图标 | `config/includes.chroot/etc/dconf/db/nadbine.d/00-nadbine-defaults` |
| 登录界面 | `config/includes.chroot/etc/gdm3/greeter.dconf-defaults` |
| 终端欢迎语 | `config/includes.chroot/etc/issue` |
| 内核启动参数、语言、时区 | `config/binary` 的 `LB_BOOTAPPEND_LIVE` |
| 软件源（国内加速） | `config/bootstrap` 替换为 `mirrors.tuna.tsinghua.edu.cn/debian/` 等 |
| live 用户名/密码 | `config/binary` 的 `LB_BOOTAPPEND_LIVE` 增加 `username=`、`user-password=` |
| 引导菜单文字 | `config/hooks/live/0100-nadbine-bootmenu.hook.binary` |
| 构建后处理 | `config/hooks/live/`（`.hook.chroot` 在根文件系统内，`.hook.binary` 在镜像目录内） |

## 7. 持续集成（GitHub Actions）

工作流文件：`.github/workflows/build-iso.yml`

- **手动触发**：仓库 Actions 页 → `Build NadbineOS ISO` → Run workflow，产物作为 artifact 保留 7 天。
- **打标签自动发布**：`git tag v1.0 && git push origin v1.0`，构建成功后自动创建 Release 并附加 ISO 与 sha256。
- **双架构并行**：matrix 同时构建 `amd64`（`ubuntu-latest`）与 `arm64`（`ubuntu-24.04-arm`，原生速度），单个架构失败不影响另一个（`fail-fast: false`）。
- **合并发布**：两个任务都往同一个 tag 追加产物（`gh release create ... || true` + `gh release upload --clobber`），最终 Release 里同时有 amd64 与 arm64 的 ISO。
- 构建器与本地一致：CI 复用 `docker/Dockerfile` + `make docker-build`，因此 CI 与本地产出的行为可复现。
- 两个平台细节已处理：GitHub Release 单附件上限 2 GB（超过时自动按 1.9 GB 分卷，Release 说明里给出 `cat` 合并命令）；runner 磁盘需先清理（工作流第一步释放约 20 GB）。

首次跑 CI 建议先手动触发一次，确认 `dist/` 里两个 ISO 都在再打标签。

> `ubuntu-24.04-arm` 是 GitHub 官方的 arm64 托管运行器，目前**公共仓库可用**。若你的仓库是私有的导致该运行器不可用，把 matrix 里 arm64 的 `runner` 改成 `ubuntu-latest` 即可（x86 上经 QEMU 模拟，构建时间成倍增加）。

## 8. 已知限制与后续路线

当前版本是**可启动、可安装的 live 系统**，但仍缺少：

- **安装器实测**：Calamares 配置已就位，但尚未在虚拟机/真机上完成一次完整安装回归（GRUB 写入、EFI fallback 命名、arm64 目标分区）。首次务必先装虚拟机验证。
- **签名与校验链**：未做 ISO 的 GPG 签名，`apt` 仍使用 Debian 官方密钥。后续可自建 `nadbine-archive-keyring`。
- **自有软件仓库**：目前全部软件来自 Debian 官方源；品牌包（如 `nadbine-desktop`、`nadbine-wallpaper`）建议后续拆成独立 `.deb`，用 `reprepro` 托管。
- **安全启动**：UEFI 引导为未签名 GRUB，部分主板需关闭 Secure Boot；尚未接入 shim 签名链。
- **多架构扩展**：目前支持 amd64 与 arm64；`riscv64`、`i386` 等需在 `build.sh` 的架构分支中补充内核与引导器映射（riscv64 还需 U-Boot/EFI 适配）。

## 9. 许可

- 构建脚本、配置与品牌素材：由 NadbineOS 项目提供，可按需选择 MIT 或 GPL-3.0 发布（建议仓库根目录补充 `LICENSE`）。
- 镜像内 Debian 组件遵循各自的自由软件许可；`non-free-firmware` 组件请遵守其原始授权，仅用于硬件驱动。
- `Debian`、`GNOME` 等名称与标识归各自权利人所有，NadbineOS 与其无隶属关系。
