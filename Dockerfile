# =============================================================
# nginx-docker-build
# 模拟生产环境 CentOS 7 的 nginx / OpenResty 二进制构建镜像
#
# 多架构说明（通过 --build-arg BASE_IMAGE 覆盖基础镜像）：
#   - amd64: centos:7.6.1810  与生产 CentOS 7.6.1810 x86_64 完全一致
#   - arm64: centos:7.9.2009  官方 CentOS 7 的 arm64(v8) 变体只到 7.9.2009
#                            （7.6.1810 无 arm64 镜像）；7.9 与 7.6 同为
#                            CentOS 7 系，glibc 2.17 / libssl.so.10 ABI 兼容，
#                            编译产物可直接在 CentOS 7.6 aarch64 上运行
#
# 用法见 README.md
# =============================================================
ARG BASE_IMAGE=centos:7.6.1810
FROM ${BASE_IMAGE}

# CentOS 7 已于 2024-06-30 EOL，官方 mirrorlist 已失效，切换到 vault 存档源。
# 注意：x86_64 走 vault.centos.org/centos/{ver}/os/x86_64/，
#       aarch64 走 vault.centos.org/altarch/{ver}/os/aarch64/（镜像自带 altarch 路径，
#       仅替换域名即可，故本段对两种架构通用）。
RUN set -eux; \
    REPO_FILES=$(ls /etc/yum.repos.d/CentOS-Base.repo /etc/yum.repos.d/CentOS-*.repo 2>/dev/null || true); \
    if [ -n "$REPO_FILES" ]; then \
      sed -i \
        -e 's|^mirrorlist=|#mirrorlist=|g' \
        -e 's|^#baseurl=http://mirror.centos.org|baseurl=http://vault.centos.org|g' \
        -e 's|^#baseurl=https://mirror.centos.org|baseurl=https://vault.centos.org|g' \
        -e 's|^baseurl=http://mirror.centos.org|baseurl=http://vault.centos.org|g' \
        -e 's|^baseurl=https://mirror.centos.org|baseurl=https://vault.centos.org|g' \
        $REPO_FILES; \
    fi; \
    echo ">>> 构建架构: $(uname -m)"; \
    grep -h '^baseurl' $REPO_FILES 2>/dev/null | head -5 || true

# 安装 nginx / openresty 编译所需依赖（对应生产 CentOS 7 的 gcc 4.8.5 / glibc 2.17 工具链）
# perl-IPC-Cmd / perl-Data-Dumper / perl-File-Fetch / perl-Time-Piece：OpenSSL 3.x 的
# Configure 脚本需要（CentOS 7 默认 perl 5.16 不带这些，缺少会报 Can't locate 某模块）
RUN yum install -y \
        gcc gcc-c++ make \
        pcre pcre-devel \
        zlib zlib-devel \
        openssl openssl-devel \
        perl perl-IPC-Cmd perl-Data-Dumper perl-File-Fetch perl-Time-Piece \
        wget curl tar \
    && yum clean all

# 容器内构建脚本（参数化：prefix / conf-path / 版本 / variant / openssl）
COPY build-nginx.sh /usr/local/bin/build-nginx.sh
RUN chmod +x /usr/local/bin/build-nginx.sh

WORKDIR /opt/src
ENTRYPOINT ["/usr/local/bin/build-nginx.sh"]
