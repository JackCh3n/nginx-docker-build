# =============================================================
# nginx-docker-build
# 模拟生产环境 CentOS 7 的 nginx / OpenResty 二进制构建镜像
#
# 多架构说明（通过 --build-arg BASE_IMAGE 覆盖基础镜像）：
#   - amd64: centos:7.6.1810  与生产 CentOS 7.6.1810 x86_64 一致
#   - arm64: centos:7.9.2009  官方 CentOS 7 的 arm64(v8) 变体只到 7.9.2009
#                            （7.6.1810 无 arm64 镜像）；7.9 与 7.6 同为
#                            CentOS 7 系，glibc 2.17 / libssl.so.10 ABI 兼容，
#                            编译产物可直接在 CentOS 7.6 aarch64 上运行
#
# 用法见 README.md
# =============================================================
ARG BASE_IMAGE=centos:7.6.1810
FROM ${BASE_IMAGE}

# ── CentOS 7 EOL 后的软件源配置 ─────────────────────────────────────────────
# 背景：
#   1) CentOS 7 已于 2024-06-30 EOL，官方 mirrorlist 失效，需改用归档源；
#   2) 官方归档站 vault.centos.org 已屏蔽国内 IP（国内直连返回 403 Forbidden），
#      导致 CNB 等国内构建节点 yum 安装必然失败；
#   3) 因此改为「国内镜像优先 + 官方归档兜底」：每个 repo 配置多个 baseurl，
#      yum 自动按顺序 failover（腾讯云 → 阿里云 → vault.centos.org）。
# 路径规则：
#   x86_64  -> {mirror}/centos-vault/7.9.2009/{os,updates,extras}/x86_64/
#   aarch64 -> {mirror}/centos-vault/altarch/ 或 /centos-altarch/ 7.9.2009/.../aarch64/
# 说明：CentOS 7 各小版本 ABI 一致（glibc 2.17），统一使用 7.9.2009 归档
#      （与旧配置 vault.centos.org/centos/7/ 实际指向的版本一致）。
RUN set -eux; \
    ARCH="$(uname -m)"; \
    if [ "$ARCH" = "aarch64" ]; then \
      TENCENT="https://mirrors.cloud.tencent.com/centos-vault/altarch/7.9.2009"; \
      ALIYUN="https://mirrors.aliyun.com/centos-altarch/7.9.2009"; \
      VAULT="https://vault.centos.org/altarch/7.9.2009"; \
    else \
      TENCENT="https://mirrors.cloud.tencent.com/centos-vault/7.9.2009"; \
      ALIYUN="https://mirrors.aliyun.com/centos-vault/7.9.2009"; \
      VAULT="https://vault.centos.org/7.9.2009"; \
    fi; \
    rm -f /etc/yum.repos.d/CentOS-*.repo; \
    for r in os updates extras; do \
      case "$r" in os) LABEL="Base";; updates) LABEL="Updates";; extras) LABEL="Extras";; esac; \
      printf '%s\n' \
        "[$r]" \
        "name=CentOS-7 - ${LABEL} (\$basearch)" \
        "baseurl=${TENCENT}/${r}/\$basearch/" \
        "        ${ALIYUN}/${r}/\$basearch/" \
        "        ${VAULT}/${r}/\$basearch/" \
        "gpgcheck=0" \
        "enabled=1" \
        > "/etc/yum.repos.d/centos-${r}.repo"; \
    done; \
    echo ">>> 构建架构: ${ARCH}"; \
    head -6 /etc/yum.repos.d/centos-os.repo; \
    yum clean all >/dev/null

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
