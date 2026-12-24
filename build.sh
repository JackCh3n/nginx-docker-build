#!/usr/bin/env bash
# =============================================================
# build.sh - 宿主机一键构建入口（多架构）
# 构建镜像并在容器内编译 nginx / OpenResty 二进制
#
# 用法：
#   ./build.sh image                                     # 只构建镜像
#   ./build.sh standard /etc/nginx /etc/nginx/conf/nginx.conf
#   ./build.sh openresty
#   ./build.sh standard /usr/local/nginx /usr/local/nginx/conf/nginx.conf 1.30.9
#
# 多架构（环境变量 ARCH，默认 amd64）：
#   ARCH=arm64 ./build.sh standard                       # 构建 arm64（需 arm64 机器或 QEMU 环境）
#   ARCH=arm64 ./build.sh openresty 1.31.9.1 3.5.10       # arm64 + 静态编入 OpenSSL 3.5.10
#
# 参数：variant [prefix] [conf-path] [version] [openssl-version]
# =============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="${SCRIPT_DIR}/dist"
mkdir -p "$DIST_DIR"

# 架构选择：
#   amd64 -> centos:7.6.1810（与生产 x86_64 一致）
#   arm64 -> centos:7.9.2009（官方 CentOS 7 的 arm64 变体，无 7.6.1810 arm64 镜像；
#            同为 glibc 2.17，产物可在 CentOS 7.6 aarch64 运行）
ARCH="${ARCH:-amd64}"
case "$ARCH" in
  amd64|x86_64)
    ARCH="amd64"; BASE_IMAGE="centos:7.6.1810"; IMAGE="nginx-builder:amd64" ;;
  arm64|aarch64)
    ARCH="arm64"; BASE_IMAGE="centos:7.9.2009"; IMAGE="nginx-builder:arm64" ;;
  *) echo "[ERROR] ARCH 必须是 amd64 或 arm64" >&2; exit 1 ;;
esac

echo ">>> 目标架构: ${ARCH}（基础镜像 ${BASE_IMAGE}）"
echo ">>> 注意: arm64 需要 arm64 宿主机，或在 x86 上启用 QEMU/binfmt 后运行（速度较慢）"

build_image() {
  echo ">>> 构建镜像 ${IMAGE} ..."
  docker build --build-arg BASE_IMAGE="${BASE_IMAGE}" -t "$IMAGE" "$SCRIPT_DIR"
}

case "${1:-image}" in
  image)
    build_image
    ;;
  standard)
    build_image
    PREFIX="${2:-/etc/nginx}"
    CONF="${3:-${PREFIX}/conf/nginx.conf}"
    VER="${4:-1.30.9}"
    echo ">>> 构建标准 nginx ${VER} (prefix=${PREFIX}, conf=${CONF}, arch=${ARCH})"
    docker run --rm -v "${DIST_DIR}:/opt/dist" "$IMAGE" \
      --variant standard --prefix "$PREFIX" --conf-path "$CONF" --nginx-version "$VER"
    ;;
  openresty)
    build_image
    VER="${2:-1.31.9.1}"
    OPENSSL_VER="${3:-3.5.10}"
    if [ "$OPENSSL_VER" = "system" ]; then
      echo ">>> 构建 OpenResty ${VER} (arch=${ARCH}, 系统 OpenSSL 1.0.2k，仅兼容旧版 OpenResty)"
      docker run --rm -v "${DIST_DIR}:/opt/dist" "$IMAGE" \
        --variant openresty --openresty-version "$VER" --openssl-version system
    else
      echo ">>> 构建 OpenResty ${VER} (arch=${ARCH}, 静态编入 OpenSSL ${OPENSSL_VER})"
      docker run --rm -v "${DIST_DIR}:/opt/dist" "$IMAGE" \
        --variant openresty --openresty-version "$VER" --openssl-version "$OPENSSL_VER"
    fi
    ;;
  *)
    echo "用法: ARCH=amd64|arm64 $0 {image|standard|openresty} ..." >&2
    exit 1
    ;;
esac

echo ">>> 产物输出到: ${DIST_DIR}"
ls -la "${DIST_DIR}"
echo ">>> 架构核对: cat ${DIST_DIR}/*/ARCH.txt"
