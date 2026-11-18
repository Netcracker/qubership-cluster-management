#!/bin/sh
# Fetches one image through the image cache (zot) so that it is synced from upstream before the labs ask for it.
# Runs in a container on the cache network (task lab:cache-warm): flock on a volume is the lock of the Docker host.
# Usage: cache-warm.sh <registry>/<repository>:<tag>
set -eu
ref=$1 reg=${1%%/*}
rest=${ref#*/} repo=$reg/${rest%:*} tag=${rest##*:}
cache=http://qcm-registry-cache:5000/v2/$repo
exec 9>/lock/warm
flock 9
# Cached already: the tag list is answered locally, a manifest request would ask the upstream registry again.
if wget -qO- "$cache/tags/list" 2>/dev/null | grep -q "\"$tag\""; then echo "cached   $ref"; exit 0; fi
accept='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
# The upstream may refuse for a while (429 behind a shared address; zot answers 503 for it and for an unreachable
# upstream): retry with a growing pause, at most WARM_RETRY_SECONDS per image. Anything else (404) is not retried.
deadline=$(($(date +%s) + ${WARM_RETRY_SECONDS:-120})) pause=5
while :; do
    if error=$(wget -qO /dev/null --header "Accept: $accept" "$cache/manifests/$tag" 2>&1); then echo "warmed   $ref"; exit 0; fi
    case $error in
    *'HTTP/1.1 429'* | *'HTTP/1.1 5'*) ;;
    *) echo "skipped  $ref (not available through the cache: $error)"; exit 0 ;;
    esac
    if [ $(($(date +%s) + pause)) -ge "$deadline" ]; then echo "skipped  $ref (still failing: $error)"; exit 0; fi
    echo "retry    $ref in ${pause}s ($error)"
    sleep "$pause"
    pause=$((pause * 2))
done
