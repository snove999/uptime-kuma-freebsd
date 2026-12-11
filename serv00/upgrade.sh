#!/bin/sh
# Auto-upgrade Uptime Kuma on serv00 from snove999/uptime-kuma-freebsd releases.
# Runs daily from cron. Downloads the newest FreeBSD package, verifies sha256,
# swaps the app directory, restarts, verifies, rolls back on failure.
# Data directory (~/uptime-kuma-data) is never touched.
set -u

BASE=/usr/home/liuwen/uptime-kuma
REPO=snove999/uptime-kuma-freebsd
PORT=2566
LOG="$BASE/upgrade.log"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

# Single instance lock
if ! mkdir "$BASE/.upgrade.lock" 2>/dev/null; then
	log "another upgrade is running, skip"
	exit 0
fi
trap 'rmdir "$BASE/.upgrade.lock" 2>/dev/null' EXIT INT TERM

CUR="$(cat "$BASE/VERSION" 2>/dev/null || echo 0.0.0)"

TAG="$(/usr/local/bin/curl -s --max-time 30 "https://api.github.com/repos/$REPO/releases/latest" \
	| sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
if [ -z "$TAG" ]; then
	log "cannot fetch latest release tag (current $CUR)"
	exit 1
fi
VER="${TAG#v}"

if [ "$VER" = "$CUR" ]; then
	log "already at $CUR"
	exit 0
fi
NEWEST="$(printf '%s\n%s\n' "$CUR" "$VER" | sort -V | tail -n 1)"
if [ "$NEWEST" != "$VER" ]; then
	log "latest release $VER is not newer than current $CUR, skip"
	exit 0
fi

log "upgrading $CUR -> $VER"
PKG="uptime-kuma-$VER.pkg"
URL="https://github.com/$REPO/releases/download/$TAG"
TMP="$BASE/.upgrade.tmp"
rm -rf "$TMP"
mkdir -p "$TMP"

if ! /usr/local/bin/curl -sL --max-time 300 -o "$TMP/$PKG" "$URL/$PKG"; then
	log "download failed: $URL/$PKG"
	rm -rf "$TMP"
	exit 1
fi
if ! /usr/local/bin/curl -sL --max-time 60 -o "$TMP/$PKG.sha256" "$URL/$PKG.sha256"; then
	log "sha256 download failed"
	rm -rf "$TMP"
	exit 1
fi
WANT="$(awk '{print $1}' "$TMP/$PKG.sha256")"
GOT="$(sha256 -q "$TMP/$PKG")"
if [ "$WANT" != "$GOT" ]; then
	log "sha256 mismatch: want $WANT got $GOT"
	rm -rf "$TMP"
	exit 1
fi
log "download verified: $PKG"

cd "$TMP" || exit 1
if ! tar -xf "$PKG" '/usr/local/www/uptime-kuma'; then
	log "extract failed"
	rm -rf "$TMP"
	exit 1
fi
rm -rf "$BASE/app.new"
mv "$TMP/usr/local/www/uptime-kuma" "$BASE/app.new"
rm -rf "$TMP"
if [ ! -f "$BASE/app.new/server/server.js" ]; then
	log "extracted app missing server/server.js"
	rm -rf "$BASE/app.new"
	exit 1
fi

stop_kuma() {
	PID="$(sockstat -4 -l -P tcp -p "$PORT" 2>/dev/null | awk 'NR>1 {print $3; exit}')"
	if [ -n "$PID" ]; then
		kill "$PID" 2>/dev/null
		i=0
		while [ $i -lt 15 ]; do
			kill -0 "$PID" 2>/dev/null || break
			sleep 1
			i=$((i + 1))
		done
		kill -9 "$PID" 2>/dev/null
	fi
}

start_kuma() {
	cd "$BASE" && nohup ./start.sh >> kuma.log 2>&1 &
}

verify_kuma() {
	i=0
	while [ $i -lt 30 ]; do
		if /usr/local/bin/curl -s -o /dev/null --max-time 5 "http://127.0.0.1:$PORT/"; then
			return 0
		fi
		sleep 2
		i=$((i + 1))
	done
	return 1
}

stop_kuma
rm -rf "$BASE/app.old"
mv "$BASE/app" "$BASE/app.old"
mv "$BASE/app.new" "$BASE/app"
start_kuma

if verify_kuma; then
	echo "$VER" > "$BASE/VERSION"
	log "upgrade to $VER OK"
else
	log "new version failed to start, rolling back to $CUR"
	stop_kuma
	rm -rf "$BASE/app.failed"
	mv "$BASE/app" "$BASE/app.failed"
	mv "$BASE/app.old" "$BASE/app"
	start_kuma
	if verify_kuma; then
		log "rollback to $CUR OK (failed app kept in app.failed)"
	else
		log "ROLLBACK ALSO FAILED, manual intervention needed"
	fi
	exit 1
fi
