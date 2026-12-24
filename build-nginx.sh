#!/usr/bin/env bash
# =============================================================
# build-nginx.sh - 容器内 nginx / OpenResty 参数化构建脚本
#
# 支持在 docker run 时通过命令行参数或环境变量传入配置：
#
#   docker run --rm -v /opt/nginx-dist:/opt/dist nginx-builder:7.6 \
#     --variant standard --prefix /etc/nginx \
#     --conf-path /etc/nginx/conf/nginx.conf \
#     --nginx-version 1.30.9
#
#   docker run --rm -v /opt/nginx-dist:/opt/dist nginx-builder:7.6 \
#     --variant openresty --openresty-version 1.31.9.1 --openssl-version 3.5.10
#
# 多架构：脚本与架构无关，在哪个架构的容器内运行就产出该架构的二进制。
#   - amd64 容器（centos:7.6.1810）    -> x86_64 产物
#   - arm64 容器（centos:7.9.2009）    -> aarch64 产物
#   产物目录内会写入 ARCH.txt（内容为 uname -m），便于核对架构。
#
# 参数（均可换成同名环境变量：NGINX_PREFIX / NGINX_CONF_PATH / ...）：
#   --variant            standard | openresty   (默认 standard)
#   --prefix             nginx --prefix          (标准 nginx，默认 /etc/nginx)
#   --conf-path          配置文件路径            (标准 nginx，默认 $prefix/conf/nginx.conf)
#   --nginx-version      nginx 版本号            (默认 1.30.9)
#   --openresty-version  OpenResty 版本号        (默认 1.31.9.1)
#   --openssl-version    OpenSSL 版本号          (OpenResty 默认 3.5.10 静态编入；system=用系统库；standard 默认空)
#   --output             产物输出目录            (默认 /opt/dist)
#   --jobs               编译并行数              (默认 nproc)
# =============================================================
set -euo pipefail

# ---------- 参数解析（命令行优先，环境变量兜底） ----------
VARIANT="${NGINX_VARIANT:-standard}"
PREFIX="${NGINX_PREFIX:-/etc/nginx}"
CONF_PATH="${NGINX_CONF_PATH:-}"
NGINX_VERSION="${NGINX_VERSION:-1.30.9}"
# 默认 OpenResty 版本：1.31.9.1（当前最新稳定版）。
# OpenResty 1.29+ 的 lua 模块引用 OpenSSL 1.1+ 新函数，CentOS 7 系统 OpenSSL 1.0.2 无法链接；
# 因此 OpenResty 未显式指定 --openssl-version 时，默认静态编入 OpenSSL 3.5.10 LTS。
OPENRESTY_VERSION="${OPENRESTY_VERSION:-1.31.9.1}"
# OpenSSL 版本：
#   - 留空：standard 用 CentOS 7 系统 openssl（动态链接 libssl.so.10）；
#           openresty 自动使用 3.5.10 静态编入（自包含，不依赖目标机 OpenSSL）
#   - system：强制使用系统 OpenSSL 1.0.2（仅兼容旧版 OpenResty <=1.27）
#   - 版本号：下载源码静态编入二进制（自包含，不依赖目标机 OpenSSL）
#   1.0.2u -> 与 CentOS 7 系统版本一致，TLS 兼容性最好（推荐给缺 libssl.so.10 的老环境）
#   3.5.10  -> 当前 LTS，安全性最好；但默认 security level 2 会禁用 TLS1.0/1.1 与弱算法，
#             上线前需评估老旧客户端兼容性；3.5 官方不再测 RHEL7(glibc 2.17/gcc 4.8.5)，
#             若编译失败可退回 3.0.x LTS
OPENSSL_VERSION="${OPENSSL_VERSION:-}"
OUTPUT="${OUTPUT_DIR:-/opt/dist}"
# bash 4.2 (CentOS 7) 在 set -u 下，${VAR:-$(cmd)} 形式的"默认值+命令替换"会误报
# unbound variable，故拆开赋值（nproc 不可用时回退 1）
JOBS="${NGINX_JOBS-}"
if [ -z "$JOBS" ]; then
  JOBS="$(nproc 2>/dev/null || echo 1)"
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --variant)            VARIANT="$2"; shift 2 ;;
    --prefix)             PREFIX="$2"; shift 2 ;;
    --conf-path)          CONF_PATH="$2"; shift 2 ;;
    --nginx-version)      NGINX_VERSION="$2"; shift 2 ;;
    --openresty-version)  OPENRESTY_VERSION="$2"; shift 2 ;;
    --openssl-version)    OPENSSL_VERSION="$2"; shift 2 ;;
    --output)             OUTPUT="$2"; shift 2 ;;
    --jobs)               JOBS="$2"; shift 2 ;;
    *) echo "[ERROR] 未知参数: $1"; exit 1 ;;
  esac
done

# OpenResty 1.29+ 依赖 OpenSSL 1.1+ API；未显式指定时默认静态编入 3.5.10 LTS。
# 传 --openssl-version system 可强制使用系统 OpenSSL 1.0.2（仅兼容旧版 OpenResty <=1.27）。
if [ "$VARIANT" = "openresty" ] && [ -z "$OPENSSL_VERSION" ]; then
  OPENSSL_VERSION="3.5.10"
fi

# 标准 nginx 未显式指定 conf-path 时，按 prefix 推导
[ -z "$CONF_PATH" ] && CONF_PATH="${PREFIX}/conf/nginx.conf"

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64)  ARCH_LABEL="x86_64 (amd64)" ;;
  aarch64) ARCH_LABEL="aarch64 (arm64)" ;;
  *)       ARCH_LABEL="$ARCH" ;;
esac

echo "=============================================="
echo " 构建配置"
echo "  构建架构      : ${ARCH_LABEL}"
echo "  variant      : $VARIANT"
echo "  prefix       : $PREFIX"
echo "  conf-path    : $CONF_PATH"
echo "  版本          : nginx=$NGINX_VERSION / openresty=$OPENRESTY_VERSION"
if [ "$OPENSSL_VERSION" = "system" ]; then
  echo "  openssl      : 系统自带(1.0.2k-fips，动态链接)"
else
  echo "  openssl      : ${OPENSSL_VERSION:-系统自带(1.0.2k-fips，动态链接)}"
fi
echo "  产物目录      : $OUTPUT"
echo "  编译并行数    : $JOBS"
echo "=============================================="

mkdir -p "$OUTPUT" /opt/src
cd /opt/src

# ---------- 可选：下载并静态编入指定版本 OpenSSL ----------
# 注意：用字符串而非数组保存 configure 参数，CentOS 7 自带 bash 4.2 在 set -u 下
# 展开空数组会报 "unbound variable" 错误。
OPENSSL_CONFIGURE=""
if [ -n "$OPENSSL_VERSION" ] && [ "$OPENSSL_VERSION" != "system" ]; then
  echo ">>> 下载 OpenSSL ${OPENSSL_VERSION} 源码（静态编入）"
  # 下载源按版本差异尝试多条路径：
  #   - 3.x / 1.1.1 在 source/ 根目录
  #   - 1.0.2 系列仅在 source/old/1.0.2/ 下
  #   - GitHub release tag 格式不一：openssl-3.5.10 / OpenSSL_1_0_2u
  OSSL_MM="$(printf '%s' "$OPENSSL_VERSION" | cut -d. -f1,2)"
  OSSL_TAG_UNDERSCORE="OpenSSL_$(printf '%s' "$OPENSSL_VERSION" | tr . _)"
  wget -q "https://www.openssl.org/source/openssl-${OPENSSL_VERSION}.tar.gz" \
    || wget -q "https://www.openssl.org/source/old/${OSSL_MM}/openssl-${OPENSSL_VERSION}.tar.gz" \
    || wget -q "https://github.com/openssl/openssl/releases/download/${OSSL_TAG_UNDERSCORE}/openssl-${OPENSSL_VERSION}.tar.gz" \
    || wget -q "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz" \
    || { echo "[ERROR] OpenSSL ${OPENSSL_VERSION} 下载失败（已尝试 source/、source/old/、GitHub 两种 tag）"; exit 1; }
  tar xzf "openssl-${OPENSSL_VERSION}.tar.gz"
  OPENSSL_CONFIGURE="--with-openssl=/opt/src/openssl-${OPENSSL_VERSION}"
  echo ">>> OpenSSL 源码就绪（将静态编入二进制，产物不依赖目标机 libssl）"
fi

# ---------- 通用编译参数 ----------
# pcre 使用源码自带(静态编入二进制)；standard 默认用 CentOS 7 系统 openssl/zlib(动态链接)，
# OpenResty 默认静态编入 OpenSSL 3.5.10（也可用 --openssl-version 指定其他版本/system）。
# 保证二进制在 CentOS 7.6 / 7.9 上可运行。
COMMON_CONFIGURE=(
  --with-pcre
  --with-http_ssl_module
  --with-http_v2_module
  --with-http_realip_module
  --with-http_stub_status_module
  --with-http_sub_module
  --with-http_addition_module
  --with-http_dav_module
  --with-http_flv_module
  --with-http_mp4_module
  --with-http_gzip_static_module
  --with-http_gunzip_module
  --with-http_slice_module
  --with-threads
  --with-file-aio
  --with-cc-opt='-O2 -g -fstack-protector-strong'
  --with-ld-opt='-Wl,-E'
)

build_standard() {
  local ver="$1"
  local src="nginx-${ver}"
  echo ">>> [standard] 下载 nginx ${ver}"
  wget -q "https://nginx.org/download/${src}.tar.gz" || { echo "[ERROR] nginx ${ver} 下载失败"; exit 1; }
  tar xzf "${src}.tar.gz"
  cd "${src}"
  echo ">>> [standard] configure prefix=${PREFIX} conf-path=${CONF_PATH}"
  ./configure "${COMMON_CONFIGURE[@]}" $OPENSSL_CONFIGURE \
    --prefix="${PREFIX}" \
    --conf-path="${CONF_PATH}" \
    --pid-path="${PREFIX}/logs/nginx.pid" \
    --error-log-path="${PREFIX}/logs/error.log" \
    --http-log-path="${PREFIX}/logs/access.log" \
    --sbin-path="${PREFIX}/sbin/nginx" \
    --with-stream --with-stream_ssl_module
  echo ">>> [standard] make -j${JOBS}"
  make -j"${JOBS}"
  make install
  local outdir="${OUTPUT}/nginx-${ver}-std"
  mkdir -p "${outdir}"
  cp "${PREFIX}/sbin/nginx" "${outdir}/nginx"
  # 记录构建架构（x86_64 / aarch64），便于部署前核对产物与目标服务器架构一致
  echo "${ARCH}" > "${outdir}/ARCH.txt"
  # 附带 make install 生成的默认配置模板与静态页，使离线包等价于完整安装结果
  # （conf/ 含 mime.types、fastcgi_params 等被 nginx.conf include 的基础文件；
  #   html/ 含 index.html、50x.html 默认页）——否则仅拷二进制会缺失这些文件
  for d in conf html; do
    if [ -d "${PREFIX}/${d}" ]; then
      cp -a "${PREFIX}/${d}" "${outdir}/${d}"
      echo ">>> [standard] 已附带 ${d}/: $(ls "${PREFIX}/${d}" | tr '\n' ' ')"
    else
      echo ">>> [standard] 警告: ${PREFIX}/${d} 不存在，未附带"
    fi
  done
  # 记录编译参数，便于核对与平滑升级
  ( cd /opt/src/nginx-${ver} && ./configure "${COMMON_CONFIGURE[@]}" $OPENSSL_CONFIGURE \
      --prefix="${PREFIX}" --conf-path="${CONF_PATH}" \
      --pid-path="${PREFIX}/logs/nginx.pid" \
      --error-log-path="${PREFIX}/logs/error.log" \
      --http-log-path="${PREFIX}/logs/access.log" \
      --sbin-path="${PREFIX}/sbin/nginx" \
      --with-stream --with-stream_ssl_module ) >/dev/null 2>&1 || true
  cp /opt/src/nginx-${ver}/objs/ngx_auto_config.h "${outdir}/ngx_auto_config.h" 2>/dev/null || true
  # 注意重定向顺序：nginx -V 输出到 stderr，必须写 "> file 2>&1"（先重定向 stdout 再合并 stderr），
  # 写成 "2>&1 > file" 会导致 stderr 仍输出到终端、文件为空
  "${outdir}/nginx" -V > "${outdir}/nginx-V.txt" 2>&1 || true
  echo ">>> [standard] 完成: ${outdir}/nginx"
}

build_openresty() {
  local ver="$1"
  local src="openresty-${ver}"
  echo ">>> [openresty] 下载 OpenResty ${ver}"
  wget -q "https://openresty.org/download/${src}.tar.gz" || { echo "[ERROR] OpenResty ${ver} 下载失败"; exit 1; }
  tar xzf "${src}.tar.gz"
  cd "${src}"
  echo ">>> [openresty] configure prefix=/usr/local/openresty"
  ./configure -j"${JOBS}" $OPENSSL_CONFIGURE \
    --prefix=/usr/local/openresty \
    --with-pcre \
    --with-http_ssl_module \
    --with-http_v2_module \
    --with-http_realip_module \
    --with-http_stub_status_module \
    --with-http_sub_module \
    --with-http_addition_module \
    --with-http_dav_module \
    --with-http_flv_module \
    --with-http_mp4_module \
    --with-http_gzip_static_module \
    --with-http_gunzip_module \
    --with-http_slice_module \
    --with-threads \
    --with-file-aio \
    --with-stream --with-stream_ssl_module
  echo ">>> [openresty] 修复子模块 C99 编译（gcc 4.8.5 默认 C90）"
  # 新版 OpenResty 内置 lua-cjson 等模块使用 C99 语法（for 循环内声明变量），
  # 而 OpenResty 生成的子模块 Makefile 写死了 CFLAGS（-O3 -Wall -pedantic ...），
  # 不继承环境变量 CFLAGS。这里直接给生成的 Makefile 追加 -std=gnu99。
  # 注意：若 Makefile 存在 -pedantic，必须同时保留它，否则 -pedantic 在 C90 下仍报错。
  find build -name Makefile -exec sed -i 's/-pedantic/-pedantic -std=gnu99/' {} \;
  echo ">>> [openresty] make -j${JOBS}"
  make -j"${JOBS}"
  make install
  local outdir="${OUTPUT}/openresty-${ver}"
  mkdir -p "${outdir}"
  cp /usr/local/openresty/nginx/sbin/nginx "${outdir}/nginx"
  cp /usr/local/openresty/nginx/sbin/nginx "${outdir}/openresty"
  # 记录构建架构（x86_64 / aarch64），便于部署前核对产物与目标服务器架构一致
  echo "${ARCH}" > "${outdir}/ARCH.txt"
  # 附带 make install 生成的默认配置模板与静态页（mime.types / fastcgi_params / index.html 等）
  for d in conf html; do
    if [ -d "/usr/local/openresty/nginx/${d}" ]; then
      cp -a "/usr/local/openresty/nginx/${d}" "${outdir}/${d}"
      echo ">>> [openresty] 已附带 ${d}/: $(ls "/usr/local/openresty/nginx/${d}" | tr '\n' ' ')"
    else
      echo ">>> [openresty] 警告: /usr/local/openresty/nginx/${d} 不存在，未附带"
    fi
  done
  # 拷贝运行时依赖目录：OpenResty 的 nginx 二进制动态链接 libluajit-5.1.so.2，
  # 且 ngx_lua v0.10.16+ 强制要求 lua-resty-core（resty.core）存在。
  # 打包 luajit + lualib + site 构成完整运行环境，解压到 /usr/local/openresty 即完整可用；
  # 平滑升级时生产环境这些目录已存在，直接替换 sbin/nginx 即可。
  for d in luajit lualib site; do
    if [ -d "/usr/local/openresty/${d}" ]; then
      cp -a "/usr/local/openresty/${d}" "${outdir}/${d}"
    fi
  done
  echo ">>> [openresty] 已附带运行时目录: $(ls "${outdir}")"
  # 注意重定向顺序（"2>&1 > file" 会写空文件）；OpenResty 的 nginx -V 需要先加载 libluajit
  if [ -d "${outdir}/luajit" ]; then
    LD_LIBRARY_PATH="${outdir}/luajit/lib" "${outdir}/nginx" -V > "${outdir}/nginx-V.txt" 2>&1 || true
  else
    "${outdir}/nginx" -V > "${outdir}/nginx-V.txt" 2>&1 || true
  fi
  echo ">>> [openresty] 完成: ${outdir}/nginx"
}

case "$VARIANT" in
  standard)  build_standard  "$NGINX_VERSION" ;;
  openresty) build_openresty "$OPENRESTY_VERSION" ;;
  *) echo "[ERROR] variant 必须是 standard 或 openresty"; exit 1 ;;
esac

echo "=============================================="
echo " 构建成功，产物清单:"
ls -la "${OUTPUT}"
echo "=============================================="
