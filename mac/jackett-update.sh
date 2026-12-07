#!/bin/bash
# Weekly (launchd, Sunday 04:30): update the Jackett stack's Docker images.
#
# Mario's Jackett (+ FlareSolverr, Jackettio) runs from ~/projects/debrid-search/compose.yml, all on
# `:latest`. Nothing refreshed those images, so the container fell behind (v0.25.40 vs v0.25.103 on
# 2026-12-06), and a torrent site changing its layout only gets fixed by a newer Jackett image.
# Mario chose automatic weekly updates over a reminder.
#
# Pulls the three images and recreates only the containers whose image changed (settings are in
# the jackett_config / jackettio_data volumes, so they survive), prunes the replaced images, and
# logs a warning if a container isn't running afterwards. One line a week in the log:
# "No updates", "UPDATED jackett (...)", "SKIP: Docker isn't running" or an ERROR/WARNING.
#
#   mac/jackett-update.sh                       run it now
#   JACKETT_STACK=/path mac/jackett-update.sh   another compose folder
#
# Log: ~/Library/Logs/jackett-update.log
set -uo pipefail
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:$PATH"
cd "${JACKETT_STACK:-$HOME/projects/debrid-search}" || { echo "$(date '+%F %T') ERROR: no stack folder"; exit 1; }

log() { echo "$(date '+%F %T') $*"; }

if ! docker info >/dev/null 2>&1; then
  log "SKIP: Docker isn't running"
  exit 0
fi

SERVICES=(jackett flaresolverr jackettio)
image_of() { docker compose images -q "$1" 2>/dev/null | head -1; }
# macOS bash 3.2 has no associative arrays: "service=image" lines instead.
before=""
for s in "${SERVICES[@]}"; do
  before="$before$s=$(image_of "$s")"$'\n'
done

if ! out=$(docker compose pull --quiet "${SERVICES[@]}" 2>&1); then
  log "ERROR pulling images: $out"
  exit 1
fi

# Recreates only the containers whose image is new; the others keep running untouched.
if ! out=$(docker compose up -d "${SERVICES[@]}" 2>&1); then
  log "ERROR restarting: $out"
  exit 1
fi

changed=()
for s in "${SERVICES[@]}"; do
  grep -qx "$s=$(image_of "$s")" <<<"$before" || changed+=("$s")
done

if [ ${#changed[@]} -eq 0 ]; then
  log "No updates"
else
  jv=$(docker inspect -f '{{index .Config.Labels "build_version"}}' "$(docker compose ps -q jackett)" 2>/dev/null)
  log "UPDATED ${changed[*]}${jv:+ (jackett: $jv)}"
  docker image prune -f >/dev/null 2>&1 # drop the replaced images
fi

sleep 20
down=$(docker compose ps --status running --services 2>/dev/null)
for s in "${SERVICES[@]}"; do
  grep -qx "$s" <<<"$down" || log "WARNING: $s isn't running after the update"
done
