<div align="center">

# nginx-docker-build

**在 Docker 模拟的 CentOS 7.6.1810 环境中构建 nginx / OpenResty 二进制，用于生产平滑升级**

[![GitHub Actions](https://img.shields.io/github/actions/workflow/status/JackCh3n/nginx-docker-build/build.yml?label=build&logo=github)](https://github.com/JackCh3n/nginx-docker-build/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/JackCh3n/nginx-docker-build?label=release&sort=semver)](https://github.com/JackCh3n/nginx-docker-build/releases)
[![License](https://img.shields.io/github/license/JackCh3n/nginx-docker-build)](LICENSE)
[![CentOS](https://img.shields.io/badge/CentOS-7.6.1810-blue)](https://hub.docker.com/_/centos)

**语言 / Language：[中文](#中文) | [English](#english)**

</div>

---

# 中文

## 项目简介

生产环境往往存在**多台 CentOS 7.6 服务器、nginx 安装路径不统一**的情况：

| 服务器类型 | `nginx -t` 输出 | 安装方式 |
|---|---|---|
| 类型 A | `/etc/nginx/conf/nginx.conf` | 标准 nginx（`--prefix=/etc/nginx`） |
| 类型 B | `/usr/local/openresty/nginx/conf/nginx.conf` | OpenResty（`--prefix=/usr/local/openresty`） |

平滑升级（`kill -USR2` 热升级）要求**新二进制的 `prefix` / `conf-path` 与线上运行实例完全一致**，否则新进程无法读取同一份配置、日志和 pid 文件。本项目在 Docker 容器中**精确复刻生产工具链**（glibc 2.17 / gcc 4.8.5 / OpenSSL 1.0.2k-fips），按需构建**与各服务器路径一一对应的二进制**，开箱即用。

## 功能特性

- 🐳 **Docker 模拟 CentOS 7.6.1810** 构建环境（官方 `centos:7.6.1810` 镜像 + EOL 后 vault 源修复）
- 🧩 **参数化构建** —— 构建时传入 `--prefix`、`--conf-path`、版本号（命令行参数或环境变量均可）
- ☁️ **双云端 CI** —— GitHub Actions + CNB (cnb.cool) 流水线，无需本地 Docker
- 🏷️ **主线 / 稳定版发布语义** —— 分支推送发布 `latest` 滚动版本；打 `vNginx-*` / `vOpenResty-*` git tag 发布固化稳定版
- 🔒 **支持 OpenSSL 3.x** —— 静态编入 OpenSSL 3.5.7（LTS），可在 CentOS 7 上编译最新 OpenResty 1.31.x
- 📦 **OpenResty 完整运行包** —— 附带 `luajit/` `lualib/` `site/` 运行时目录，解压即完整环境
- ✅ **已在真实 CentOS 7.9 服务器冒烟验证**（`-t` 路径匹配 + HTTP 200）

## 目录结构

```
.
├── Dockerfile                     # CentOS 7.6.1810 + 编译依赖（已修复 EOL 源）
├── build-nginx.sh                 # 容器内参数化构建脚本（核心）
├── build.sh                       # 宿主机一键构建入口（本地有 Docker 时）
├── .github/workflows/build.yml    # GitHub Actions 流水线
├── .cnb.yml                       # CNB (cnb.cool) 流水线
├── dist/                          # 构建产物输出目录
└── LICENSE                        # MIT
```

## 快速开始

### 方式一：云端 CI 构建（推荐，无需本地 Docker）

本地/内网拉取 Docker Hub 镜像受限时，直接使用云端 CI——构建节点网络可正常拉取 `centos:7.6.1810`。

- **CNB (cnb.cool)**：推送到 `main`/`master` 分支自动构建两套二进制并发布到 `latest` Release。
- **GitHub Actions**：推送到 `main` 自动构建；也可在 Actions 页面点击 **Run workflow**，手动输入任意 `prefix` / `conf-path` / 版本号。

> ⚠️ 二进制**必须**在本仓库 Dockerfile（CentOS 7.6 容器）内编译——直接在 ubuntu runner 上编译会链接 glibc 2.35+，无法在 CentOS 7.6（glibc 2.17）上运行。

### 方式二：本地 Docker 构建

```bash
# 1. 构建镜像
docker build -t nginx-builder:centos7.6 .

# 2a. 构建标准 nginx（类型 A）
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.4

# 2b. 构建 OpenResty（类型 B）
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.25.3.2

# 2c. 也可用环境变量传参
docker run --rm -v "$PWD/dist:/opt/dist" \
  -e NGINX_PREFIX=/usr/local/nginx \
  -e NGINX_CONF_PATH=/usr/local/nginx/conf/nginx.conf \
  nginx-builder:centos7.6 --variant standard
```

## 参数说明

| 命令行参数 | 环境变量 | 默认值 | 说明 |
|---|---|---|---|
| `--variant` | `NGINX_VARIANT` | `standard` | `standard` \| `openresty` |
| `--prefix` | `NGINX_PREFIX` | `/etc/nginx` | nginx 安装前缀（仅 standard） |
| `--conf-path` | `NGINX_CONF_PATH` | `$prefix/conf/nginx.conf` | 配置文件路径（仅 standard） |
| `--nginx-version` | `NGINX_VERSION` | `1.30.4` | nginx 版本号 |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.25.3.2` | OpenResty 版本号 |
| `--openssl-version` | `OPENSSL_VERSION` | （空） | 静态编入该 OpenSSL 源码（如 `3.5.7`） |
| `--output` | `OUTPUT_DIR` | `/opt/dist` | 产物输出目录 |
| `--jobs` | `NGINX_JOBS` | `nproc` | 编译并行数 |

## 版本语义：主线 vs 稳定版

采用标准 Git 语义：

| 触发方式 | 场景 | 构建内容 | Release |
|---|---|---|---|
| push 到 `main` / `master` | **主线版本** | 默认两套（nginx + OpenResty） | `latest`（每次推送覆盖更新） |
| git tag `vNginx-x.y.z` | **稳定版 nginx** | 仅该版本 nginx | tag 同名 Release（固化） |
| git tag `vOpenResty-x.y.z` | **稳定版 OpenResty** | 仅该版本 OpenResty | tag 同名 Release（固化） |
| GitHub 手动触发 | 任意版本 | 按输入版本构建 | `vNginx-{v}` / `vOpenResty-{v}` |

```bash
# 发布稳定版 nginx 1.30.4
git tag vNginx-1.30.4 && git push --tags

# 发布稳定版 OpenResty 1.25.3.2
git tag vOpenResty-1.25.3.2 && git push --tags

# 更新稳定版（同版本重打 tag，覆盖文件）
git tag -f vNginx-1.30.4 && git push --force --tags
```

**CNB 平台更新规则**：CNB 的 `git:release` 插件**不幂等**——同 tag 二次推送会因 Release 已存在而失败。
更新 CNB 稳定版前，需先在 CNB Release 页面**删除该 tag 的旧 Release**，再重新推送 tag（重新构建并上传）。
GitHub 侧无此限制（同 tag 重跑自动覆盖文件）。

稳定版 Release 附件可重复更新（GitHub 同 tag 重跑自动覆盖文件）。

## OpenSSL 高版本方案（构建新版 OpenResty）

新版 OpenResty（1.27+/1.29+/1.31+）的 lua 模块引用了 **OpenSSL 1.1+ 新函数**（`SSL_SESSION_is_resumable`、`SSL_get_client_random` 等），而 CentOS 7 系统自带 OpenSSL 1.0.2k 没有这些函数，链接会失败。**静态编入高版本 OpenSSL 即可解决**（已实测验证）：

```
✅ OpenResty 1.31.1.1 + OpenSSL 3.5.7 (LTS)  在 CentOS 7.6 容器编译成功
```

**用法（GitHub Actions 手动触发时输入）：**

| 输入 | 值 | 说明 |
|---|---|---|
| `openresty-version` | `1.31.1.1` | 新版 OpenResty |
| `openssl-version` | `3.5.7` | 静态编入 OpenSSL 3.5 LTS（EOL 2030-04） |

**上线前注意事项：**
- OpenSSL 3.x 默认 security level 2：禁 TLS1.0/1.1、禁 SHA1 证书链、禁弱 DH——**内网若有老旧终端可能连不上**，需评估客户端兼容性
- FIPS/等保：OpenSSL 3.x 采用 provider 模式 FIPS（与 `1.0.2k-fips` 不同），需按合规要求评估
- 若 3.5.x 在 CentOS 7 上编译失败，可退回 `3.0.21`（LTS）
- OpenSSL 3.x 编译需要额外 perl 模块（`IPC::Cmd`、`Time::Piece` 等），Dockerfile 已内置

## 平滑升级流程（线上操作参考）

> 以类型 A（标准 nginx，`--prefix=/etc/nginx`）为例，替换前务必先备份。

```bash
# 1. 备份原二进制
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. 放入新二进制
cp dist/nginx-1.30.4-std/nginx /etc/nginx/sbin/nginx.new

# 3. 用新二进制校验配置（路径必须与本机一致）
/etc/nginx/sbin/nginx.new -t

# 4. 平滑升级（USR2 启动新 master -> WINCH 退出旧 worker -> QUIT 退出旧 master）
kill -USR2 $(cat /etc/nginx/logs/nginx.pid)
sleep 2
kill -WINCH $(cat /etc/nginx/logs/nginx.pid.oldbin)
sleep 2
kill -QUIT $(cat /etc/nginx/logs/nginx.pid.oldbin)

# 5. 异常回滚
kill -HUP $(cat /etc/nginx/logs/nginx.pid.oldbin)   # 旧 master 重启 worker
kill -QUIT $(cat /etc/nginx/logs/nginx.pid)          # 停掉新 master
mv /etc/nginx/sbin/nginx.bak.20260701 /etc/nginx/sbin/nginx
```

## 兼容性与已知问题

- 镜像使用 `centos:7.6.1810`，与生产 `CentOS Linux release 7.6.1810 (Core)` 完全一致（glibc 2.17 / gcc 4.8.5 / libssl.so.10）；产物在 CentOS 7.9 上同样可运行
- pcre 静态编入二进制；openssl/zlib 默认链接系统库（设置 `--openssl-version` 时 OpenSSL 静态编入）
- 默认编译模块：ssl、http2、stream、realip、stub_status、sub、addition、dav、flv、mp4、gzip_static、gunzip、slice、threads、file-aio；如需更多模块，在 `build-nginx.sh` 的 `COMMON_CONFIGURE` 中追加
- **OpenResty 版本选择**：
  1. 默认 `1.25.3.2` —— 最后一版可直接链接系统 OpenSSL 1.0.2 的稳定版
  2. 新版 `1.31.1.1` + 静态 OpenSSL 3.5.7 —— 需先评估 TLS/FIPS 兼容性
- OpenResty 内置 lua-cjson 使用 C99 语法，构建脚本已自动给生成的 Makefile 追加 `-std=gnu99`（gcc 4.8.5 默认 C90）
- OpenResty 包附带 `luajit/` `lualib/` `site/` 完整运行时；线上原地升级时这些目录已存在于 `/usr/local/openresty/`，只需替换 `sbin/nginx`
- **bash 4.2 陷阱**（CentOS 7）：`set -u` 下避免 `${VAR:-$(cmd)}` 写法与空数组展开，`build-nginx.sh` 已处理

## 冒烟测试（已通过）

在真实 CentOS 7.9 x86_64 服务器上验证：

```
[1] 标准 nginx -V  ->  nginx/1.30.4, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V   ->  openresty/1.25.3.2, gcc 4.8.5, OpenSSL 1.0.2k-fips
[3] 标准 nginx -t  ->  /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t   ->  /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP 响应      ->  nginx-std-ok | nginx-openresty-ok
```

## 贡献指南

欢迎参与贡献！请：

1. Fork 本仓库并创建功能分支。
2. 提交信息清晰、有描述性。
3. 修改 shell 脚本后执行 `bash -n build-nginx.sh` 做语法检查。
4. 提交 Pull Request，说明改动内容与验证情况。

## 开源协议

[MIT](LICENSE) © JackCh3n

---

# English

**Build nginx / OpenResty binaries in a Docker-simulated CentOS 7.6.1810 environment for zero-downtime upgrades.**

## Overview

Production environments often run **CentOS 7.6 servers with different nginx layouts**:

| Server type | `nginx -t` output | Installation |
|---|---|---|
| Type A | `/etc/nginx/conf/nginx.conf` | Standard nginx (`--prefix=/etc/nginx`) |
| Type B | `/usr/local/openresty/nginx/conf/nginx.conf` | OpenResty (`--prefix=/usr/local/openresty`) |

A zero-downtime upgrade (`kill -USR2`) requires the new binary to be compiled with the **same `prefix` / `conf-path`** as the running instance — otherwise the new process cannot read the same config, logs, and pid files. This project builds **per-path binaries** inside a Docker container that exactly mirrors the production toolchain (glibc 2.17 / gcc 4.8.5 / OpenSSL 1.0.2k-fips), so the artifacts are drop-in compatible.

## Features

- 🐳 **Docker-simulated CentOS 7.6.1810** build environment (official `centos:7.6.1810` image + EOL vault repo fix)
- 🧩 **Parameterized builds** — pass `--prefix`, `--conf-path`, versions at build time (CLI args or env vars)
- ☁️ **Dual cloud CI** — GitHub Actions + CNB (cnb.cool) pipelines, no local Docker needed
- 🏷️ **Mainline vs Stable release semantics** — `latest` rolling release on branch push; `vNginx-*` / `vOpenResty-*` git tags for fixed stable releases
- 🔒 **OpenSSL 3.x support** — statically link OpenSSL 3.5.7 (LTS) to build the latest OpenResty 1.31.x on CentOS 7
- 📦 **Self-contained OpenResty packages** — include `luajit/` `lualib/` `site/` runtime directories
- ✅ **Verified by smoke tests** on a real CentOS 7.9 server (`-t` path match + HTTP 200)

## Repository layout

```
.
├── Dockerfile                     # CentOS 7.6.1810 + compile deps (EOL repo fixed)
├── build-nginx.sh                 # Parameterized in-container build script (core)
├── build.sh                       # Local one-shot build entry (if you have Docker)
├── .github/workflows/build.yml    # GitHub Actions pipeline
├── .cnb.yml                       # CNB (cnb.cool) pipeline
├── dist/                          # Build output directory
└── LICENSE                        # MIT
```

## Quick start

### Option 1: Cloud CI (recommended, no local Docker)

If your local/office network cannot reach Docker Hub, use cloud CI — build nodes fetch `centos:7.6.1810` directly.

- **CNB (cnb.cool)**: push to `main`/`master` auto-builds both binaries into the `latest` release.
- **GitHub Actions**: push to `main` auto-builds; the **Run workflow** button lets you input any `prefix` / `conf-path` / version.

> ⚠️ Binaries **must** be compiled inside this repo's Dockerfile (CentOS 7.6 container) — building directly on an Ubuntu runner links glibc 2.35+, which cannot run on CentOS 7.6 (glibc 2.17).

### Option 2: Local Docker build

```bash
# 1. Build the image
docker build -t nginx-builder:centos7.6 .

# 2a. Build standard nginx (Type A)
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.4

# 2b. Build OpenResty (Type B)
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.25.3.2

# 2c. Env-var alternative
docker run --rm -v "$PWD/dist:/opt/dist" \
  -e NGINX_PREFIX=/usr/local/nginx \
  -e NGINX_CONF_PATH=/usr/local/nginx/conf/nginx.conf \
  nginx-builder:centos7.6 --variant standard
```

## Build parameters

| CLI flag | Env var | Default | Description |
|---|---|---|---|
| `--variant` | `NGINX_VARIANT` | `standard` | `standard` \| `openresty` |
| `--prefix` | `NGINX_PREFIX` | `/etc/nginx` | nginx install prefix (standard only) |
| `--conf-path` | `NGINX_CONF_PATH` | `$prefix/conf/nginx.conf` | config file path (standard only) |
| `--nginx-version` | `NGINX_VERSION` | `1.30.4` | nginx version |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.25.3.2` | OpenResty version |
| `--openssl-version` | `OPENSSL_VERSION` | *(empty)* | static-link this OpenSSL source (e.g. `3.5.7`) |
| `--output` | `OUTPUT_DIR` | `/opt/dist` | artifact output dir |
| `--jobs` | `NGINX_JOBS` | `nproc` | parallel compile jobs |

## Release semantics: mainline vs stable

| Trigger | Scene | Builds | Release |
|---|---|---|---|
| push to `main` / `master` | **Mainline** | default pair (nginx + OpenResty) | `latest` (overwritten every push) |
| git tag `vNginx-x.y.z` | **Stable nginx** | that nginx version only | tag-named release (frozen) |
| git tag `vOpenResty-x.y.z` | **Stable OpenResty** | that OpenResty version only | tag-named release (frozen) |
| GitHub manual dispatch | any | per input | `vNginx-{v}` / `vOpenResty-{v}` |

```bash
# Publish a stable nginx 1.30.4
git tag vNginx-1.30.4 && git push --tags

# Publish a stable OpenResty 1.25.3.2
git tag vOpenResty-1.25.3.2 && git push --tags

# Update a stable release (same version, overwrite files)
git tag -f vNginx-1.30.4 && git push --force --tags
```

Stable-release assets can be re-uploaded (GitHub overwrites in place on re-tag).

## OpenSSL 3.x for modern OpenResty

Newer OpenResty (1.27+/1.29+/1.31+) lua modules reference **OpenSSL 1.1+ APIs** (`SSL_SESSION_is_resumable`, `SSL_get_client_random`, ...) that CentOS 7's bundled OpenSSL 1.0.2k lacks — linking fails. **Statically linking a modern OpenSSL fixes it** (verified):

```
✅ OpenResty 1.31.1.1 + OpenSSL 3.5.7 (LTS) compiled successfully in CentOS 7.6 container
```

Trigger via GitHub Actions manual run:

| Input | Value | Note |
|---|---|---|
| `openresty-version` | `1.31.1.1` | modern OpenResty |
| `openssl-version` | `3.5.7` | static-link OpenSSL 3.5 LTS (EOL 2030-04) |

**Caveats before production:**
- OpenSSL 3.x defaults to security level 2: TLS 1.0/1.1 disabled, SHA-1 cert chains rejected, weak DH rejected — legacy intranet clients may fail to connect.
- FIPS: OpenSSL 3.x uses the provider model (differs from `1.0.2k-fips`); evaluate against compliance requirements.
- If 3.5.x fails on CentOS 7, fall back to `3.0.21` (LTS).
- Extra perl modules (`IPC::Cmd`, `Time::Piece`, ...) are required to build OpenSSL 3.x and are already installed in the Dockerfile.

## Zero-downtime upgrade (production reference)

> Example for Type A (standard nginx, `--prefix=/etc/nginx`). Always back up first.

```bash
# 1. Back up the current binary
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. Install the new binary
cp dist/nginx-1.30.4-std/nginx /etc/nginx/sbin/nginx.new

# 3. Validate config with the new binary (path must match this machine)
/etc/nginx/sbin/nginx.new -t

# 4. Rolling upgrade (USR2 spawns new master -> WINCH quits old workers -> QUIT old master)
kill -USR2 $(cat /etc/nginx/logs/nginx.pid)
sleep 2
kill -WINCH $(cat /etc/nginx/logs/nginx.pid.oldbin)
sleep 2
kill -QUIT $(cat /etc/nginx/logs/nginx.pid.oldbin)

# 5. Rollback if anything goes wrong
kill -HUP $(cat /etc/nginx/logs/nginx.pid.oldbin)   # old master restarts workers
kill -QUIT $(cat /etc/nginx/logs/nginx.pid)          # stop the new master
mv /etc/nginx/sbin/nginx.bak.20260701 /etc/nginx/sbin/nginx
```

## Compatibility & known issues

- Image = `centos:7.6.1810`, identical to production `CentOS Linux release 7.6.1810 (Core)` (glibc 2.17 / gcc 4.8.5 / libssl.so.10); artifacts also run on CentOS 7.9.
- pcre is statically linked; openssl/zlib use system libs (or a statically-linked OpenSSL when `--openssl-version` is set).
- Default modules: ssl, http2, stream, realip, stub_status, sub, addition, dav, flv, mp4, gzip_static, gunzip, slice, threads, file-aio. Append to `COMMON_CONFIGURE` in `build-nginx.sh` for more.
- **OpenResty version choice**:
  1. Default `1.25.3.2` — last stable release linking system OpenSSL 1.0.2 directly.
  2. Modern `1.31.1.1` + static OpenSSL 3.5.7 — evaluate TLS/FIPS compatibility first.
- OpenResty's lua-cjson needs C99; the build script patches generated Makefiles with `-std=gnu99` (gcc 4.8.5 defaults to C90).
- OpenResty packages ship `luajit/` `lualib/` `site/` so the tarball is a complete runtime; for in-place upgrades these already exist under `/usr/local/openresty/` — only replace `sbin/nginx`.
- **bash 4.2 quirks** (CentOS 7): avoid `"${VAR:-$(cmd)}"` and empty-array expansion under `set -u`; handled in `build-nginx.sh`.

## Smoke tests (verified)

Tested on a real CentOS 7.9 x86_64 server:

```
[1] standard nginx -V  ->  nginx/1.30.4, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V       ->  openresty/1.25.3.2, gcc 4.8.5, OpenSSL 1.0.2k-fips
[3] standard nginx -t  ->  /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t       ->  /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP response      ->  nginx-std-ok | nginx-openresty-ok
```

## Contributing

Contributions are welcome! Please:

1. Fork the repo and create a feature branch.
2. Keep commits in a clear, descriptive style.
3. Run `bash -n build-nginx.sh` to syntax-check shell changes.
4. Open a pull request describing the change and any verification done.

## License

[MIT](LICENSE) © JackCh3n
