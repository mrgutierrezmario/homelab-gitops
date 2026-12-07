# mac/

The parts of this repo that run **on the Mac** rather than in the cluster:
the nightly config backup and the daily backup-age check (below), the weekly
Jackett image update, Prometheus
+ Grafana for the production containers (`monitoring/`), and the rclone
client-ID runbook.

While the staging cluster ran, a CronJob in it checked daily that the
off-site backups were still being made. That cluster was retired from this
Mac (see `../README.md`), and the check is the one thing from it that was
worth keeping alive — because it covers a gap nothing else does:
`deploy/backup.sh` emails when a backup **fails**, and says nothing at all
when it silently **stops running**.

`monitoring/` — a small Prometheus + Grafana for the production containers
(dashboards only; alerts are UptimeRobot's). See `monitoring/README.md`.

## Install

```sh
mac/install.sh
```

Installs the launchd jobs (listed at the top of `install.sh`) and runs the
two backup jobs once. The age check runs daily at
09:30 and emails only when something is wrong. It reuses the
Gmail app password already in `insidertrack/deploy/.env` — nothing new to
store. Uninstall with `mac/install.sh --remove`.

## External SSD at login

`ssd-mount.sh` (launchd, at login) makes sure the external SSD
`/Volumes/MacMini-Storage` is mounted, then that Docker Desktop is running.
Docker's disk image and the Ollama models live on that SSD. After the first
restart with an encrypted Time Machine volume on the same SSD (2026-12-06),
macOS mounted only the Time Machine volume, and Docker and every site stayed
down until the drive was mounted by hand. The job retries the mount for 5
minutes, starts Docker if it isn't running, and posts a notification if the
drive never appears. Log: `~/Library/Logs/ssd-mount.log`.

## Jackett weekly update

`jackett-update.sh` (launchd, Sundays 04:30) keeps the Jackett stack's Docker
images current: Jackett, FlareSolverr and Jackettio, run from
`~/projects/debrid-search/compose.yml`, all on `:latest`.

**Why:** nothing ever refreshed those images, so the running Jackett fell
behind: v0.25.40 from 2026-11-26 while Jackett had reached v0.25.103 by
2026-12-06. When a torrent site changes its layout, the fix only arrives with
a newer Jackett image, so a stale container eventually stops finding things.
Mario chose to **update automatically every week** rather than be reminded.

**What it does:** pulls the three images, recreates only the containers whose
image changed (`docker compose up -d`; the others keep running), deletes the
replaced images, then checks all three are running. Settings and the
configured sites live in the `jackett_config` and `jackettio_data` volumes,
so updates don't touch them. If the Mac is asleep at 04:30 it runs on wake;
if Docker isn't running it skips that week.

**Log:** `~/Library/Logs/jackett-update.log`, one line a run:

| Line | Means |
|---|---|
| `No updates` | all three were current |
| `UPDATED jackett (… v0.25.103-ls58 …)` | which containers were replaced, and Jackett's new version |
| `SKIP: Docker isn't running` | nothing done this week |
| `ERROR …` / `WARNING: x isn't running` | look at it: `docker compose -f ~/projects/debrid-search/compose.yml ps` |

If Jackett searches stop working, check this log first. Run it by hand any
time with `mac/jackett-update.sh`.

Not related: `~/projects/Jackett` is only a clone of Jackett's source code;
nothing runs from it. And the Free-TV IPTV playlists (`~/projects/IPTV`) are
pulled every 6 h by `com.mgnetwork.iptv-repo-pull`
(`~/projects/jellyfin/tools/pull-repos.sh`), which needs no change.

## rclone's own Drive client ID — done

`rclone-own-client-id.md` — rclone's shared Google Drive client is retired
during 2026. Both Drive remotes on this Mac now use their own client ID
(verified 2026-09-26, backups current). Keep the runbook for a new machine
(`PLAN.md` step 2), and re-seal the two rclone secrets before the cluster
is rebuilt (`docs/OPERATIONS.md`).

## Config backup

`config-backup.sh` (launchd, 03:30) copies what the apps' own bundles do not
carry: the tunnel config and each stack's settings files (the list is `PATHS`
in the script). It tars them and uploads
through the `stock-tracker-backup:` crypt remote to `mac-config/`, so the
copy is encrypted before it leaves the Mac (the InsiderTrack backup
passphrase opens it). Keeps 30. The age check below watches it like the app
backups. Restore-tested 2026-09-27.

Restore on a new machine, once rclone has the `stock-tracker-backup` remote
(`insidertrack/deploy/restore.sh` sets that up):

```sh
mac/config-backup.sh --list                                   # pick a date
rclone copyto stock-tracker-backup:mac-config/mac-config-YYYY-MM-DD.tar.gz /tmp/c.tgz
tar -xzf /tmp/c.tgz -C ~ && rm /tmp/c.tgz                     # paths are relative to ~
```

Then each stack's `deploy/start.sh` finds its tunnel again.

The archive also restores the Mac's Jellyfin Compose file and MTuner's private family
path file. Check out the private `mtuner-master` repo beside `jellyfin` in `~/projects`
and restore the Jellyfin stack data and dashboard build. If the playlist nginx
configuration is missing, start the stack so the `lists` mounts are available and run
`mac/install-nginx.sh` from the MTuner checkout.


## Check it by hand any time

```sh
mac/backup-age-check.sh            # emails if stale
mac/backup-age-check.sh --quiet    # prints only, exit code 1 if stale
```

Or without the script at all:

```sh
rclone lsf stock-tracker-backup:daily | sort | tail -3
rclone lsf lecture-backup:daily | sort | tail -3
```

Today's or yesterday's date in the newest filename means it ran.

## What it does and does not cover

| | |
|---|---|
| Covers | a backup that stopped running, an unreadable remote, an expired Drive token, an empty backup folder |
| Threshold | whole calendar days, not hours, so the answer does not move with the time of day you run it. Default 1: yesterday's backup is fine, the night before last is not. `MAX_AGE_DAYS=2 mac/backup-age-check.sh` to loosen it |
| Does **not** cover | whether the bundle actually *restores*. That was the cluster's weekly restore drill (`docs/restore-drill.md`), and it is gone until the cluster is rebuilt |
| Does **not** cover | itself. If this job stops running, nothing says so. Real dead-man cover needs something off this machine — which is what Uptime Kuma's push monitors did |

Both gaps close when the cluster comes back on the dedicated mini. Until
then, `launchctl list | grep mgnetwork` shows whether it is still scheduled.
