# nginx-docker-build

在 **Docker 模拟的 CentOS 7.6.1810 (x86_64)** 环境下编译 nginx / OpenResty 二进制，用于生产服务器平滑升级（`kill -USR2` 热升级）。

## 背景与问题

生产环境存在多台 CentOS 7.6 服务器，nginx 安装路径不统一：

| 服务器类型 | nginx -t 输出 | 安装方式 |
|---|---|---|
| 类型 A | `/etc/nginx/conf/nginx.conf` | 标准 nginx（`--prefix=/etc/nginx`） |
| 类型 B | `/usr/local/openresty/nginx/conf/nginx.conf` | OpenResty（`--prefix=/usr/local/openresty`） |

平滑升级要求**新二进制编译时的 prefix / conf-path 与线上运行实例一致**，否则新进程无法读取同一配置文件、日志和 pid 路径。因此不同路径的服务器需要**各自对应的二进制**——本项目通过 Docker 模拟生产环境按需构建。

## 目录结构

```
nginx-docker-build/
├── Dockerfile          # 基于 centos:7.6.1810，修复 EOL yum 源，安装编译依赖
├── build-nginx.sh      # 容器内参数化构建脚本（核心）
├── build.sh            # 宿主机一键构建入口（本地有 Docker 时）
├── .cnb.yml            # CNB (cnb.cool) 云原生构建流水线（推荐）
├── .github/workflows/build.yml   # GitHub Actions 构建流水线
└── dist/               # 构建产物输出目录
```

## 快速开始

### 方式一：云端 CI 构建（推荐，无需本地 Docker）

本地/内网网络拉取 Docker Hub 镜像受限时，直接用云端 CI 构建，构建节点网络可正常拉取 `centos:7.6.1810`。

**CNB (cnb.cool) 平台**：将本仓库推送到 cnb.cool 后，推送到 `main` 分支自动触发 `.cnb.yml` 流水线，
构建两套二进制并生成 Release（可在 Release 页面下载 `dist/*`）。

**GitHub Actions**：推送到 GitHub 仓库后自动触发；也可在 Actions 页面手动运行，
**输入不同的 prefix / conf-path 参数**即可构建任意配置路径的二进制（对应平滑升级路径一致的要求）。

> 注意：必须在本仓库 Dockerfile（CentOS 7.6 容器）内编译，产物 glibc 2.17 兼容；
> 直接在 ubuntu runner 上编译的产物无法在 CentOS 7.6 运行。

### 方式二：本地 Docker 构建

```bash
docker build -t nginx-builder:centos7.6 .
```

### 2. 构建标准 nginx（prefix=/etc/nginx，对应类型 A）

```bash
# 直接在 docker run 时输入配置路径
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.4
```

### 3. 构建 OpenResty（prefix=/usr/local/openresty，对应类型 B）

```bash
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.25.3.2
```

### 4. 也支持环境变量传参

```bash
docker run --rm -v "$PWD/dist:/opt/dist" \
  -e NGINX_PREFIX=/usr/local/nginx \
  -e NGINX_CONF_PATH=/usr/local/nginx/conf/nginx.conf \
  nginx-builder:centos7.6 --variant standard
```

## 参数说明

| 参数 | 环境变量 | 默认值 | 说明 |
|---|---|---|---|
| `--variant` | `NGINX_VARIANT` | `standard` | `standard` / `openresty` |
| `--prefix` | `NGINX_PREFIX` | `/etc/nginx` | nginx 安装前缀（仅 standard） |
| `--conf-path` | `NGINX_CONF_PATH` | `$prefix/conf/nginx.conf` | 配置文件路径（仅 standard） |
| `--nginx-version` | `NGINX_VERSION` | `1.30.4` | nginx 版本号 |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.25.3.2` | OpenResty 版本号 |
| `--output` | `OUTPUT_DIR` | `/opt/dist` | 产物输出目录 |
| `--jobs` | `NGINX_JOBS` | `nproc` | 编译并行数 |

## 版本语义：主线 vs 稳定版

采用标准 Git 语义：

| 触发方式 | 场景 | 构建内容 | Release |
|---|---|---|---|
| push 到 main / master | **主线版本** | 默认版本两套（nginx 1.30.4 + OpenResty 1.25.3.2） | `latest`（每次覆盖更新，始终最新主线产物） |
| 打 git tag `vNginx-x.y.z` | **稳定版 nginx** | 仅该版本 nginx | tag 同名 Release（固化） |
| 打 git tag `vOpenResty-x.y.z` | **稳定版 OpenResty** | 仅该版本 OpenResty | tag 同名 Release（固化） |
| GitHub 手动触发 | 任意版本 | 按输入版本构建 | `vNginx-{v}` / `vOpenResty-{v}` |

**使用方式**：
- 日常主线产物：直接看 Release `latest`（或 Actions Artifact）
- 发布稳定版 nginx 1.30.4：`git tag vNginx-1.30.4 && git push --tags` → 自动构建并发布
- 发布稳定版 OpenResty 1.25.3.2：`git tag vOpenResty-1.25.3.2 && git push --tags`
- 稳定版 Release 附件在 GitHub 侧可重复更新（同 tag 重跑覆盖文件）；CNB 侧同 tag 已存在时跳过重建

## 构建产物

两个平台的 Release 附件均提供 tar.gz 包（GitHub: Actions 页面手动运行或 push main 触发；CNB: push 任意分支触发）：

```
dist/
├── nginx-1.30.4-std.tar.gz     # 标准 nginx（prefix=/etc/nginx）
│   ├── nginx                   # 可直接替换线上 nginx 的二进制
│   ├── nginx-V.txt             # ./configure 完整参数记录
│   └── ngx_auto_config.h
└── openresty-1.25.3.2.tar.gz   # OpenResty（prefix=/usr/local/openresty）
    ├── nginx
    └── nginx-V.txt
```

## 平滑升级流程（线上操作参考）

> 以类型 A（标准 nginx，prefix=/etc/nginx）为例，替换二进制前先备份。

```bash
# 1. 备份原二进制
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. 替换为新编译的二进制
cp dist/nginx-1.30.4-std/nginx /etc/nginx/sbin/nginx.new

# 3. 校验新二进制配置（必须与本机路径一致）
/etc/nginx/sbin/nginx.new -t

# 4. 平滑升级（USR2 启动新进程 -> WINCH 平滑退出旧 worker -> QUIT 退出旧 master）
kill -USR2 $(cat /etc/nginx/logs/nginx.pid)
sleep 2
kill -WINCH $(cat /etc/nginx/logs/nginx.pid.oldbin)
sleep 2
kill -QUIT $(cat /etc/nginx/logs/nginx.pid.oldbin)

# 5. 回滚：若异常，用旧二进制恢复
kill -HUP $(cat /etc/nginx/logs/nginx.pid.oldbin)  # 旧进程重启新 worker
kill -QUIT $(cat /etc/nginx/logs/nginx.pid)        # 停掉新进程
mv /etc/nginx/sbin/nginx.bak.20260701 /etc/nginx/sbin/nginx
```

## 兼容性说明

- 镜像使用 `centos:7.6.1810`，与生产 `CentOS Linux release 7.6.1810 (Core)` 完全一致（glibc 2.17 / gcc 4.8.5 / libssl.so.10）
- pcre 静态编入二进制，openssl/zlib 链接系统库，产物可在 CentOS 7.6 / 7.9 上直接运行
- 默认编译模块：ssl、http2、stream、realip、stub_status、sub、addition、dav、flv、mp4、gzip_static、gunzip、slice、threads、file-aio
- 若需其他自定义模块，在 `build-nginx.sh` 的 `COMMON_CONFIGURE` 中追加即可

## 测试环境验证（冒烟）✅ 已全部通过

测试服务器：`192.168.40.167`（CentOS 7.9 x86_64）实际验证结果：

```
[1] 标准 nginx -V  →  nginx/1.30.4, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V   →  openresty/1.25.3.2, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[3] 标准 nginx -t  →  the configuration file /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t   →  the configuration file /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP 响应      →  标准nginx: nginx-std-ok | OpenResty: nginx-openresty-ok
```

**验证方法（对应两种生产路径）：**

```bash
# 类型 A：标准 nginx（prefix=/etc/nginx）
/opt/nginx-1.30.4-std/nginx -V
/opt/nginx-1.30.4-std/nginx -t          # 自动读取 /etc/nginx/conf/nginx.conf

# 类型 B：OpenResty（prefix=/usr/local/openresty）
# 部署：把 openresty-1.25.3.2/ 内目录复制到 /usr/local/openresty/，
#       二进制放入 nginx/sbin/nginx（包内自带 luajit/lualib/site 完整运行时）
/usr/local/openresty/nginx/sbin/nginx -V
/usr/local/openresty/nginx/sbin/nginx -t  # 自动读取 /usr/local/openresty/nginx/conf/nginx.conf
```

## OpenSSL 高版本方案（解决新版 OpenResty 兼容性问题）

**结论：可以修复。** OpenResty 新版（1.27+/1.29+/1.31+）的 lua 模块引用 OpenSSL 1.1+ 新函数
（`SSL_SESSION_is_resumable`、`SSL_get_client_random` 等），系统自带 1.0.2k 没有这些函数。
通过 `--openssl-version` **静态编入**高版本 OpenSSL 即可解决，已实测通过：

```
✅ OpenResty 1.31.1.1 + OpenSSL 3.5.7 (LTS)  在 CentOS 7.6 容器编译成功（Release: vOpenResty-1.31.1.1）
```

**用法（GitHub Actions 手动触发输入参数）：**

| 输入 | 值 | 说明 |
|---|---|---|
| openresty-version | 1.31.1.1 | 新版 OpenResty |
| openssl-version | 3.5.7 | 静态编入 OpenSSL 3.5 LTS（EOL 2030-04） |

**注意事项：**
- OpenSSL 3.x 默认 security level 2：禁 TLS1.0/1.1、禁 SHA1 证书链、禁弱 DH——**内网若有老旧终端可能连不上**，上线前需评估客户端兼容性
- 若生产有等保/FIPS 要求：OpenSSL 3.x 的 FIPS 机制为 provider 模式（与 1.0.2k-fips 不同），需按 OpenSSL 3.0.9 FIPS provider 流程评估
- OpenSSL 3.5 编译需额外 perl 模块（IPC::Cmd、Time::Piece 等），Dockerfile 已内置
- 若 3.5.x 编译有问题可退回 3.0.x LTS（`openssl-version: 3.0.21`）
- 静态编入后二进制自带 OpenSSL，不再依赖系统 libssl.so.10

## 已知环境注意事项

- **OpenResty 版本兼容性**（两套方案）：
  1. **默认方案**：OpenResty **1.25.3.2**（官方最后一批可直接链接系统 OpenSSL 1.0.2 的稳定版，nginx core 1.25.3）
  2. **新版方案**：OpenResty 1.31.1.1 + 静态编入 OpenSSL 3.5.7（见上文，需评估 TLS/FIPS 兼容性）
- 新版 OpenResty 内置 lua-cjson 使用 C99 语法，CentOS 7 的 gcc 4.8.5 默认 C90 会报错，
  build-nginx.sh 已通过 sed 给生成的子模块 Makefile 追加 `-std=gnu99` 自动修复。
- OpenResty 的 nginx 二进制动态链接 `libluajit-5.1.so.2`，且 ngx_lua v0.10.16+ 强制要求
  lua-resty-core，因此打包时附带 `luajit/` `lualib/` `site/` 完整运行时目录；
  生产平滑升级时这些目录已存在于 `/usr/local/openresty/`，只需替换 `sbin/nginx`。
- 测试服务器 docker daemon 中配置的阿里云镜像加速器已停服（2024 年 ACR 个人版调整），
  直连 `registry-1.docker.io` 会超时；`docker.1ms.run` / `docker.m.daocloud.io` 可作临时加速。
- 这也正是推荐改用云端 CI（CNB / GitHub Actions）构建的原因。
