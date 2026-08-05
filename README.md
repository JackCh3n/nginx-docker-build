<div align="center">

# nginx-docker-build

**Build nginx / OpenResty binaries in a Docker-simulated CentOS 7.6.1810 environment for zero-downtime upgrades**

[![GitHub Actions](https://img.shields.io/github/actions/workflow/status/JackCh3n/nginx-docker-build/build.yml?label=build&logo=github)](https://github.com/JackCh3n/nginx-docker-build/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/JackCh3n/nginx-docker-build?label=release&sort=semver)](https://github.com/JackCh3n/nginx-docker-build/releases)
[![License](https://img.shields.io/github/license/JackCh3n/nginx-docker-build)](LICENSE)
[![CentOS](https://img.shields.io/badge/CentOS-7.6.1810-blue)](https://hub.docker.com/_/centos)

</div>

---

## Overview

Production environments often run **CentOS 7.6 servers with different nginx layouts**:

| Server type | `nginx -t` output | Installation |
|---|---|---|
| Type A | `/etc/nginx/conf/nginx.conf` | Standard nginx (`--prefix=/etc/nginx`) |
| Type B | `/usr/local/openresty/nginx/conf/nginx.conf` | OpenResty (`--prefix=/usr/local/openresty`) |

A zero-downtime upgrade (`kill -USR2`) requires the new binary to be compiled with the **same `prefix` / `conf-path`** as the running instance — otherwise the new process cannot read the same config, logs, and pid files. This project builds **per-path binaries** inside a Docker container that exactly mirrors the production toolchain (glibc 2.17 / gcc 4.8.5 / OpenSSL 1.0.2k-fips), so the artifacts are drop-in compatible.

## Features

- 🐳 **Docker-simulated CentOS 7.6.1810** build environment (official `centos:7.6.1810` image + EOL vault repo fix)
- 🧩 **Parameterized builds** — pass `--prefix`, `--conf-path`, versions at build time (CLI args or env vars)
- ☁️ **Dual cloud CI** — GitHub Actions + CNB (cnb.cool) pipelines, no local Docker needed
- 🏷️ **Mainline vs Stable release semantics** — `latest` rolling release on branch push; `vNginx-*` / `vOpenResty-*` git tags for fixed stable releases
- 🔒 **OpenSSL 3.x support** — statically link OpenSSL 3.5.7 (LTS) to build the latest OpenResty 1.31.x on CentOS 7
- 📦 **Self-contained OpenResty packages** — include `luajit/` `lualib/` `site/` runtime directories
- ✅ **Verified by smoke tests** on a real CentOS 7.9 server (`-t` path match + HTTP 200)

## Repository layout

```
.
├── Dockerfile                     # CentOS 7.6.1810 + compile deps (EOL repo fixed)
├── build-nginx.sh                 # Parameterized in-container build script (core)
├── build.sh                       # Local one-shot build entry (if you have Docker)
├── .github/workflows/build.yml    # GitHub Actions pipeline
├── .cnb.yml                       # CNB (cnb.cool) pipeline
├── dist/                          # Build output directory
└── LICENSE                        # MIT
```

## Quick start

### Option 1: Cloud CI (recommended, no local Docker)

If your local/office network cannot reach Docker Hub, use cloud CI — build nodes fetch `centos:7.6.1810` directly.

- **CNB (cnb.cool)**: push to `main`/`master` auto-builds both binaries into the `latest` release.
- **GitHub Actions**: push to `main` auto-builds; the **Run workflow** button lets you input any `prefix` / `conf-path` / version.

> ⚠️ Binaries **must** be compiled inside this repo's Dockerfile (CentOS 7.6 container) — building directly on an Ubuntu runner links glibc 2.35+, which cannot run on CentOS 7.6 (glibc 2.17).

### Option 2: Local Docker build

```bash
# 1. Build the image
docker build -t nginx-builder:centos7.6 .

# 2a. Build standard nginx (Type A)
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant standard \
  --prefix /etc/nginx \
  --conf-path /etc/nginx/conf/nginx.conf \
  --nginx-version 1.30.4

# 2b. Build OpenResty (Type B)
docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 \
  --variant openresty \
  --openresty-version 1.25.3.2

# 2c. Env-var alternative
docker run --rm -v "$PWD/dist:/opt/dist" \
  -e NGINX_PREFIX=/usr/local/nginx \
  -e NGINX_CONF_PATH=/usr/local/nginx/conf/nginx.conf \
  nginx-builder:centos7.6 --variant standard
```

## Build parameters

| CLI flag | Env var | Default | Description |
|---|---|---|---|
| `--variant` | `NGINX_VARIANT` | `standard` | `standard` \| `openresty` |
| `--prefix` | `NGINX_PREFIX` | `/etc/nginx` | nginx install prefix (standard only) |
| `--conf-path` | `NGINX_CONF_PATH` | `$prefix/conf/nginx.conf` | config file path (standard only) |
| `--nginx-version` | `NGINX_VERSION` | `1.30.4` | nginx version |
| `--openresty-version` | `OPENRESTY_VERSION` | `1.25.3.2` | OpenResty version |
| `--openssl-version` | `OPENSSL_VERSION` | *(empty)* | static-link this OpenSSL source (e.g. `3.5.7`) |
| `--output` | `OUTPUT_DIR` | `/opt/dist` | artifact output dir |
| `--jobs` | `NGINX_JOBS` | `nproc` | parallel compile jobs |

## Release semantics: mainline vs stable

| Trigger | Scene | Builds | Release |
|---|---|---|---|
| push to `main` / `master` | **Mainline** | default pair (nginx + OpenResty) | `latest` (overwritten every push) |
| git tag `vNginx-x.y.z` | **Stable nginx** | that nginx version only | tag-named release (frozen) |
| git tag `vOpenResty-x.y.z` | **Stable OpenResty** | that OpenResty version only | tag-named release (frozen) |
| GitHub manual dispatch | any | per input | `vNginx-{v}` / `vOpenResty-{v}` |

```bash
# Publish a stable nginx 1.30.4
git tag vNginx-1.30.4 && git push --tags

# Publish a stable OpenResty 1.25.3.2
git tag vOpenResty-1.25.3.2 && git push --tags

# Update a stable release (same version, overwrite files)
git tag -f vNginx-1.30.4 && git push --force --tags
```

Stable-release assets can be re-uploaded (GitHub overwrites in place on re-tag).

## OpenSSL 3.x for modern OpenResty

Newer OpenResty (1.27+/1.29+/1.31+) lua modules reference **OpenSSL 1.1+ APIs** (`SSL_SESSION_is_resumable`, `SSL_get_client_random`, ...) that CentOS 7's bundled OpenSSL 1.0.2k lacks — linking fails. **Statically linking a modern OpenSSL fixes it** (verified):

```
✅ OpenResty 1.31.1.1 + OpenSSL 3.5.7 (LTS) compiled successfully in CentOS 7.6 container
```

Trigger via GitHub Actions manual run:

| Input | Value | Note |
|---|---|---|
| `openresty-version` | `1.31.1.1` | modern OpenResty |
| `openssl-version` | `3.5.7` | static-link OpenSSL 3.5 LTS (EOL 2030-04) |

**Caveats before production:**
- OpenSSL 3.x defaults to security level 2: TLS 1.0/1.1 disabled, SHA-1 cert chains rejected, weak DH rejected — legacy intranet clients may fail to connect.
- FIPS: OpenSSL 3.x uses the provider model (differs from `1.0.2k-fips`); evaluate against compliance requirements.
- If 3.5.x fails on CentOS 7, fall back to `3.0.21` (LTS).
- Extra perl modules (`IPC::Cmd`, `Time::Piece`, ...) are required to build OpenSSL 3.x and are already installed in the Dockerfile.

## Zero-downtime upgrade (production reference)

> Example for Type A (standard nginx, `--prefix=/etc/nginx`). Always back up first.

```bash
# 1. Back up the current binary
cp /etc/nginx/sbin/nginx /etc/nginx/sbin/nginx.bak.$(date +%Y%m%d)

# 2. Install the new binary
cp dist/nginx-1.30.4-std/nginx /etc/nginx/sbin/nginx.new

# 3. Validate config with the new binary (path must match this machine)
/etc/nginx/sbin/nginx.new -t

# 4. Rolling upgrade (USR2 spawns new master -> WINCH quits old workers -> QUIT old master)
kill -USR2 $(cat /etc/nginx/logs/nginx.pid)
sleep 2
kill -WINCH $(cat /etc/nginx/logs/nginx.pid.oldbin)
sleep 2
kill -QUIT $(cat /etc/nginx/logs/nginx.pid.oldbin)

# 5. Rollback if anything goes wrong
kill -HUP $(cat /etc/nginx/logs/nginx.pid.oldbin)   # old master restarts workers
kill -QUIT $(cat /etc/nginx/logs/nginx.pid)          # stop the new master
mv /etc/nginx/sbin/nginx.bak.20260701 /etc/nginx/sbin/nginx
```

## Compatibility & known issues

- Image = `centos:7.6.1810`, identical to production `CentOS Linux release 7.6.1810 (Core)` (glibc 2.17 / gcc 4.8.5 / libssl.so.10); artifacts also run on CentOS 7.9.
- pcre is statically linked; openssl/zlib use system libs (or a statically-linked OpenSSL when `--openssl-version` is set).
- Default modules: ssl, http2, stream, realip, stub_status, sub, addition, dav, flv, mp4, gzip_static, gunzip, slice, threads, file-aio. Append to `COMMON_CONFIGURE` in `build-nginx.sh` for more.
- **OpenResty version choice**:
  1. Default `1.25.3.2` — last stable release linking system OpenSSL 1.0.2 directly.
  2. Modern `1.31.1.1` + static OpenSSL 3.5.7 — evaluate TLS/FIPS compatibility first.
- OpenResty's lua-cjson needs C99; the build script patches generated Makefiles with `-std=gnu99` (gcc 4.8.5 defaults to C90).
- OpenResty packages ship `luajit/` `lualib/` `site/` so the tarball is a complete runtime; for in-place upgrades these already exist under `/usr/local/openresty/` — only replace `sbin/nginx`.
- **bash 4.2 quirks** (CentOS 7): avoid `"${VAR:-$(cmd)}"` and empty-array expansion under `set -u`; handled in `build-nginx.sh`.

## Smoke tests (verified)

Tested on a real CentOS 7.9 x86_64 server:

```
[1] standard nginx -V  ->  nginx/1.30.4, gcc 4.8.5 (Red Hat 4.8.5-44), OpenSSL 1.0.2k-fips
[2] OpenResty -V       ->  openresty/1.25.3.2, gcc 4.8.5, OpenSSL 1.0.2k-fips
[3] standard nginx -t  ->  /etc/nginx/conf/nginx.conf ... successful
[4] OpenResty -t       ->  /usr/local/openresty/nginx/conf/nginx.conf ... successful
[5] HTTP response      ->  nginx-std-ok | nginx-openresty-ok
```

## Contributing

Contributions are welcome! Please:

1. Fork the repo and create a feature branch.
2. Keep commits in a clear, descriptive style.
3. Run `bash -n build-nginx.sh` to syntax-check shell changes.
4. Open a pull request describing the change and any verification done.

## License

[MIT](LICENSE) © JackCh3n
