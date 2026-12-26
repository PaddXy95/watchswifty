# Operations

## Updating

With Compose, in the folder with `docker-compose.yml`:

```bash
docker compose pull && docker compose up -d
```

With `docker run`:

```bash
docker pull ghcr.io/paddxy95/watchswifty:latest
```

```bash
docker rm -f watchswifty
```

Then run the `docker run` command from [Installation](installation.md#docker-run) again; the volume is kept. Database
changes of new versions are applied automatically on start, also when versions in between are skipped. They cannot
be undone, so take a [backup](#backup-and-restore) before updating if you may want to go back. What stays compatible
across versions: [Compatibility](releases.md#compatibility).

## Update check

As an admin, turn on “Check automatically every 12 hours” (Automatisch alle 12 Stunden prüfen) under **Admin →
System**, or click “Check now” (Jetzt prüfen). WatchSwifty then asks the GitHub API (`api.github.com`) for the latest
release. GitHub sees the server's IP address; no data from WatchSwifty is sent. The check is off by default. When it
is on, it also runs right after an update (when the stored result is older than the installed version).

If there is a newer version, the footer shows admins “Update to vX.Y.Z available” (Update auf vX.Y.Z verfügbar) and
the **Admin → System** page shows the commands to update. The running version is shown on the left of the footer
(after signing in) and at `http://<server>:8080/version`.

## Log

```bash
docker compose logs -f watchswifty
```

The log is in the [language of the server](configuration.md#language), German or English. At the default level `info`
it lists what WatchSwifty does on its own:

- the daily run: start, end with duration, and the totals of its steps;
- every series or movie that is added to the TMDB cache, updated (with the number of new episodes) or deleted because
  nobody uses it any more, whatever triggered it (daily run, import, opening a series);
- Netflix and standard imports with their counts, the matching that follows, and “Reload all data from TMDB” (Alle
  Daten von TMDB neu laden);
- sent notifications, update checks and cleanups;
- failures as warnings or errors.

Lines with a username contain counts only, never what that user watched. What users click themselves (checking off,
rating, deleting an entry) and single page requests are not logged. Every running series is updated once a day, so a
large library adds a few dozen lines per day.

For a quieter log set `LOG_LEVEL=notice` in `.env` (starts, notices, warnings and errors only); with an older
`docker-compose.yml`, add `LOG_LEVEL: ${LOG_LEVEL:-info}` to its `environment` section first.

## Backup and restore

This backs up the whole server. A single user can download their own data as a file instead, see
[WatchSwifty export](import.md#watchswifty-export); that file holds no accounts or settings and does not replace a backup.

All data lives in one SQLite file in the volume (`/data/watchswifty.sqlite`). The secrets in it are encrypted (see
[Encryption key](configuration.md#encryption-key)); history, ratings and comments are not, so keep backups protected.
Without `TOKEN_KEY` the key lies in the volume as `/data/token.key`; back it up as well if needed, otherwise the
secrets have to be entered again after a restore.

Backup (stop the container briefly so the file is consistent):

```bash
docker compose stop watchswifty
```

```bash
docker run --rm -v watchswifty-data:/data -v "$PWD":/backup ubuntu:noble \
  cp /data/watchswifty.sqlite /backup/watchswifty-$(date +%F).sqlite
```

```bash
docker compose start watchswifty
```

Restore: stop the container, copy the backup back to `/data/watchswifty.sqlite` (the same `docker run … cp` command
with the paths swapped), start the container.

## Command line

The container runs these commands through `docker-entrypoint.sh`, so the database keeps belonging to the app user:

```bash
docker exec -it watchswifty /app/docker-entrypoint.sh reset-password <username>
```

```bash
docker exec -it watchswifty /app/docker-entrypoint.sh link-oidc <username>
```

```bash
docker exec -it watchswifty /app/docker-entrypoint.sh oidc-move-issuer <old> <new>
```

- `reset-password` sets a new password, see [Accounts](accounts.md#forgot-password).
- `link-oidc` and `oidc-move-issuer` help with single sign-on, see
  [Single sign-on](sso.md#emergency-access-and-changing-the-provider).
