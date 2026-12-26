#!/bin/sh
# Starts WatchSwifty as the unprivileged user `vapor`. Started as root (the default), it first makes sure the data
# folder belongs to `vapor`: bind mounts such as `/home/docker/watchswifty:/data` usually belong to another user.
set -e

data_dir=$(dirname "${DATABASE_PATH:-/data/watchswifty.sqlite}")

if [ "$(id -u)" = "0" ]; then
    mkdir -p "$data_dir"
    if ! setpriv --reuid=vapor --regid=vapor --init-groups test -w "$data_dir"; then
        # Same language rule as the app (AppLanguage): German for `de…`, English for everything else.
        case "${TMDB_LANGUAGE:-de-DE}" in
            [dD][eE]|[dD][eE][-_]*)
                changing="$data_dir gehört nicht dem App-Benutzer (vapor, UID $(id -u vapor)) – Besitzer wird angepasst."
                failed="chown fehlgeschlagen – auf dem Host ausführen: chown -R $(id -u vapor):$(id -g vapor) <Datenordner>" ;;
            *)
                changing="$data_dir does not belong to the app user (vapor, UID $(id -u vapor)) – changing the owner."
                failed="chown failed – run on the host: chown -R $(id -u vapor):$(id -g vapor) <data folder>" ;;
        esac
        echo "WatchSwifty: $changing"
        chown -R vapor:vapor "$data_dir" || echo "WatchSwifty: $failed" >&2
    fi
    export HOME=/app
    exec setpriv --reuid=vapor --regid=vapor --init-groups /app/App "$@"
fi

exec /app/App "$@"
