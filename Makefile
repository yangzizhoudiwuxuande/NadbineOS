# NadbineOS 构建入口（make 封装 build.sh / docker）
SHELL := /bin/bash
VERSION := $(shell tr -d '[:space:]' < VERSION)
ARCH ?= amd64
ARCHS ?= amd64 arm64
# amd64 / arm64 一一对应到 Docker 平台：Apple Silicon 上 arm64 为原生构建（快），amd64 走 QEMU（慢）
PLATFORM := linux/$(ARCH)
IMAGE := nadbineos-builder
ISO := dist/NadbineOS-$(VERSION)-$(ARCH).iso

.DEFAULT_GOAL := help

.PHONY: help assets config build docker-image docker-build clean distclean verify

help: ## 显示可用目标
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

assets: ## 仅重新生成品牌资源（壁纸/Logo/Plymouth）
	python3 tools/gen-assets.py

config: assets ## 仅生成 live-build 配置，不构建
	sudo ./build.sh --config

build: assets ## 在当前 Linux 主机上构建 ISO（需 root + live-build）
	sudo ./build.sh --clean

docker-image: ## 构建 Docker 构建器镜像
	docker build --platform $(PLATFORM) -t $(IMAGE):$(ARCH) -f docker/Dockerfile .

docker-build: assets docker-image ## 在 Docker 中构建 ISO（macOS / 非 Debian 主机推荐）
	# 说明：源码挂载到 /src，构建在容器内的 /build 进行，
	# 避免 macOS 文件共享不支持 chroot 所需的嵌套 bind mount；最后只把 ISO 拷回。
	# 容器内是 root，拷回后必须把 dist/ 的属主改回调用者，否则 CI 后续步骤（普通用户）无法写入。
	docker run --rm --privileged --platform $(PLATFORM) -e ARCH=$(ARCH) \
	  -e HOST_UID=$(shell id -u) -e HOST_GID=$(shell id -g) \
	  -v "$(CURDIR)":/src \
	  $(IMAGE):$(ARCH) bash -lc \
	    'cp -a /src/. /build/ && cd /build && ./build.sh --clean \
	     && mkdir -p /src/dist && cp -f dist/*.iso dist/*.sha256 /src/dist/ \
	     && chown -R "$${HOST_UID:-0}:$${HOST_GID:-0}" /src/dist'

docker-build-all: ## 一次构建 amd64 + arm64 两个 ISO（ARCHS 可覆盖）
	@for a in $(ARCHS); do \
	  echo "==== 开始构建 $$a ===="; \
	  $(MAKE) --no-print-directory docker-build ARCH=$$a || exit 1; \
	done
	@echo "==== 双架构构建完成 ===="
	@ls -lh dist/

verify: ## 校验已生成的 ISO
	cd dist && sha256sum -c NadbineOS-$(VERSION)-$(ARCH).iso.sha256

clean: ## 清理构建产物，保留配置与源码
	lb clean >/dev/null 2>&1 || true
	rm -rf dist build.log *.iso
	@echo "已清理 dist/ 与 build.log"

distclean: clean ## 彻底清理（含 cache 与自动生成的构建目录）
	lb clean --purge >/dev/null 2>&1 || true
	rm -rf cache auto binary chroot config/auto
	rm -rf config/includes.chroot/usr/share/backgrounds/nadbine/*.png
	@echo "已彻底清理。config/ 下的手写配置与包列表保持不变"
