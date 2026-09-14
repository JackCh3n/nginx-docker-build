#!/usr/bin/env bash
# =============================================================
# install.sh - nginx / OpenResty 离线一键安装（更新）脚本
#
# 特点：
#   * 完全离线 —— 不联网下载任何内容，只使用当前目录下已有的二进制包
#   * 自动识别 —— 扫描本目录的 *.tar.gz，解析出「类型 / 版本 / 架构」
#   * 架构校验 —— 与包内 ARCH.txt 及本机 uname -m 双重比对，不匹配直接拒绝
#   * 智能取路径 —— 从包内 nginx-V.txt 解析 --prefix/--sbin-path/--pid-path，
#                    自动定位目标安装位置（与包的编译配置完全一致）
#   * 版本决策 —— 与已安装版本比较：新版才更新；同版本/降级需 --force
#   * 依赖预检 —— 替换前用 ldd 检查动态库，缺库直接拦截并给出修复建议
#   * 系统初始化 —— 首次安装自动补齐 conf/logs 目录、初始 nginx.conf、
#                    全局命令软链接（/usr/sbin/nginx）与 systemd 服务
#   * 平滑升级 —— 替换二进制后用 USR2 热升级（不中断连接），失败给出回滚步骤
#   * 自动备份 —— 旧二进制备份为 nginx.bak.<时间戳>
#
# 用法：
#   bash install.sh                     # 自动识别并安装/更新（含确认）
#   bash install.sh -y                  # 跳过确认，直接执行
#   bash install.sh -n                  # 预演（dry-run，不写任何文件）
#   bash install.sh -l                  # 只列出当前目录可用包
#   bash install.sh -f nginx-1.30.4-std.tar.gz    # 只处理指定包
#   bash install.sh -t openresty        # 只处理指定类型（nginx / openresty）
#   bash install.sh -p /etc/nginx       # 覆盖包内 prefix
#   bash install.sh --force             # 同版本重装 / 允许降级
#   bash install.sh --no-restart        # 只替换二进制，不触发平滑升级
#   bash install.sh --no-setup          # 跳过系统初始化（不动 conf/软链接/服务）
#   bash install.sh --init              # 只做系统初始化（配置/全局命令/服务），不动二进制
#
# 包来源（Release 附件，与本脚本放在同一目录）：
#   nginx-<版本>-std[-arm64].tar.gz
#   openresty-<版本>[-arm64].tar.gz
# =============================================================
set -euo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(pwd)"

# ---------- 参数默认值 ----------
PKG_DIR=""            # 包目录（默认：当前目录 + 脚本目录）
ONLY_FILE=""          # 只处理指定包文件
ONLY_TYPE=""          # 只处理指定类型
FORCE_PREFIX=""       # 覆盖 prefix
ASSUME_YES=0          # -y
DRY_RUN=0             # -n
LIST_ONLY=0           # -l
NO_RESTART=0          # --no-restart
NO_SETUP=0            # --no-setup（跳过配置目录/全局命令/systemd 服务初始化）
INIT_ONLY=0           # --init（只做系统初始化，不修改二进制）
ALLOW_FORCE=0         # --force（允许同版本重装/降级）
TMP_DIR=""

# ---------- 输出 ----------
if [ -t 1 ]; then
  C_R='\033[31m'; C_G='\033[32m'; C_Y='\033[33m'; C_C='\033[36m'; C_0='\033[0m'
else
  C_R=''; C_G=''; C_Y=''; C_C=''; C_0=''
fi
info()  { printf "${C_G}[INFO]${C_0}  %s\n" "$*"; }
warn()  { printf "${C_Y}[WARN]${C_0}  %s\n" "$*"; }
error() { printf "${C_R}[ERROR]${C_0} %s\n" "$*" >&2; }
step()  { printf "\n${C_C}==> %s${C_0}\n" "$*"; }
die()   { error "$*"; exit 1; }

cleanup() {
  # 注意：EXIT trap 里最后一条命令的返回值会成为脚本退出码，必须显式 return 0
  if [ -n "${TMP_DIR:-}" ] && [ -d "${TMP_DIR}" ]; then
    rm -rf "${TMP_DIR}"
  fi
  return 0
}
trap cleanup EXIT

usage() { sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

# ---------- 工具函数 ----------
# 本机架构（归一化）
detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)     echo "x86_64" ;;
    aarch64|arm64)    echo "aarch64" ;;
    *)                echo "unknown" ;;
  esac
}

# 版本比较：$1 > $2 返回 0
version_gt() {
  [ "$1" = "$2" ] && return 1
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | tail -n1)" = "$1" ]
}

# 解析包文件名 -> "类型|版本|架构"（无法识别返回 1）
parse_pkg_name() {
  local base="$1" t="" v="" a=""
  case "$base" in
    nginx-*-std-arm64.tar.gz) t=nginx;     v="${base#nginx-}";     v="${v%-std-arm64.tar.gz}"; a=aarch64 ;;
    nginx-*-std.tar.gz)       t=nginx;     v="${base#nginx-}";     v="${v%-std.tar.gz}";       a=x86_64  ;;
    openresty-*-arm64.tar.gz) t=openresty; v="${base#openresty-}"; v="${v%-arm64.tar.gz}";     a=aarch64 ;;
    openresty-*.tar.gz)       t=openresty; v="${base#openresty-}"; v="${v%.tar.gz}";           a=x86_64  ;;
    *) return 1 ;;
  esac
  [ -n "$v" ] || return 1
  printf '%s|%s|%s\n' "$t" "$v" "$a"
}

# 从 nginx-V.txt 提取 configure 参数值：extract_arg <file> <argname>
extract_arg() {
  [ -f "$1" ] || return 1
  grep -oE -- "--$2=[^ ]+" "$1" 2>/dev/null | head -n1 | cut -d= -f2- || true
}

# 列出二进制缺失的动态库（在替换前预检，避免换上跑不起来的二进制）
# missing_libs <bin> [runtime_root]
missing_libs() {
  local bin="$1" rt="${2:-}" ld=""
  command -v ldd >/dev/null 2>&1 || return 0
  [ -n "$rt" ] && [ -d "$rt/luajit/lib" ] && ld="$rt/luajit/lib"
  LD_LIBRARY_PATH="${ld}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "$bin" 2>/dev/null \
    | grep 'not found' | sed 's/^[[:space:]]*//' || true
}

# 针对缺失库给出修复建议
dep_hint() {
  case "$1" in
    *libssl.so.10*|*libcrypto.so.10*)
      cat <<'HINT'
        原因：包内二进制动态链接 OpenSSL 1.0.2（libssl.so.10 / libcrypto.so.10），
              而本机未提供该库（麒麟 Kylin V10 / 统信 UOS 等系统默认只带 libssl.so.1.1）。
        可选修复：
          a) 麒麟 Kylin V10： yum install -y compat-openssl10   （实测可用）
          b) CentOS 7 系：    yum install -y openssl-libs
          c) 由运维提供 libssl.so.10 / libcrypto.so.10 放入 /usr/lib64/
          d) 改用「静态链接 OpenSSL」的自包含构建包（不依赖目标机 OpenSSL 版本）
HINT
      ;;
    *)
      printf '        请先安装上述缺失的库后重试，或改用自包含构建的包。\n'
      ;;
  esac
}

# 系统初始化（幂等）：配置目录 / 初始配置 / 全局命令 / systemd 服务
# setup_system <类型> <prefix> <sbin> <pid_file> [包解压目录]
setup_system() {
  local t="$1" prefix="$2" sbin="$3" pidp="$4" inner="${5:-}"
  local conf="${prefix}/conf/nginx.conf"
  local svcname glink desc
  if [ "$t" = "openresty" ]; then
    svcname="openresty"; glink="/usr/local/bin/openresty"
    desc="OpenResty - dynamic web platform based on nginx + LuaJIT"
  else
    svcname="nginx"; glink="/usr/sbin/nginx"
    desc="nginx - high performance web server"
  fi

  echo
  info "系统初始化（如不需要可用 --no-setup 跳过）"

  # 1) 目录
  if mkdir -p "${prefix}/conf" "${prefix}/logs" "${prefix}/conf/conf.d" 2>/dev/null; then
    info "  ✓ 目录就绪: ${prefix}/{conf,conf.d,logs}"
  else
    warn "  ! 目录创建失败（请检查权限）: ${prefix}/conf"
  fi

  # 1b) 部署包内自带的官方配置模板与静态页（等价于 make install 的产物）
  #     conf/ 里的 mime.types、fastcgi_params 等是 nginx.conf 常要 include 的基础文件，
  #     缺失会导致 "open() .../mime.types failed" 启动失败
  if [ -n "$inner" ] && [ -d "$inner/conf" ]; then
    local copied=0 skipped=0 bn
    for f in "$inner/conf"/*; do
      [ -f "$f" ] || continue
      bn="$(basename "$f")"
      [ "$bn" = "nginx.conf" ] && continue          # nginx.conf 由本脚本生成（含优化项）
      if [ -e "${prefix}/conf/${bn}" ]; then
        skipped=$((skipped + 1))                    # 已存在绝不覆盖
      elif cp -a "$f" "${prefix}/conf/${bn}" 2>/dev/null; then
        copied=$((copied + 1))
      fi
    done
    info "  ✓ 配置模板: 新增 ${copied} 个，已存在保留 ${skipped} 个（mime.types / fastcgi_params 等）"
  else
    warn "  ! 包内未附带 conf/ 模板（旧版本包）；将由脚本生成精简版 mime.types 兜底"
  fi

  if [ -n "$inner" ] && [ -d "$inner/html" ] && [ ! -d "${prefix}/html" ]; then
    if cp -a "$inner/html" "${prefix}/html" 2>/dev/null; then
      info "  ✓ 默认静态页: ${prefix}/html"
    fi
  fi

  # 1c) mime.types 兜底：包内未附带（旧版本包）时生成精简版，
  #     避免 nginx.conf 的 "include mime.types;" 因文件缺失而启动失败
  if [ ! -f "${prefix}/conf/mime.types" ]; then
    if cat > "${prefix}/conf/mime.types" <<'MIMEEOF'
types {
    text/html                             html htm shtml;
    text/css                              css;
    text/xml                              xml;
    text/plain                            txt;
    application/javascript                js;
    application/json                      json;
    application/xml                       xsl;
    image/gif                             gif;
    image/jpeg                            jpeg jpg;
    image/png                             png;
    image/svg+xml                         svg svgz;
    image/webp                            webp;
    image/bmp                             bmp;
    image/tiff                            tif tiff;
    image/x-icon                          ico;
    font/woff                             woff;
    font/woff2                            woff2;
    font/ttf                              ttf;
    font/otf                              otf;
    application/pdf                       pdf;
    application/zip                       zip;
    application/x-rar-compressed          rar;
    application/x-7z-compressed           7z;
    application/x-gzip                    gz;
    application/x-tar                     tar;
    application/msword                    doc;
    application/vnd.ms-excel              xls;
    application/vnd.ms-powerpoint         ppt;
    application/vnd.openxmlformats-officedocument.wordprocessingml.document   docx;
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet         xlsx;
    application/vnd.openxmlformats-officedocument.presentationml.presentation pptx;
    application/octet-stream              bin exe dll deb dmg iso img msi rpm;
    audio/mpeg                            mp3;
    audio/ogg                             ogg;
    audio/x-wav                           wav;
    video/mp4                             mp4;
    video/mpeg                            mpeg mpg;
    video/quicktime                       mov;
    video/x-msvideo                       avi;
    video/webm                            webm;
}
MIMEEOF
    then
      info "  ✓ 已生成精简版 mime.types（包内未附带时兜底）"
    else
      warn "  ! mime.types 生成失败（请检查权限）: ${prefix}/conf/mime.types"
    fi
  fi

  # 2) 初始配置（仅当不存在时生成，绝不覆盖既有配置）
  if [ -f "$conf" ]; then
    info "  ✓ 配置已存在，保留不动: $conf"
  elif cat > "$conf" <<'NGINXCONF'
# ============================================================
# nginx 初始配置（由 install.sh 生成）
# 请按业务需要调整，或从原环境迁移 nginx.conf 与 conf.d/
# ============================================================
worker_processes  auto;
worker_rlimit_nofile  65535;      # 避免 worker_connections 超过 nofile 限制的告警
error_log  __PREFIX__/logs/error.log  warn;
pid        __PREFIX__/logs/nginx.pid;

events {
    worker_connections  10240;
}

http {
    __MIME_INCLUDE__
    default_type  application/octet-stream;

    log_format  main  '$remote_addr - $remote_user [$time_local] "$request" '
                      '$status $body_bytes_sent "$http_referer" '
                      '"$http_user_agent" "$http_x_forwarded_for"';

    access_log  __PREFIX__/logs/access.log  main;

    sendfile           on;
    keepalive_timeout  65;
    client_max_body_size 100m;

    # 站点配置建议放到 conf.d/ 下，再取消下面这行注释
    # include __PREFIX__/conf/conf.d/*.conf;

    server {
        listen       80 default_server;
        server_name  _;
        location / {
            root   __PREFIX__/html;
            index  index.html index.htm;
        }
    }
}
NGINXCONF
  then
    # mime.types 随包附带；若确实不存在则注释掉 include，避免启动即失败
    if [ -f "${prefix}/conf/mime.types" ]; then
      mime_line='include       mime.types;'
    else
      mime_line='# include mime.types;   # 本机缺少该文件，可自行放置到 conf/ 后取消注释'
    fi
    sed -i \
      -e "s|__PREFIX__|${prefix}|g" \
      -e "s|__MIME_INCLUDE__|${mime_line}|" \
      "$conf" 2>/dev/null || true
    info "  ✓ 已生成初始配置: $conf"
    warn "    请按业务需要调整；如为迁移场景，请用原环境配置覆盖该文件"
  else
    warn "  ! 初始配置生成失败（请检查权限）: $conf"
  fi

  # 3) 全局命令软链接（不覆盖已存在的真实文件，避免盖掉系统自带 nginx）
  if [ -L "$glink" ]; then
    if ln -sfn "$sbin" "$glink" 2>/dev/null; then
      info "  ✓ 全局命令已更新: $glink -> $sbin"
    else
      warn "  ! 全局命令更新失败（请检查权限）: $glink"
    fi
  elif [ -e "$glink" ]; then
    warn "  ! $glink 已存在且不是软链接（可能是系统自带），跳过创建"
  else
    if ln -s "$sbin" "$glink" 2>/dev/null; then
      info "  ✓ 全局命令已创建: $glink -> $sbin"
    else
      warn "  ! 全局命令创建失败（请检查权限）: $glink"
    fi
  fi

  # 4) systemd 服务（仅当系统使用 systemd 且服务文件不存在时）
  local unit="/usr/lib/systemd/system/${svcname}.service"
  if ! command -v systemctl >/dev/null 2>&1 || [ ! -d /run/systemd/system ]; then
    warn "  ! 未检测到 systemd，跳过服务注册（可手动执行 $sbin 启动）"
  elif [ -f "$unit" ]; then
    info "  ✓ 服务已存在，保留不动: $unit"
    info "    如需生效请执行: systemctl daemon-reload"
  else
    # 注意：单元文件里 $MAINPID 需保持字面量，故用单引号参数传给 printf
    if printf '%s\n' \
      '[Unit]' \
      "Description=${desc}" \
      'Documentation=http://nginx.org/en/docs/' \
      'After=network-online.target remote-fs.target nss-lookup.target' \
      'Wants=network-online.target' \
      '' \
      '[Service]' \
      'Type=forking' \
      "PIDFile=${pidp}" \
      "ExecStartPre=${sbin} -t -c ${conf}" \
      "ExecStart=${sbin} -c ${conf}" \
      'ExecReload=/bin/kill -s HUP $MAINPID' \
      'ExecStop=/bin/kill -s TERM $MAINPID' \
      'KillSignal=SIGQUIT' \
      'TimeoutStopSec=5' \
      'PrivateTmp=true' \
      'LimitNOFILE=65535' \
      '' \
      '[Install]' \
      'WantedBy=multi-user.target' \
      > "$unit" 2>/dev/null; then
      systemctl daemon-reload >/dev/null 2>&1 || true
      info "  ✓ systemd 服务已创建: $unit"
      info "    启用并启动: systemctl enable --now ${svcname}"
    else
      warn "  ! 服务文件写入失败（请检查权限）: $unit"
    fi
  fi
}

# 读取已安装二进制版本：installed_ver <bin> [rt_root]
installed_ver() {
  local bin="$1" rt="${2:-}" out=""
  [ -x "$bin" ] || return 1
  if [ -n "$rt" ] && [ -d "$rt/luajit/lib" ]; then
    out="$(LD_LIBRARY_PATH="$rt/luajit/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$bin" -v 2>&1 || true)"
  else
    out="$("$bin" -v 2>&1 || true)"
  fi
  # 形如 "nginx version: nginx/1.30.4" 或 "nginx version: openresty/1.25.3.2"
  printf '%s\n' "$out" | sed -n 's|.*/\([0-9][0-9.]*\).*|\1|p' | head -n1
}

confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  if [ ! -t 0 ]; then
    die "非交互环境请显式加 -y 确认执行（或先用 -n 预演）"
  fi
  printf '%s [y/N] ' "$1"
  read -r ans </dev/tty || ans=""
  case "$ans" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# ---------- 入口参数 ----------
while [ $# -gt 0 ]; do
  case "$1" in
    -d|--dir)      PKG_DIR="$2"; shift 2 ;;
    -f|--file)     ONLY_FILE="$2"; shift 2 ;;
    -t|--type)     ONLY_TYPE="$2"; shift 2 ;;
    -p|--prefix)   FORCE_PREFIX="$2"; shift 2 ;;
    -y|--yes)      ASSUME_YES=1; shift ;;
    -n|--dry-run)  DRY_RUN=1; shift ;;
    -l|--list)     LIST_ONLY=1; shift ;;
    --force)       ALLOW_FORCE=1; shift ;;
    --no-restart)  NO_RESTART=1; shift ;;
    --no-setup)    NO_SETUP=1; shift ;;
    --init)        INIT_ONLY=1; shift ;;
    -h|--help)     usage ;;
    *)             die "未知参数: $1（用 -h 查看帮助）" ;;
  esac
done

[ "$(id -u)" = "0" ] || [ "${INSTALL_SH_ALLOW_NONROOT:-0}" = "1" ] || {
  # 只有真正执行安装/更新才需要 root；-l / -n 只读操作不需要
  if [ "$LIST_ONLY" = 1 ] || [ "$DRY_RUN" = 1 ]; then
    warn "当前非 root，仅执行只读操作（-l/-n）"
  else
    die "需要 root 权限（安装路径在 /etc、/usr/local 下），请用 sudo 执行"
  fi
}

ARCH="$(detect_arch)"
[ "$ARCH" != "unknown" ] || die "不支持的本机架构: $(uname -m)（仅支持 x86_64 / aarch64）"

# ---------- 1. 收集候选包 ----------
step "1/6 扫描离线包"

# 运行环境信息（便于快速定位依赖不匹配问题）
OS_NAME="$(cat /etc/redhat-release 2>/dev/null | head -n1 || true)"
if [ -z "$OS_NAME" ]; then
  OS_NAME="$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"' || true)"
fi
[ -n "$OS_NAME" ] || OS_NAME="unknown"
OPENSSL_VER="$(openssl version 2>/dev/null || echo '未安装')"
HAS_SSL10="否"
if [ -e /usr/lib64/libssl.so.10 ] || [ -e /lib64/libssl.so.10 ]; then HAS_SSL10="是"; fi
printf '  运行环境: %s\n' "$OS_NAME"
printf '  架构    : %s | OpenSSL: %s | libssl.so.10: %s\n' "$ARCH" "$OPENSSL_VER" "$HAS_SSL10"
[ "$HAS_SSL10" = "否" ] && warn "本机无 libssl.so.10：若使用动态链接系统 OpenSSL 的包，将在启动时失败（脚本会在替换前拦截）"

SCAN_DIRS=()
[ -n "$PKG_DIR" ] && SCAN_DIRS+=("$PKG_DIR")
SCAN_DIRS+=("$WORK_DIR")
[ "$SELF_DIR" != "$WORK_DIR" ] && SCAN_DIRS+=("$SELF_DIR")

CANDIDATES=""   # 每行: 类型|版本|架构|绝对路径
for d in "${SCAN_DIRS[@]}"; do
  [ -d "$d" ] || continue
  for f in "$d"/*.tar.gz; do
    [ -f "$f" ] || continue
    base="$(basename "$f")"
    [ -n "$ONLY_FILE" ] && [ "$base" != "$ONLY_FILE" ] && continue
    parsed="$(parse_pkg_name "$base" || true)"
    [ -n "$parsed" ] || continue
    IFS='|' read -r t v a <<<"$parsed"
    [ -n "$ONLY_TYPE" ] && [ "$t" != "$ONLY_TYPE" ] && continue
    CANDIDATES="${CANDIDATES}${t}|${v}|${a}|${f}"$'\n'
  done
done
CANDIDATES="$(printf '%s' "$CANDIDATES" | sed '/^$/d' | sort -u)"

if [ -z "$CANDIDATES" ]; then
  suffix=""
  [ "$ARCH" = "aarch64" ] && suffix="-arm64"
  error "当前目录未找到可识别的离线包"
  info  "请把 Release 附件与本脚本放在同一目录，例如（本机架构 ${ARCH}）："
  info  "    nginx-1.30.4-std${suffix}.tar.gz"
  info  "    openresty-1.25.3.2${suffix}.tar.gz"
  exit 1
fi

# 首次展示全部识别结果
printf '  本机架构: %s\n' "$ARCH"
printf '  %-12s %-12s %-10s %s\n' "类型" "版本" "架构" "文件"
while IFS='|' read -r t v a f; do
  [ -n "$t" ] || continue
  mark=""
  [ "$a" = "$ARCH" ] && mark=" ✓" || mark=" ✗(架构不符)"
  printf '  %-12s %-12s %-10s %s%s\n' "$t" "$v" "$a" "$(basename "$f")" "$mark"
done <<<"$CANDIDATES"

if [ "$LIST_ONLY" = 1 ]; then
  echo
  info "仅列出（-l），未执行任何操作"
  exit 0
fi

# ---------- 2. 过滤架构 + 每种类型取最高版本 ----------
step "2/6 选择待处理包"
SELECTED=""
for t in $(printf '%s\n' "$CANDIDATES" | cut -d'|' -f1 | sort -u); do
  best_v=""; best_f=""; best_a=""
  while IFS='|' read -r ct cv ca cf; do
    [ "$ct" = "$t" ] || continue
    # 架构必须与包文件名一致，且与本机一致
    if [ "$ca" != "$ARCH" ]; then
      warn "跳过 $ct $cv（包架构 $ca ≠ 本机 $ARCH）：$(basename "$cf")"
      continue
    fi
    if [ -z "$best_v" ] || version_gt "$cv" "$best_v"; then
      best_v="$cv"; best_f="$cf"; best_a="$ca"
    fi
  done <<<"$CANDIDATES"
  [ -n "$best_v" ] && SELECTED="${SELECTED}${t}|${best_v}|${best_a}|${best_f}"$'\n'
done
SELECTED="$(printf '%s' "$SELECTED" | sed '/^$/d')"

[ -n "$SELECTED" ] || die "没有与本机架构（$ARCH）匹配的包；arm64 机器请使用文件名带 -arm64 的包"

# ---------- 3. 解压并解析每个包 ----------
step "3/6 解析包内容"
TMP_DIR="$(mktemp -d /tmp/nginx-install.XXXXXX)"
PLANS=""   # 每行: 类型|版本|架构|包文件|prefix|sbin_path|pid_path|状态

# -p 是全局覆盖：多个包共用同一 prefix 会互相干扰，给出提示
if [ -n "$FORCE_PREFIX" ]; then
  pkg_cnt="$(printf '%s\n' "$SELECTED" | grep -c . || true)"
  if [ "${pkg_cnt:-0}" -gt 1 ]; then
    warn "-p/--prefix 会应用到全部 ${pkg_cnt} 个包（可能造成路径冲突）；"
    warn "  如需分别指定，请配合 -f/--file 逐个包执行"
  fi
fi

while IFS='|' read -r t v a f; do
  [ -n "$t" ] || continue
  info "解析 $(basename "$f")"
  exdir="$TMP_DIR/${t}-${v}-${a}"
  mkdir -p "$exdir"
  if ! tar xzf "$f" -C "$exdir" 2>/dev/null; then
    warn "  解压失败，跳过"
    continue
  fi
  inner="$(find "$exdir" -mindepth 1 -maxdepth 1 -type d | head -n1)"
  [ -n "$inner" ] || { warn "  包内未找到目录，跳过"; continue; }
  [ -f "$inner/nginx" ] || { warn "  包内缺少 nginx 二进制，跳过"; continue; }

  # 架构二次校验（以包内 ARCH.txt 为准）
  if [ -f "$inner/ARCH.txt" ]; then
    pkg_arch="$(tr -d ' \r\n' < "$inner/ARCH.txt")"
    if [ "$pkg_arch" != "$ARCH" ]; then
      warn "  包内 ARCH.txt=$pkg_arch 与本机 $ARCH 不一致，跳过"
      continue
    fi
    info "  ✓ 架构校验通过（ARCH.txt=$pkg_arch）"
  else
    warn "  包内无 ARCH.txt，跳过架构二次校验"
  fi

  # 动态库依赖预检（对包内二进制检查，不触碰现网任何文件）
  dep_miss="$(missing_libs "$inner/nginx" "$inner")"
  if [ -n "$dep_miss" ]; then
    warn "  依赖预检发现缺失动态库（装上也无法启动）："
    printf '%s\n' "$dep_miss" | sed 's/^/      /' >&2
    dep_hint "$dep_miss"
  else
    info "  ✓ 依赖预检通过（动态库齐全）"
  fi

  # 从 nginx-V.txt 解析安装路径
  vfile="$inner/nginx-V.txt"
  prefix="$(extract_arg "$vfile" prefix || true)"
  sbin="$(extract_arg "$vfile" sbin-path || true)"
  pidp="$(extract_arg "$vfile" pid-path || true)"
  [ -n "$FORCE_PREFIX" ] && prefix="$FORCE_PREFIX"
  [ -n "$prefix" ] || prefix="/etc/nginx"
  [ -n "$sbin" ] || sbin="${prefix}/sbin/nginx"
  [ -n "$FORCE_PREFIX" ] && sbin="${prefix}/sbin/nginx"
  [ -n "$pidp" ] || pidp="${prefix}/logs/nginx.pid"

  # 已安装版本
  rt_root="$(dirname "$prefix")"
  cur="$(installed_ver "$sbin" "$rt_root" || true)"

  if [ -n "$dep_miss" ]; then
    state="依赖缺失"
  elif [ -z "$cur" ]; then
    state="安装"
  elif version_gt "$v" "$cur"; then
    state="更新"
  elif [ "$v" = "$cur" ]; then
    state="已是该版本"
  else
    state="降级"
  fi

  printf '  %-10s 当前:%-12s 目标:%-12s prefix:%-28s -> %s\n' \
    "$t" "${cur:-无}" "$v" "$prefix" "$state"
  PLANS="${PLANS}${t}|${v}|${a}|${f}|${prefix}|${sbin}|${pidp}|${state}|${inner}"$'\n'
done <<<"$SELECTED"

PLANS="$(printf '%s' "$PLANS" | sed '/^$/d')"
[ -n "$PLANS" ] || die "没有可执行的安装/更新项"

# ---------- 4. 决策 ----------
step "4/6 安装计划"
TODO=""
BLOCK_COUNT=0
while IFS='|' read -r t v a f prefix sbin pidp state inner; do
  [ -n "$t" ] || continue
  case "$state" in
    依赖缺失)
      error "  ✗ ${t} ${v}：本机缺少运行所需动态库，已跳过（未改动任何现有文件）"
      printf '        修复建议见上方「依赖预检」输出。\n' >&2
      BLOCK_COUNT=$((BLOCK_COUNT + 1))
      ;;
    安装|更新)
      printf '  ✓ %-10s %s -> %s（%s）\n' "$t" "$v" "$sbin" "$state"
      TODO="${TODO}${t}|${v}|${a}|${f}|${prefix}|${sbin}|${pidp}|${state}|${inner}"$'\n'
      ;;
    已是该版本)
      if [ "$ALLOW_FORCE" = 1 ]; then
        printf '  ✓ %-10s %s -> %s（同版本重装，--force）\n' "$t" "$v" "$sbin"
        TODO="${TODO}${t}|${v}|${a}|${f}|${prefix}|${sbin}|${pidp}|重装|${inner}"$'\n'
      else
        printf '  - %-10s %s 已是该版本，跳过（要强制重装加 --force）\n' "$t" "$v"
      fi
      ;;
    降级)
      if [ "$ALLOW_FORCE" = 1 ]; then
        warn "  降级 ${t}: 包内 ${v} 低于已安装版本，--force 已允许执行"
        TODO="${TODO}${t}|${v}|${a}|${f}|${prefix}|${sbin}|${pidp}|降级|${inner}"$'\n'
      else
        warn "  跳过降级 ${t} ${v}（如需降级请加 --force）"
      fi
      ;;
  esac
done <<<"$PLANS"
TODO="$(printf '%s' "$TODO" | sed '/^$/d')"

# --init：只做系统初始化（配置目录 / 初始配置 / 全局命令 / systemd 服务），不触碰二进制
# 适用：二进制已就位（或已是最新），仅缺少配置/服务注册的环境
if [ "$INIT_ONLY" = 1 ]; then
  step "系统初始化（--init，不修改二进制）"
  while IFS='|' read -r t v a f prefix sbin pidp state inner; do
    [ -n "$t" ] || continue
    if [ ! -x "$sbin" ]; then
      warn "跳过 ${t}：目标二进制不存在（$sbin），请先正常安装一次"
      continue
    fi
    setup_system "$t" "$prefix" "$sbin" "$pidp" "$inner"
  done <<<"$PLANS"
  echo
  info "初始化完成。启动方式："
  info "  systemd:  systemctl enable --now nginx   （OpenResty 为 openresty）"
  info "  手动:     ${sbin:-/etc/nginx/sbin/nginx} -c <prefix>/conf/nginx.conf"
  exit 0
fi

if [ -z "$TODO" ]; then
  if [ "${BLOCK_COUNT:-0}" -gt 0 ]; then
    error "没有可执行的项：${BLOCK_COUNT} 个包因「依赖缺失」被跳过（请先补齐动态库后重试）"
    exit 1
  fi
  info "无需任何操作（所有包均为已安装版本）"
  exit 0
fi

if [ "$DRY_RUN" = 1 ]; then
  echo
  info "预演模式（-n）：以上计划不会被执行"
  exit 0
fi

confirm "确认执行以上 $(printf '%s\n' "$TODO" | grep -c .) 项操作？" || { info "已取消"; exit 0; }

# ---------- 5. 执行 ----------
step "5/6 执行安装/更新"
TS="$(date +%Y%m%d_%H%M%S)"
RC=0

while IFS='|' read -r t v a f prefix sbin pidp state inner; do
  [ -n "$t" ] || continue
  printf '\n--- %s %s（%s）---\n' "$t" "$v" "$state"

  # 目录准备
  mkdir -p "$(dirname "$sbin")" "${prefix}/logs" "${prefix}/conf" 2>/dev/null || true

  # 备份旧二进制
  if [ -x "$sbin" ]; then
    bak="${sbin}.bak.${TS}"
    cp -p "$sbin" "$bak"
    info "已备份旧二进制 -> $bak"
  fi

  # 替换二进制
  install -m 0755 "$inner/nginx" "$sbin"
  info "已安装: $sbin"

  # OpenResty：首次安装补齐运行时目录（已存在则不覆盖）
  if [ "$t" = "openresty" ]; then
    rt_root="$(dirname "$prefix")"
    for d in luajit lualib site; do
      if [ -d "$inner/$d" ]; then
        if [ -d "$rt_root/$d" ]; then
          info "运行时目录已存在，保留不动: $rt_root/$d"
        else
          cp -a "$inner/$d" "$rt_root/" && info "已补齐运行时目录: $rt_root/$d"
        fi
      fi
    done
  fi

  # 系统初始化（幂等）：补齐 conf/logs 目录、初始配置、全局命令、systemd 服务
  # 必须放在 nginx -t 之前：首次安装时正是它生成 conf/nginx.conf，否则 -t 必然失败
  if [ "$NO_SETUP" = 1 ]; then
    warn "已指定 --no-setup：跳过配置目录/全局命令/systemd 服务初始化"
  else
    setup_system "$t" "$prefix" "$sbin" "$pidp" "$inner"
  fi

  # 配置校验
  rt_root="$(dirname "$prefix")"
  if ! LD_LIBRARY_PATH="${rt_root}/luajit/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$sbin" -t >/tmp/nginx-t.$$ 2>&1; then
    error "配置校验失败（$sbin -t）："
    cat /tmp/nginx-t.$$ >&2 || true
    rm -f /tmp/nginx-t.$$
    if [ -x "${sbin}.bak.${TS}" ]; then
      cp -p "${sbin}.bak.${TS}" "$sbin"
      warn "已自动回滚二进制（配置错误请先修复后再执行）"
    fi
    RC=1
    continue
  fi
  rm -f /tmp/nginx-t.$$
  info "配置校验通过（$sbin -t）"

  # 平滑升级
  if [ "$NO_RESTART" = 1 ]; then
    warn "已指定 --no-restart：新二进制已就位，请自行重启/热升级生效"
    continue
  fi

  if [ ! -f "$pidp" ]; then
    info "未检测到运行中的实例（$pidp 不存在），跳过热升级"
    [ "$state" = "安装" ] && info "首次安装完成，启动命令: $sbin -c ${prefix}/conf/nginx.conf"
    continue
  fi

  pid="$(cat "$pidp" 2>/dev/null | tr -d ' \r\n' || true)"
  if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
    warn "pid 文件存在但进程无效（$pidp -> ${pid:-空}），跳过热升级"
    continue
  fi

  info "检测到运行实例 PID=$pid，执行平滑升级（USR2 → WINCH → QUIT）"
  kill -USR2 "$pid"

  ok=0
  for _ in $(seq 1 15); do
    [ -f "${pidp}.oldbin" ] && { ok=1; break; }
    sleep 1
  done

  if [ "$ok" != 1 ]; then
    error "新 master 未启动成功（未见 ${pidp}.oldbin）"
    warn  "回滚方法：$sbin.bak.${TS} 覆盖回 $sbin 后执行 $sbin -t && kill -HUP $pid"
    RC=1
    continue
  fi

  sleep 2
  oldpid="$(cat "${pidp}.oldbin" 2>/dev/null | tr -d ' \r\n' || true)"
  if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
    kill -WINCH "$oldpid" && info "旧 worker 已优雅退出（WINCH -> $oldpid）"
    sleep 2
    kill -QUIT "$oldpid" && info "旧 master 已退出（QUIT -> $oldpid）"
  fi

  newver="$(installed_ver "$sbin" "$rt_root" || true)"
  info "平滑升级完成，当前运行版本: ${newver:-未知}"
done <<<"$TODO"

# ---------- 6. 结果 ----------
step "6/6 结果"
if [ "$RC" = 0 ]; then
  info "全部完成 ✓"
  printf '  查看版本: %s\n' "$(printf '%s' "$TODO" | head -n1 | cut -d'|' -f6) -v"
  printf '  回滚方法: 复制同目录下的 nginx.bak.%s 覆盖回原二进制后执行 nginx -t && kill -HUP <pid>\n' "$TS"
else
  error "部分操作失败，请查看上方日志"
fi
exit "$RC"
