# uptime-kuma-freebsd

自动把上游 [Uptime Kuma](https://github.com/louislam/uptime-kuma) 的最新稳定版编译成 FreeBSD 14 amd64 包，供 serv00 部署使用。

## 为什么

FreeBSD ports 里有官方 port `net-mgmt/uptime-kuma`，但维护者更新 port 通常比上游发版晚约一周，二进制包（pkg.freebsd.org）还要再等构建队列。本仓库借用官方 port 的构建配方，在上游发版后自行编译，不等维护者、不等官方包。

## 怎么工作

1. GitHub Actions 每天两次检查上游最新稳定版（过滤 beta/prerelease）
2. 有新版且本仓库还没有对应 Release 时，在 FreeBSD 14.3 VM（[vmactions/freebsd-vm](https://github.com/vmactions/freebsd-vm)）里：
   - 稀疏克隆最新 ports 树，取 `net-mgmt/uptime-kuma` port
   - 若 port 版本落后上游，把 `DISTVERSION` 改到上游版本，按 port Makefile 里 `_tarball` 的方法自己生成离线 npm-cache，并拉上游 `dist.tar.gz`
   - `make package` 编出 `.pkg`
3. 包和 sha256 发到本仓库 Release（`v<版本>`）
4. serv00 侧 `serv00/upgrade.sh` 每天 cron 检查本仓库最新 Release，下载、校验、换 app 目录、重启、验证，失败自动回滚。数据目录不动。

每次构建都拉最新 ports 树，维护者更新配方后自动用新配方；某次上游改动导致 patch 打不上时构建失败、停在旧版，等 port 修好后自动恢复。

## 手动触发

Actions → Build Uptime Kuma FreeBSD package → Run workflow，可指定版本、可强制重编。
