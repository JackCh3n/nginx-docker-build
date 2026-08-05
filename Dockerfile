# =============================================================
# nginx-docker-build
# 模拟生产环境 CentOS 7.6.1810 (x86_64) 的 nginx 二进制构建镜像
# 用法见 README.md
# =============================================================
FROM centos:7.6.1810

# CentOS 7 已于 2024-06-30 EOL，官方 mirrorlist 已失效，切换到 vault 存档源
RUN set -eux; \
    sed -i \
      -e 's|^mirrorlist=|#mirrorlist=|g' \
      -e 's|^#baseurl=http://mirror.centos.org|baseurl=http://vault.centos.org|g' \
      /etc/yum.repos.d/CentOS-Base.repo /etc/yum.repos.d/CentOS-*.repo 2>/dev/null || true; \
    sed -i 's|^baseurl=http://vault.centos.org|baseurl=http://vault.centos.org|g' /etc/yum.repos.d/CentOS-Base.repo 2>/dev/null || true

# 安装 nginx / openresty 编译所需依赖（对应生产 CentOS 7.6 的 gcc 4.8.5 / glibc 2.17 工具链）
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

# 容器内构建脚本（参数化：prefix / conf-path / 版本 / variant）
COPY build-nginx.sh /usr/local/bin/build-nginx.sh
RUN chmod +x /usr/local/bin/build-nginx.sh

WORKDIR /opt/src
ENTRYPOINT ["/usr/local/bin/build-nginx.sh"]
