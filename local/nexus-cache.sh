#!/bin/sh
# Fills the host-wide Nexus archive cache (volume mounted at /cache, served by local/compose.artifacts.yml): one
# download per version for all labs. Not Task: it runs inside the container that holds the volume (the tools image:
# curl, which follows the proxy variables), under a flock that parallel lab:up calls of other checkouts share, with a
# resume loop and a checksum before the file is published.
# Usage: nexus-cache.sh <nexus version>; NEXUS_CACHE_SOURCE overrides the download directory (a mirror, a test),
# NEXUS_CACHE_DEADLINE the seconds to keep trying (3600). Exits non-zero when it cannot publish a verified archive.
set -eu
echo "${1:-}" | grep -qxE '[0-9][0-9.-]*' || { echo "Not a Nexus version: '${1:-}'." >&2; exit 1; }
name=nexus-$1-linux-x86_64.tar.gz
url=${NEXUS_CACHE_SOURCE:-https://download.sonatype.com/nexus/3}/$name
dir=/cache/nexus
file=$dir/$name part=/cache/partial/$name
mkdir -p "$dir" /cache/partial
chmod 700 /cache/partial # the server is not root: only published files can be fetched
exec 9>"/cache/partial/$name.lock"
flock -n 9 || { echo "waiting for another lab:up that downloads $name"; flock 9; }
# The checksum that Sonatype publishes now, so a version that was published again is downloaded again.
sha='' try=1
while :; do
    sha=$(curl -fsSL --connect-timeout 30 --max-time 60 "$url.sha256" | cut -c1-64) || sha=
    echo "$sha" | grep -qxE '[0-9a-f]{64}' && break
    sha=
    [ "$try" -lt 3 ] || break
    try=$((try + 1))
    sleep 5
done
holds() { echo "$1  $2" | sha256sum -c --status 2>/dev/null; }
if [ -s "$file" ]; then
    # Without the published checksum (upstream unreachable), the one stored with the file decides.
    if holds "${sha:-$(cat "$file.sha256" 2>/dev/null)}" "$file"; then
        [ -n "$sha" ] || echo "Cannot get $url.sha256; using the file that was verified when it was stored." >&2
        echo "cached   $name"
        exit 0
    fi
    echo "$name in the cache does not match its checksum; removed, downloading again."
    rm -f "$file" "$file.sha256"
fi
[ -n "$sha" ] ||
    { echo "Cannot get the SHA-256 of $url (wrong nexus_version or download.sonatype.com unreachable)." >&2; exit 1; }
deadline=$(($(date +%s) + ${NEXUS_CACHE_DEADLINE:-3600}))
echo "download $name (once per Docker host, about 500 MB)"
# curl -C - continues the partial file of an interrupted run; a complete one only needs the check below. A partial file
# that is not shorter than the archive and does not match gets 416 (a server without ranges: exit 33): it is removed
# and downloaded again. Other failures keep it, so an unreachable upstream does not throw away what is already there.
until holds "$sha" "$part"; do
    rc=0
    code=$(curl -fsSL -C - --connect-timeout 30 --speed-limit 1 --speed-time 60 -o "$part" -w '%{http_code}' "$url") ||
        rc=$?
    if [ "$code" = 416 ] || [ "$rc" = 33 ]; then
        echo "removed the stale partial file"
        rm -f "$part"
    elif [ "$rc" = 0 ]; then
        break
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
        echo "Download of $url did not finish before its deadline; run the task again to continue it." >&2
        exit 1
    fi
    echo "interrupted at $(stat -c %s "$part" 2>/dev/null || echo 0) bytes; continuing in 5 s"
    sleep 5
done
if ! holds "$sha" "$part"; then
    echo "$name is $(sha256sum "$part" | cut -c1-64), the published SHA-256 is $sha; removed." >&2
    rm -f "$part"
    exit 1
fi
chmod 644 "$part"
echo "$sha" >"$file.sha256"
mv "$part" "$file"
echo "stored   $name"
