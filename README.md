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

- 🐳 **Docker 模拟 CentOS 7** 构建环境（`centos:7.6.1810` + EOL 后 vault 源修复）
- 🧬 **多架构支持** —— 同时构建 **amd64（x86_64）** 与 **arm64（aarch64）** 二进制，适配 x86 与 ARM（鲲鹏/飞腾）服务器
- ⚡ **离线一键安装/更新** —— `install.sh` 自动识别目录内的包、双重校验架构、比对版本、备份并平滑升级，**全程不联网**
- 📦 **离线包等价完整安装** —— 内含二进制 + `conf/`（mime.types、fastcgi_params 等）+ `html/` 静态页；安装时自动初始化配置、全局命令与 systemd 服务，解压即装即用
- 🧩 **参数化构建** —— 构建时传入 `--prefix`、`--conf-path`、版本号（命令行参数或环境变量均可）
- ☁️ **双云端 CI** —— GitHub Actions + CNB (cnb.cool) 流水线，均使用**原生 ARM 节点**，无需本地 Docker
- 🏷️ **主线 / 稳定版发布语义** —— 分支推送发布 `latest` 滚动版本；打 `vNginx-*` / `vOpenResty-*` git tag 发布固化稳定版
- 🔒 **支持 OpenSSL 3.x** —— 静态编入 OpenSSL 3.5.10（LTS），可在 CentOS 7 上编译最新 OpenResty 1.31.9.1
- 📦 **OpenResty 完整运行包** —— 附带 `luajit/` `lualib/` `site/` 运行时目录，解压即完整环境
- ✅ **已在真实 CentOS 7.9 服务器冒烟验证**（`-t` 路径匹配 + HTTP 200）

## 目录结构

```
.
├── Dockerfile                     # CentOS 7 编译环境（多架构：--build-arg BASE_IMAGE 切换）
├── build-nginx.sh                 # 容器内参数化构建脚本（核心，架构无关）
├── build.sh                       # 宿主机一键构建入口（本地有 Docker 时）
├── install.sh                     # 离线一键安装（更新）脚本：识别包 → 校验 → 平滑升级
├── .github/workflows/build.yml    # GitHub Actions 流水线（amd64 + arm64 matrix）
├── .cnb.yml                       # CNB (cnb.cool) 流水线（amd64 + arm64 并发）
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
  --nginx-version 1.30.9

# 2b. 构建 OpenResty（类型 B）
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.31.9.1 \
  --openssl-version 3.5.10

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
| `--nginx-version` | `NGINX_VERSION` | `1.30.9` | nginx 版本号 |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.31.9.1` | OpenResty 版本号 |
| `--openssl-version` | `OPENSSL_VERSION` | `3.5.10`（OpenResty 默认；standard 留空=系统） | 静态编入该 OpenSSL 源码；`system`=使用系统 OpenSSL 1.0.2（仅旧版 OpenResty） |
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
# 发布稳定版 nginx 1.30.9
git tag vNginx-1.30.9 && git push --tags

# 发布稳定版 OpenResty 1.31.9.1
git tag vOpenResty-1.31.9.1 && git push --tags

# 更新稳定版（同版本重打 tag，覆盖文件）
git tag -f vNginx-1.30.9 && git push --force --tags
```

**CNB 平台更新规则**：CNB 侧采用**容器内 curl 幂等创建** Release（已存在则跳过创建，仅更新附件），
同一 tag 重复推送可安全重跑，无需先删除旧 Release。GitHub 侧同样支持同 tag 重跑覆盖附件。

## 多架构构建（amd64 / arm64）

同时产出 **x86_64（amd64）** 与 **aarch64（arm64）** 两套二进制，用于 x86 与 ARM 服务器（鲲鹏 / 飞腾等国产化平台）的平滑升级。

### 编译环境与构建节点

| 架构 | 编译基础镜像 | CNB 构建节点 | GitHub runner |
|---|---|---|---|
| amd64 | `centos:7.6.1810` | 默认（`cnb:arch:amd64`） | `ubuntu-latest` |
| arm64 | `centos:7.9.2009` | `cnb:arch:arm64:v8` | `ubuntu-24.04-arm` |

> **为何 ARM 用 7.9.2009**：官方 CentOS 7 **没有 7.6.1810 的 arm64 镜像**（`centos:7.6.1810` 只有 amd64/ppc64le），
> arm64 变体只到 `7.9.2009`。CentOS 7.9 与 7.6 同属 CentOS 7 系（glibc 2.17 / gcc 4.8.5 / libssl.so.10），
> **ABI 完全兼容**，因此在 7.9 aarch64 上编译的二进制可直接在 CentOS 7.6 aarch64 运行。
> 实测两架构的 gcc 版本一致（`gcc 4.8.5-44.el7`）。

> 两个 CI 平台均使用**原生 ARM 构建节点**（非 QEMU 模拟），编译速度与 x86 相当。

### 产物命名规则

| 架构 | 标准 nginx | OpenResty |
|---|---|---|
| amd64 | `nginx-1.30.9-std.tar.gz` | `openresty-1.31.9.1.tar.gz` |
| arm64 | `nginx-1.30.9-std-arm64.tar.gz` | `openresty-1.31.9.1-arm64.tar.gz` |

- amd64 产物名**不带后缀**（向后兼容既有部署脚本）
- tar 包**内部目录名不含架构后缀**（如 `nginx-1.30.9-std/`），便于沿用同一套部署命令
- 包内新增 `ARCH.txt`，内容为 `x86_64` 或 `aarch64`，部署前可核对架构

### 部署前核对架构

```bash
tar xzf nginx-1.30.9-std-arm64.tar.gz
cat nginx-1.30.9-std/ARCH.txt     # 期望 aarch64
file nginx-1.30.9-std/nginx       # 期望包含 "ARM aarch64"
uname -m                          # 目标服务器架构，需与 ARCH.txt 一致
```

### 本地构建 ARM 版本

```bash
# 需在 arm64 机器（或已启用 QEMU 的构建环境）上执行
docker build --build-arg BASE_IMAGE=centos:7.9.2009 -t nginx-builder:arm64 .
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:arm64 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.9
```

## OpenSSL 高版本方案（构建新版 OpenResty）

新版 OpenResty（1.27+/1.29+/1.31+）的 lua 模块引用了 **OpenSSL 1.1+ 新函数**（`SSL_SESSION_is_resumable`、`SSL_get_client_random` 等），而 CentOS 7 系统自带 OpenSSL 1.0.2k 没有这些函数，链接会失败。**静态编入高版本 OpenSSL 即可解决**（已实测验证）：

```
✅ OpenResty 1.31.9.1 + OpenSSL 3.5.10 (LTS)  在 CentOS 7.6 容器编译成功
```

**用法（GitHub Actions 手动触发时输入）：**

| 输入 | 值 | 说明 |
|---|---|---|
| `openresty-version` | `1.31.9.1` | 新版 OpenResty |
| `openssl-version` | `3.5.10` | 静态编入 OpenSSL 3.5 LTS（EOL 2030-04） |

**上线前注意事项：**
- OpenSSL 3.x 默认 security level 2：禁 TLS1.0/1.1、禁 SHA1 证书链、禁弱 DH——**内网若有老旧终端可能连不上**，需评估客户端兼容性
- FIPS/等保：OpenSSL 3.x 采用 provider 模式 FIPS（与 `1.0.2k-fips` 不同），需按合规要求评估
- 若 3.5.x 在 CentOS 7 上编译失败，可退回 `3.0.22`（LTS）
- OpenSSL 3.x 编译需要额外 perl 模块（`IPC::Cmd`、`Time::Piece` 等），Dockerfile 已内置

## 离线一键安装（更新）

Release 附件中的 **`install.sh`** 是离线一键安装/更新脚本：把脚本与二进制包放在**同一目录**，执行即可自动完成架构校验、版本比对、备份与平滑升级，**全程不联网**。

### 使用步骤

```bash
# 1. 联网机器下载 Release 附件（按目标服务器架构选择）
#    nginx-1.30.9-std.tar.gz        / nginx-1.30.9-std-arm64.tar.gz
#    openresty-1.31.9.1.tar.gz      / openresty-1.31.9.1-arm64.tar.gz
#    install.sh
# 2. 拷到目标服务器同一目录（U盘/内网传输均可）
scp install.sh nginx-1.30.9-std-arm64.tar.gz root@server:/root/pkgs/

# 3. 先预览（不写任何文件，也不需要 root）
cd /root/pkgs && bash install.sh -l     # 列出识别到的包与架构匹配情况
cd /root/pkgs && bash install.sh -n     # 预演安装计划

# 4. 执行（-y 跳过确认）
sudo bash install.sh -y
```

### 脚本自动完成的事

| 步骤 | 说明 |
|---|---|
| 扫描识别 | 扫描当前目录 `*.tar.gz`，解析出**类型 / 版本 / 架构** |
| 架构校验 | 文件名后缀 **+ 包内 `ARCH.txt`** 双重比对，不匹配直接拒绝（防止 x86 包装到 ARM 机器） |
| 依赖预检 | 替换前用 `ldd` 检查动态库，缺库（如麒麟缺 `libssl.so.10`）直接拦截并给出修复建议，**不触碰现网文件** |
| 定位路径 | 从包内 `nginx-V.txt` 解析 `--prefix/--sbin-path/--pid-path`，**与包的编译配置完全一致** |
| 版本判断 | 与已安装版本比较：新版才更新，同版本/降级默认跳过 |
| 备份 | 旧二进制备份为 `nginx.bak.<时间戳>` |
| 配置校验 | 替换后执行 `nginx -t`，失败自动回滚二进制 |
| 平滑升级 | `USR2 → WINCH → QUIT` 热升级，不中断现有连接 |
| **系统初始化** | 首次安装自动补齐 `conf/`（mime.types、fastcgi_params 等）、`html/` 静态页、全局命令软链接、systemd 服务（幂等，已存在绝不覆盖） |

> **离线包内容 = 二进制 + `conf/` + `html/`**，等价于 `make install` 的完整结果——解压安装后即可直接启动，无需再手工补文件。

### 常用参数

| 参数 | 说明 |
|---|---|
| `-l, --list` | 只列出当前目录可用包（免 root） |
| `-n, --dry-run` | 预演，不执行任何写操作（免 root） |
| `-y, --yes` | 跳过确认 |
| `-f, --file <包名>` | 只处理指定包 |
| `-t, --type nginx\|openresty` | 只处理指定类型 |
| `-p, --prefix <路径>` | 覆盖包内 prefix |
| `--force` | 允许同版本重装 / 降级 |
| `--no-restart` | 只替换二进制，不触发平滑升级 |
| `--init` | **只做系统初始化**（配置目录 / 全局命令 / systemd 服务），不改动二进制 |
| `--no-setup` | 只替换二进制，跳过系统初始化 |

### 版本判定规则

| 已安装 | 包内版本 | 行为 |
|---|---|---|
| 无 | 任意 | **安装** |
| 1.30.8 | 1.30.9 | **更新**（平滑升级） |
| 1.30.9 | 1.30.9 | 跳过（加 `--force` 可重装） |
| 1.31.11 | 1.30.9 | 跳过（加 `--force` 可降级） |

> - OpenResty 首次安装会一并补齐 `luajit/ lualib/ site/` 运行时目录；已存在则保留不动（升级只替换 `sbin/nginx`）。
> - 执行安装/更新需要 root（仅 `-l` / `-n` 只读模式可免 root）。
> - 回滚：脚本输出中会给出备份路径，覆盖回原二进制后 `nginx -t && kill -HUP <pid>` 即可。

## 平滑升级流程（手动操作参考）

> 推荐优先使用上面的 `install.sh` 自动完成；以下为需要手工介入时的参考步骤。
> 以类型 A（标准 nginx，`--prefix=/etc/nginx`）为例，替换前务必先备份。

```bash
# 1. 备份原二进制
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. 放入新二进制
cp dist/nginx-1.30.9-std/nginx /etc/nginx/sbin/nginx.new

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

- 镜像使用 `centos:7.6.1810`（amd64）/ `centos:7.9.2009`（arm64），与生产 `CentOS Linux release 7.6.1810 (Core)` 同系（glibc 2.17 / gcc 4.8.5 / libssl.so.10）；两个小版本的产物可互相兼容运行
- pcre 静态编入二进制；standard 默认链接系统 openssl/zlib；OpenResty 默认静态编入 OpenSSL 3.5.10（也可用 `--openssl-version` 指定其他版本或 `system`）
- 默认编译模块：ssl、http2、stream、realip、stub_status、sub、addition、dav、flv、mp4、gzip_static、gunzip、slice、threads、file-aio；如需更多模块，在 `build-nginx.sh` 的 `COMMON_CONFIGURE` 中追加
- **OpenResty 最新版（1.31.9.1）能否用在 CentOS 7** —— 可以，但**必须静态编入 OpenSSL 1.1+/3.x**：
  - **结论**：OpenResty **1.31.9.1 可在 CentOS 7（x86_64 与 aarch64）上编译运行**，本项目已实测产出并发布 Release
  - **根因**：OpenResty 1.29+ 起 `lua-nginx-module` 引用了 OpenSSL 1.1+ 才提供的新 API
    （`SSL_SESSION_is_resumable`、`SSL_get_client_random`、`SSL_get_server_random` 等），
    而 CentOS 7 系统自带 OpenSSL **1.0.2k** 不含这些符号，直接链接会报 `undefined reference` 而失败
  - **官方包现状**：OpenResty 官方提供 CentOS/RHEL 预编译包，但 CentOS 7 已于 2024-06-30 EOL，
    官方对新版 OpenResty 的 el7 预编译包支持有限；**源码编译 + 静态 OpenSSL 是自控且可靠的路径**
  - **正确用法**：`--openresty-version 1.31.9.1 --openssl-version 3.5.10`（静态编入 OpenSSL 3.5 LTS；未指定 `--openssl-version` 时脚本也会默认使用 3.5.10）
- **OpenResty 版本选择建议**：
  1. 旧环境兼容：`1.25.3.2` + `--openssl-version system` —— 最后一批可直接链接系统 OpenSSL 1.0.2 的版本，仅建议遗留系统使用
  2. 当前默认：`1.31.9.1` + 静态 OpenSSL 3.5.10 —— 新功能与安全修复优先，上线前需评估 TLS/FIPS 与老旧客户端兼容性
- OpenResty 内置 lua-cjson 使用 C99 语法，构建脚本已自动给生成的 Makefile 追加 `-std=gnu99`（gcc 4.8.5 默认 C90）
- OpenResty 包附带 `luajit/` `lualib/` `site/` 完整运行时；线上原地升级时这些目录已存在于 `/usr/local/openresty/`，只需替换 `sbin/nginx`
- **bash 4.2 陷阱**（CentOS 7）：`set -u` 下避免 `${VAR:-$(cmd)}` 写法与空数组展开，`build-nginx.sh` 已处理

## 冒烟测试（已通过）

在真实 CentOS 7.9 x86_64 服务器上验证：

```
[1] 标准 nginx -V  ->  nginx/1.30.9, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V   ->  openresty/1.31.9.1, gcc 4.8.5, OpenSSL 3.5.10
[3] 标准 nginx -t  ->  /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t   ->  /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP 响应      ->  nginx-std-ok | nginx-openresty-ok
```

arm64 产物在 ARM 服务器上执行同样的检查；部署前先用 `ARCH.txt` 或 `file` 核对架构
（CI 流水线内的 `list-and-check` 阶段已自动对每个架构执行 `-V` 校验）。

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

- 🐳 **Docker-simulated CentOS 7** build environment (`centos:7.6.1810` + EOL vault repo fix)
- 🧬 **Multi-arch support** — builds both **amd64 (x86_64)** and **arm64 (aarch64)** binaries for x86 and ARM (Kunpeng / Phytium) servers
- ⚡ **Offline one-command install/update** — `install.sh` auto-detects packages in the current folder, double-checks the architecture, compares versions, backs up and hot-upgrades — **no network required**
- 📦 **Packages equal a full install** — binary + `conf/` (mime.types, fastcgi_params, ...) + `html/`; installing also auto-initializes config, global command and systemd service
- 🧩 **Parameterized builds** — pass `--prefix`, `--conf-path`, versions at build time (CLI args or env vars)
- ☁️ **Dual cloud CI** — GitHub Actions + CNB (cnb.cool) pipelines, both on **native ARM runners**, no local Docker needed
- 🏷️ **Mainline vs Stable release semantics** — `latest` rolling release on branch push; `vNginx-*` / `vOpenResty-*` git tags for fixed stable releases
- 🔒 **OpenSSL 3.x support** — statically link OpenSSL 3.5.10 (LTS) to build the latest OpenResty 1.31.9.1 on CentOS 7
- 📦 **Self-contained OpenResty packages** — include `luajit/` `lualib/` `site/` runtime directories
- ✅ **Verified by smoke tests** on a real CentOS 7.9 server (`-t` path match + HTTP 200)

## Repository layout

```
.
├── Dockerfile                     # CentOS 7 build env (multi-arch via --build-arg BASE_IMAGE)
├── build-nginx.sh                 # Parameterized in-container build script (core, arch-agnostic)
├── build.sh                       # Local one-shot build entry (if you have Docker)
├── install.sh                     # Offline one-command install/update: detect → verify → hot upgrade
├── .github/workflows/build.yml    # GitHub Actions pipeline (amd64 + arm64 matrix)
├── .cnb.yml                       # CNB (cnb.cool) pipeline (amd64 + arm64 concurrent)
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
  --nginx-version 1.30.9

# 2b. Build OpenResty (Type B)
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.31.9.1 \
  --openssl-version 3.5.10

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
| `--nginx-version` | `NGINX_VERSION` | `1.30.9` | nginx version |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.31.9.1` | OpenResty version |
| `--openssl-version` | `OPENSSL_VERSION` | `3.5.10` (OpenResty default; empty=system for standard) | static-link this OpenSSL source; `system`=use system OpenSSL 1.0.2 (legacy OpenResty only) |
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
# Publish a stable nginx 1.30.9
git tag vNginx-1.30.9 && git push --tags

# Publish a stable OpenResty 1.31.9.1
git tag vOpenResty-1.31.9.1 && git push --tags

# Update a stable release (same version, overwrite files)
git tag -f vNginx-1.30.9 && git push --force --tags
```

Stable-release assets can be re-uploaded on re-tag (both GitHub and CNB use idempotent publish: existing release is reused and assets are overwritten).

## Multi-arch builds (amd64 / arm64)

Produces **x86_64 (amd64)** and **aarch64 (arm64)** binaries in one run, for zero-downtime upgrades on both x86 and ARM servers (Kunpeng / Phytium, common in domestic-infrastructure environments).

### Build environment & runners

| Arch | Base image | CNB node | GitHub runner |
|---|---|---|---|
| amd64 | `centos:7.6.1810` | default (`cnb:arch:amd64`) | `ubuntu-latest` |
| arm64 | `centos:7.9.2009` | `cnb:arch:arm64:v8` | `ubuntu-24.04-arm` |

> **Why 7.9.2009 for ARM**: there is **no arm64 image for `centos:7.6.1810`** (that tag only ships amd64/ppc64le); the arm64 variant of CentOS 7 only goes up to `7.9.2009`. Both are CentOS 7 (glibc 2.17 / gcc 4.8.5 / libssl.so.10), so they are **ABI-compatible** — binaries built on 7.9 aarch64 run directly on CentOS 7.6 aarch64. The compiler version is identical on both (`gcc 4.8.5-44.el7`).

> Both CI platforms use **native ARM runners** (no QEMU emulation), so ARM builds are as fast as x86.

### Asset naming

| Arch | Standard nginx | OpenResty |
|---|---|---|
| amd64 | `nginx-1.30.9-std.tar.gz` | `openresty-1.31.9.1.tar.gz` |
| arm64 | `nginx-1.30.9-std-arm64.tar.gz` | `openresty-1.31.9.1-arm64.tar.gz` |

- amd64 assets keep their original names (backward compatible with existing deploy scripts)
- The **directory inside the tarball has no arch suffix** (e.g. `nginx-1.30.9-std/`), so the same deploy commands apply
- Each package contains `ARCH.txt` (`x86_64` or `aarch64`) for pre-deploy verification

### Verify architecture before deploying

```bash
tar xzf nginx-1.30.9-std-arm64.tar.gz
cat nginx-1.30.9-std/ARCH.txt     # expect aarch64
file nginx-1.30.9-std/nginx       # expect "ARM aarch64"
uname -m                          # target server arch must match ARCH.txt
```

### Build the ARM variant locally

```bash
# Requires an arm64 machine (or a QEMU-enabled build environment)
docker build --build-arg BASE_IMAGE=centos:7.9.2009 -t nginx-builder:arm64 .
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:arm64 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.9
```

## OpenSSL 3.x for modern OpenResty

Newer OpenResty (1.27+/1.29+/1.31+) lua modules reference **OpenSSL 1.1+ APIs** (`SSL_SESSION_is_resumable`, `SSL_get_client_random`, ...) that CentOS 7's bundled OpenSSL 1.0.2k lacks — linking fails. **Statically linking a modern OpenSSL fixes it** (verified):

```
✅ OpenResty 1.31.9.1 + OpenSSL 3.5.10 (LTS) compiled successfully in CentOS 7.6 container
```

Trigger via GitHub Actions manual run:

| Input | Value | Note |
|---|---|---|
| `openresty-version` | `1.31.9.1` | modern OpenResty |
| `openssl-version` | `3.5.10` | static-link OpenSSL 3.5 LTS (EOL 2030-04) |

**Caveats before production:**
- OpenSSL 3.x defaults to security level 2: TLS 1.0/1.1 disabled, SHA-1 cert chains rejected, weak DH rejected — legacy intranet clients may fail to connect.
- FIPS: OpenSSL 3.x uses the provider model (differs from `1.0.2k-fips`); evaluate against compliance requirements.
- If 3.5.x fails on CentOS 7, fall back to `3.0.22` (LTS).
- Extra perl modules (`IPC::Cmd`, `Time::Piece`, ...) are required to build OpenSSL 3.x and are already installed in the Dockerfile.

## Offline one-command install (update)

The **`install.sh`** asset shipped with every Release is an offline installer/updater: put the script and the binary packages in the **same directory** and run it — it handles arch verification, version comparison, backup and hot upgrade, **entirely offline**.

### Usage

```bash
# 1. On a networked machine, download the Release assets matching your server arch:
#    nginx-1.30.9-std.tar.gz / nginx-1.30.9-std-arm64.tar.gz
#    openresty-1.31.9.1.tar.gz / openresty-1.31.9.1-arm64.tar.gz
#    install.sh
# 2. Copy them to the target server (USB drive / internal network):
scp install.sh nginx-1.30.9-std-arm64.tar.gz root@server:/root/pkgs/

# 3. Preview (writes nothing, no root needed):
cd /root/pkgs && bash install.sh -l     # list detected packages
cd /root/pkgs && bash install.sh -n     # dry-run the plan

# 4. Execute:
sudo bash install.sh -y
```

### What the script does

| Step | Description |
|---|---|
| Detect | Scans `*.tar.gz` in the current directory; parses type / version / arch |
| Arch check | Double verification: filename suffix **and** `ARCH.txt` inside the package |
| Dependency pre-check | Runs `ldd` before swapping; missing libs (e.g. `libssl.so.10` on Kylin) abort with fix hints — **no live files touched** |
| Locate paths | Reads `--prefix/--sbin-path/--pid-path` from the packaged `nginx-V.txt` — exactly the build config |
| Version decision | Newer → update; same/older → skip unless `--force` |
| Backup | Old binary saved as `nginx.bak.<timestamp>` |
| Verify | Runs `nginx -t` after swap; auto-rolls back on failure |
| Hot upgrade | `USR2 → WINCH → QUIT`, zero dropped connections |
| **System init** | First install auto-deploys `conf/` (mime.types, fastcgi_params...), `html/`, global command symlink and systemd service (idempotent — never overwrites existing files) |

> **Package contents = binary + `conf/` + `html/`**, equivalent to a full `make install` — start it right after install, no manual file hunting.

### Options

| Option | Description |
|---|---|
| `-l, --list` | List detected packages (no root) |
| `-n, --dry-run` | Preview only (no root, writes nothing) |
| `-y, --yes` | Skip confirmation |
| `-f, --file <name>` | Handle a specific package only |
| `-t, --type nginx\|openresty` | Handle one type only |
| `-p, --prefix <path>` | Override the packaged prefix |
| `--force` | Allow reinstall / downgrade |
| `--no-restart` | Swap the binary only, skip hot upgrade |
| `--init` | **System initialization only** (conf dir / global command / systemd service), no binary change |
| `--no-setup` | Swap binary only, skip system initialization |

> On first install, OpenResty also seeds `luajit/ lualib/ site/`; if they already exist they are left untouched (upgrade only replaces `sbin/nginx`).
> Running install/update requires root (`-l` / `-n` read-only modes do not).

## Zero-downtime upgrade (production reference)

> Example for Type A (standard nginx, `--prefix=/etc/nginx`). Always back up first.

```bash
# 1. Back up the current binary
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. Install the new binary
cp dist/nginx-1.30.9-std/nginx /etc/nginx/sbin/nginx.new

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

- Build images: `centos:7.6.1810` (amd64) / `centos:7.9.2009` (arm64) — both CentOS 7 family (glibc 2.17 / gcc 4.8.5 / libssl.so.10); artifacts from either minor release run on both.
- pcre is statically linked; standard uses system openssl/zlib by default; OpenResty statically links OpenSSL 3.5.10 by default (override with `--openssl-version`, or use `system` for legacy OpenResty).
- Default modules: ssl, http2, stream, realip, stub_status, sub, addition, dav, flv, mp4, gzip_static, gunzip, slice, threads, file-aio. Append to `COMMON_CONFIGURE` in `build-nginx.sh` for more.
- **Can OpenResty 1.31.9.1 run on CentOS 7?** — Yes, but it **must** statically link OpenSSL 1.1+/3.x:
  - **Conclusion**: OpenResty **1.31.9.1 builds and runs on CentOS 7** (both x86_64 and aarch64) — verified in this project.
  - **Root cause**: since OpenResty 1.29, `lua-nginx-module` references OpenSSL 1.1+ APIs (`SSL_SESSION_is_resumable`, `SSL_get_client_random`, `SSL_get_server_random`, ...) that CentOS 7's bundled OpenSSL **1.0.2k** does not provide — linking fails with `undefined reference`.
  - **Official packages**: OpenResty ships prebuilt CentOS/RHEL packages, but CentOS 7 reached EOL on 2024-06-30 and official el7 support for new releases is limited; **building from source with a static OpenSSL is the reliable, self-controlled path**.
  - **Correct invocation**: `--openresty-version 1.31.9.1 --openssl-version 3.5.10` (the script also defaults to 3.5.10 when `--openssl-version` is omitted).
- **OpenResty version guidance**:
  1. Legacy compatibility: `1.25.3.2` + `--openssl-version system` — last release that links system OpenSSL 1.0.2 directly; for legacy systems only.
  2. Current default: `1.31.9.1` + static OpenSSL 3.5.10 — newest features and security fixes; evaluate TLS/FIPS and legacy-client compatibility before upgrading.
- OpenResty's lua-cjson needs C99; the build script patches generated Makefiles with `-std=gnu99` (gcc 4.8.5 defaults to C90).
- OpenResty packages ship `luajit/` `lualib/` `site/` so the tarball is a complete runtime; for in-place upgrades these already exist under `/usr/local/openresty/` — only replace `sbin/nginx`.
- **bash 4.2 quirks** (CentOS 7): avoid `"${VAR:-$(cmd)}"` and empty-array expansion under `set -u`; handled in `build-nginx.sh`.

## Smoke tests (verified)

Tested on a real CentOS 7.9 x86_64 server:

```
[1] standard nginx -V  ->  nginx/1.30.9, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V       ->  openresty/1.31.9.1, gcc 4.8.5, OpenSSL 3.5.10
[3] standard nginx -t  ->  /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t       ->  /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP response      ->  nginx-std-ok | nginx-openresty-ok
```

For arm64 artifacts, run the same checks on an ARM server; verify the arch first via `ARCH.txt` or `file`.

## Contributing

Contributions are welcome! Please:

1. Fork the repo and create a feature branch.
2. Keep commits in a clear, descriptive style.
3. Run `bash -n build-nginx.sh` to syntax-check shell changes.
4. Open a pull request describing the change and any verification done.

## License

[MIT](LICENSE) © JackCh3n
