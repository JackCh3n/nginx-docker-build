# Contributing to nginx-docker-build

Thanks for taking the time to contribute! 🎉

## Development workflow

1. **Fork** the repository and create a feature branch:
   ```bash
   git checkout -b feat/your-feature
   ```
2. **Make your changes** — keep them focused and well-documented.
3. **Syntax-check** shell scripts:
   ```bash
   bash -n build-nginx.sh
   bash -n build.sh
   ```
4. **Test locally** if you have Docker:
   ```bash
   docker build -t nginx-builder:centos7.6 .
   docker run --rm -v "$PWD/dist:/opt/dist" nginx-builder:centos7.6 --variant standard
   ```
5. **Commit** with a clear message and open a **Pull Request**.

## Versioning conventions

- **Mainline** (`main`/`master`): rolling changes, published to the `latest` release automatically.
- **Stable** (`vNginx-*`, `vOpenResty-*` tags): frozen releases for production use.
- When bumping default versions, update **all** of: `build-nginx.sh`, `.github/workflows/build.yml`, `.cnb.yml`, and `README.md`.

## CI notes

- GitHub Actions and CNB pipelines must stay in sync — change both `.github/workflows/build.yml` and `.cnb.yml` together.
- Release titles must be **English**; notes use `--notes-file` (plain `\n` in `--notes` is treated literally).

## Reporting issues

Open an issue with:
- Your environment (OS, Docker version, CI platform)
- The exact command that failed
- Full error output (log snippet)

Thank you for helping make this project better!
