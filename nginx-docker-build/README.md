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
├── build.sh            # 宿主机一键构建入口
└── dist/               # 构建产物输出目录
```

## 快速开始

### 1. 构建镜像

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
  --openresty-version 1.29.2.5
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
| `--openresty-version` | `OPENRESTY_VERSION` | `1.29.2.5` | OpenResty 版本号 |
| `--output` | `OUTPUT_DIR` | `/opt/dist` | 产物输出目录 |
| `--jobs` | `NGINX_JOBS` | `nproc` | 编译并行数 |

## 构建产物

```
dist/
├── nginx-1.30.4-std/        # 标准 nginx 二进制 + 编译参数
│   ├── nginx                # 可直接替换线上 nginx 的二进制
│   ├── nginx-V.txt          # ./configure 完整参数记录
│   └── ngx_auto_config.h
└── openresty-1.29.2.5/      # OpenResty nginx 二进制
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

## 测试环境验证（冒烟）

测试服务器：`192.168.40.167`（CentOS 7.9 x86_64，Docker 26.1.4）

```bash
# 冒烟 1：验证版本与编译参数
./dist/nginx-1.30.4-std/nginx -V

# 冒烟 2：按生产路径建最小配置并校验
mkdir -p /etc/nginx/conf
echo 'events {} http { server { listen 8080; } }' > /etc/nginx/conf/nginx.conf
./dist/nginx-1.30.4-std/nginx -t -c /etc/nginx/conf/nginx.conf

# 冒烟 3：OpenResty 同理
./dist/openresty-1.29.2.5/nginx -t -c /usr/local/openresty/nginx/conf/nginx.conf
```
