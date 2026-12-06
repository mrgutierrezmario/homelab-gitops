#!/bin/bash
# At login: make sure the external SSD is mounted, then make sure Docker runs.
#
# Docker Desktop's disk image and the Ollama models live on the SSD
# (/Volumes/MacMini-Storage). On 2026-12-06, after the first restart with an
# encrypted Time Machine volume on the same SSD, macOS mounted only the
# TimeMachine volume and skipped MacMini-Storage. Docker Desktop then found no
# disk image and stayed down, taking every container and site with it, until
# the volume was mounted by hand.
#
# This mounts the volume if it is missing (retrying for up to 5 minutes, for a
# slow USB enclosure), then starts Docker Desktop if it isn't running. If the
# volume never appears it posts a notification and leaves Docker alone.
#
#   mac/ssd-mount.sh      run by com.mgnetwork.ssd-mount at login
set -uo pipefail

VOLUME=MacMini-Storage
MOUNT="/Volumes/$VOLUME"
log() { printf '[ssd-mount %s] %s\n' "$(date '+%F %T')" "$*"; }

mounted() { mount | grep -q " on $MOUNT ("; }

for i in $(seq 1 60); do
  mounted && break
  diskutil mount "$VOLUME" >/dev/null 2>&1 && log "mounted $VOLUME (attempt $i)"
  mounted || sleep 5
done

if ! mounted; then
  log "ERROR: $VOLUME is not mounted after 5 minutes; Docker left alone"
  osascript -e "display notification \"$VOLUME did not mount. Docker and the sites are down until it does.\" with title \"External SSD missing\"" 2>/dev/null
  exit 1
fi
log "$VOLUME is mounted"

# Docker Desktop starts itself at login. Give it 2 minutes; if it gave up
# because the disk image was missing, start it again now that it is there.
for i in $(seq 1 24); do
  docker info >/dev/null 2>&1 && { log "Docker is running"; exit 0; }
  sleep 5
done
log "Docker is not running; starting Docker Desktop"
open -a Docker
