#!/usr/bin/env bash
# =============================================================
# build-nginx.sh - 容器内 nginx / OpenResty 参数化构建脚本
#
# 支持在 docker run 时通过命令行参数或环境变量传入配置：
#
#   docker run --rm -v /opt/nginx-dist:/opt/dist nginx-builder:7.6 \
#     --variant standard --prefix /etc/nginx \
#     --conf-path /etc/nginx/conf/nginx.conf \
#     --nginx-version 1.30.4
#
#   docker run --rm -v /opt/nginx-dist:/opt/dist nginx-builder:7.6 \
#     --variant openresty --openresty-version 1.25.3.2
#
# 参数（均可换成同名环境变量：NGINX_PREFIX / NGINX_CONF_PATH / ...）：
#   --variant            standard | openresty   (默认 standard)
#   --prefix             nginx --prefix          (标准 nginx，默认 /etc/nginx)
#   --conf-path          配置文件路径            (标准 nginx，默认 $prefix/conf/nginx.conf)
#   --nginx-version      nginx 版本号            (默认 1.30.4)
#   --openresty-version  OpenResty 版本号        (默认 1.25.3.2)
#   --output             产物输出目录            (默认 /opt/dist)
#   --jobs               编译并行数              (默认 nproc)
# =============================================================
set -euo pipefail

# ---------- 参数解析（命令行优先，环境变量兜底） ----------
VARIANT="${NGINX_VARIANT:-standard}"
PREFIX="${NGINX_PREFIX:-/etc/nginx}"
CONF_PATH="${NGINX_CONF_PATH:-}"
NGINX_VERSION="${NGINX_VERSION:-1.30.4}"
# 注意：OpenResty 1.27+/1.29+ 的 lua 模块引用了 OpenSSL 1.1+ 的新函数
# （SSL_SESSION_is_resumable 等），而 CentOS 7 系统自带 OpenSSL 1.0.2k 没有这些函数，
# 会链接失败。因此 CentOS 7 环境请使用官方最后一批兼容版本 1.25.3.2。
OPENRESTY_VERSION="${OPENRESTY_VERSION:-1.25.3.2}"
OUTPUT="${OUTPUT_DIR:-/opt/dist}"
JOBS="${NGINX_JOBS:-$(nproc)}"

while [ $# -gt 0 ]; do
  case "$1" in
    --variant)            VARIANT="$2"; shift 2 ;;
    --prefix)             PREFIX="$2"; shift 2 ;;
    --conf-path)          CONF_PATH="$2"; shift 2 ;;
    --nginx-version)      NGINX_VERSION="$2"; shift 2 ;;
    --openresty-version)  OPENRESTY_VERSION="$2"; shift 2 ;;
    --output)             OUTPUT="$2"; shift 2 ;;
    --jobs)               JOBS="$2"; shift 2 ;;
    *) echo "[ERROR] 未知参数: $1"; exit 1 ;;
  esac
done

# 标准 nginx 未显式指定 conf-path 时，按 prefix 推导
[ -z "$CONF_PATH" ] && CONF_PATH="${PREFIX}/conf/nginx.conf"

echo "=============================================="
echo " 构建配置"
echo "  variant      : $VARIANT"
echo "  prefix       : $PREFIX"
echo "  conf-path    : $CONF_PATH"
echo "  版本          : nginx=$NGINX_VERSION / openresty=$OPENRESTY_VERSION"
echo "  产物目录      : $OUTPUT"
echo "  编译并行数    : $JOBS"
echo "=============================================="

mkdir -p "$OUTPUT" /opt/src
cd /opt/src

# ---------- 通用编译参数 ----------
# pcre 使用源码自带(静态编入二进制)；openssl/zlib 用 CentOS 7 系统库(动态链接)
# 保证二进制在 CentOS 7.6 / 7.9 (glibc 2.17, libssl.so.10) 上均可运行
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
  ./configure "${COMMON_CONFIGURE[@]}" \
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
  # 记录编译参数，便于核对与平滑升级
  ( cd /opt/src/nginx-${ver} && ./configure "${COMMON_CONFIGURE[@]}" \
      --prefix="${PREFIX}" --conf-path="${CONF_PATH}" \
      --pid-path="${PREFIX}/logs/nginx.pid" \
      --error-log-path="${PREFIX}/logs/error.log" \
      --http-log-path="${PREFIX}/logs/access.log" \
      --sbin-path="${PREFIX}/sbin/nginx" \
      --with-stream --with-stream_ssl_module ) >/dev/null 2>&1 || true
  cp /opt/src/nginx-${ver}/objs/ngx_auto_config.h "${outdir}/ngx_auto_config.h" 2>/dev/null || true
  "${outdir}/nginx" -V 2>&1 > "${outdir}/nginx-V.txt" || true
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
  ./configure -j"${JOBS}" \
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
  "${outdir}/nginx" -V 2>&1 > "${outdir}/nginx-V.txt" || true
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
