#!/bin/sh
# Build Uptime Kuma FreeBSD package inside a FreeBSD 14.3 VM (GitHub Actions).
# Borrows the official ports recipe (net-mgmt/uptime-kuma) but targets the
# upstream release version given as $1, generating the offline npm cache
# ourselves when the port has not caught up yet.
set -eu

VER="$1"
WS="$PWD"
PORT=/usr/ports/net-mgmt/uptime-kuma

echo "=== Target version: $VER"
freebsd-version
uname -a

if [ ! -d "$PORT" ]; then
	echo "=== Fetching ports tree (sparse)"
	git clone --depth 1 --filter=blob:none --sparse https://git.FreeBSD.org/ports.git /usr/ports
	cd /usr/ports
	git sparse-checkout set Mk Templates Keywords \
		net-mgmt/uptime-kuma www/node24 www/npm devel/esbuild \
		devel/gmake lang/python312 devel/py-setuptools databases/sqlite3
fi

cd "$PORT"
PORTVER="$(make -V DISTVERSION)"
echo "=== Port DISTVERSION: $PORTVER"

if [ "$PORTVER" != "$VER" ]; then
	echo "=== Port is behind upstream; retargeting to $VER"
	sed -i '' "s/^DISTVERSION=.*/DISTVERSION=	$VER/" Makefile

	DISTDIR=/usr/ports/distfiles/uptime-kuma
	mkdir -p "$DISTDIR"
	TMP="$(mktemp -d)"

	echo "=== Generating npm cache tarball"
	fetch -o "$TMP/src.tar.gz" "https://github.com/louislam/uptime-kuma/archive/$VER.tar.gz"
	tar xf "$TMP/src.tar.gz" -C "$TMP"
	(cd "$TMP/uptime-kuma-$VER" && HOME="$TMP" npm_config_cache="$TMP/.npm" \
		npm ci --ignore-scripts --legacy-peer-deps --no-audit --no-fund)
	(cd "$TMP" && tar czf "$DISTDIR/uptime-kuma-npm-cache-$VER.tar.gz" .npm)

	echo "=== Fetching upstream dist.tar.gz"
	fetch -o "$DISTDIR/dist.tar.gz" \
		"https://github.com/louislam/uptime-kuma/releases/download/$VER/dist.tar.gz"

	echo "=== Regenerating distinfo"
	make makesum BATCH=yes ALLOW_UNSUPPORTED_SYSTEM=yes
	rm -rf "$TMP"
fi

echo "=== Building package"
make package BATCH=yes ALLOW_UNSUPPORTED_SYSTEM=yes

PKG="$(find "$PORT/work/pkg" -name 'uptime-kuma-*.pkg' | head -n 1)"
if [ -z "$PKG" ]; then
	echo "ERROR: package not found under $PORT/work/pkg" >&2
	find "$PORT/work" -name '*.pkg' >&2 || true
	exit 1
fi

mkdir -p "$WS/out"
cp "$PKG" "$WS/out/"
cd "$WS/out"
for f in *.pkg; do
	echo "$(sha256 -q "$f")  $f" > "$f.sha256"
done
ls -lh "$WS/out"
echo "=== Done: $(basename "$PKG")"
