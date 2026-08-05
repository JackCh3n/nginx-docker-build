#!/usr/bin/env bash
# =============================================================
# build.sh - 宿主机一键构建入口
# 构建镜像并在容器内编译 nginx / OpenResty 二进制
#
# 用法：
#   ./build.sh image                                     # 只构建镜像
#   ./build.sh standard /etc/nginx /etc/nginx/conf/nginx.conf
#   ./build.sh openresty
#   ./build.sh standard /usr/local/nginx /usr/local/nginx/conf/nginx.conf 1.30.4
# 参数：variant [prefix] [conf-path] [nginx-version|openresty-version]
# =============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="nginx-builder:centos7.6"
DIST_DIR="${SCRIPT_DIR}/dist"
mkdir -p "$DIST_DIR"

build_image() {
  echo ">>> 构建镜像 ${IMAGE} ..."
  docker build -t "$IMAGE" "$SCRIPT_DIR"
}

case "${1:-image}" in
  image)
    build_image
    ;;
  standard)
    build_image
    PREFIX="${2:-/etc/nginx}"
    CONF="${3:-${PREFIX}/conf/nginx.conf}"
    VER="${4:-1.30.4}"
    echo ">>> 构建标准 nginx ${VER} (prefix=${PREFIX}, conf=${CONF})"
    docker run --rm -v "${DIST_DIR}:/opt/dist" "$IMAGE" \
      --variant standard --prefix "$PREFIX" --conf-path "$CONF" --nginx-version "$VER"
    ;;
  openresty)
    build_image
    VER="${2:-1.29.2.5}"
    echo ">>> 构建 OpenResty ${VER} (prefix=/usr/local/openresty)"
    docker run --rm -v "${DIST_DIR}:/opt/dist" "$IMAGE" \
      --variant openresty --openresty-version "$VER"
    ;;
  *)
    echo "用法: $0 {image|standard|openresty} ..." >&2
    exit 1
    ;;
esac

echo ">>> 产物输出到: ${DIST_DIR}"
ls -la "${DIST_DIR}"
