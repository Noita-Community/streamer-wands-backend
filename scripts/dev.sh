#!/usr/bin/env bash
# Run the server straight from this checkout, without Docker, restarting when its sources
# change. `pnpm dev` runs this.
#
# Secrets are read from secrets/, one value per file. jwt_secret and session_secret are
# generated the first time; twitch_client_id and twitch_client_secret must come from your own
# Twitch application, with http://localhost:3000/auth/twitch/callback registered as a redirect
# URL. The database is data/onlywands.sqlite.
#
# The frontend and the mod release are not built here: run `pnpm build` first, or
# `pnpm build:watch` alongside, and `pnpm release` after changing the mod.

set -euo pipefail
cd "$(dirname "$0")/.."

die() {
    echo "$*" >&2
    exit 1
}

chmod 700 secrets data
for name in jwt_secret session_secret; do
    if [ ! -s "secrets/$name" ]; then
        (umask 077 && head -c 48 /dev/urandom | base64 | tr -d '\n' >"secrets/$name")
        echo "generated secrets/$name"
    fi
done
missing=0
for name in twitch_client_id twitch_client_secret; do
    if [ ! -s "secrets/$name" ]; then
        echo "missing or empty: secrets/$name" >&2
        missing=1
    fi
done
[ "$missing" -eq 0 ] || die "put your Twitch application's client id and secret in those files, one value each"
[ -d dist/web/pages ] || die "the frontend has not been built. Run: pnpm build"

export PORT=3000
export PUBLIC_URL=http://localhost:3000
export LOG_LEVEL=debug
export DB_PATH=data/onlywands.sqlite
export TWITCH_CLIENT_ID_FILE=secrets/twitch_client_id
export TWITCH_CLIENT_SECRET_FILE=secrets/twitch_client_secret
export JWT_SECRET_FILE=secrets/jwt_secret
export SESSION_SECRET_FILE=secrets/session_secret

echo "local server at $PUBLIC_URL"
exec node --watch server/main.ts
