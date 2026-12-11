# Operating Streamer Wands

What running the site's image needs. For how it works inside, see [developing.md](developing.md).

## The image

CI publishes it as `ghcr.io/noita-community/streamer-wands-backend`, signed: `main` as `:stable` and `:<date>-<commit>`, `dev` as `:dev` and `:dev-<commit>`. See [developing.md](developing.md#ci).

The server listens on port 3000 inside the container, as the unprivileged user `node`. The only thing it writes is the database, so it can run with a read-only root filesystem.

## Configuration

Environment variables, read once at startup by `server/config.ts`, which says what each one means. Every problem is reported at once and the server does not start.

| Variable                                   |                                                                                               |
| ------------------------------------------ | --------------------------------------------------------------------------------------------- |
| `PUBLIC_URL`                               | Required. The origin the site is reached at, e.g. `https://onlywands.com`.                    |
| `TWITCH_CLIENT_ID`, `TWITCH_CLIENT_SECRET` | Required. The Twitch application used for login.                                              |
| `JWT_SECRET`                               | Required. Signs the token in each downloaded mod.                                             |
| `SESSION_SECRET`                           | Required. Signs the website's login cookie.                                                   |
| `DB_PATH`                                  | The sqlite database. Default `/data/onlywands.sqlite`; mount a writable directory at `/data`. |
| `LOG_LEVEL`                                | `debug`, `info`, `warn` or `error`. Default `info`.                                           |

Any of these can be given as `<NAME>_FILE`, the path of a file holding the value, as with Docker secrets.

Register `<PUBLIC_URL>/auth/twitch/callback` as a redirect URL of the Twitch application.

## In front of it

The site expects a reverse proxy that terminates TLS and passes everything through, websockets included: the mod and the viewer pages both connect by websocket. The server limits nothing itself, so connection and request limits belong in the proxy.

Files under `/static/` carry `Cache-Control` headers meant for a caching proxy. Nothing needs serving from disk.

## Logs and health

- One JSON object per line on stdout, with `time`, `level` and `message`.
- When a streamer's page looks stale, look for that streamer's mod session at `info`: when it connected, which mod version it reported, and when it disconnected, with how many snapshots it sent. Rejected tokens and unusable payloads are at `warn`.
- `GET /healthz` returns 200 once the database is open. The image's health check uses it.

## Data and secrets

The database is not precious. It holds what streamers' mods sent most recently, and Twitch grants from logins. If it is lost, each streamer's page comes back when their mod next connects, and grants when they next log in. Installed mods keep working: their tokens are checked against `JWT_SECRET`, not the database.

`JWT_SECRET` is what must not be lost. Without it, every installed mod stops connecting until each streamer downloads the mod again. A server that replaces one people already use must be given the old server's `JWT_SECRET`, and its `SESSION_SECRET` too if logins should carry over.

| Rotating               | What it does                                                                                                                                   |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `TWITCH_CLIENT_SECRET` | Nothing users notice. Generate a new one in the Twitch developer console first.                                                                |
| `TWITCH_CLIENT_ID`     | Switches the site to a different Twitch application, which needs the redirect URL registered.                                                  |
| `SESSION_SECRET`       | Logs everyone out of the website.                                                                                                              |
| `JWT_SECRET`           | **Every installed mod stops connecting**, until each streamer downloads the mod again. Do not rotate it; see [future-work.md](future-work.md). |

## Rolling back

An older build will not open a database that a newer build has changed the tables of, and cannot read snapshots stored at a newer schema version. There is no way yet to roll back across such a change; see [future-work.md](future-work.md).

## Release a new mod version

1. Change `mod/`, and bump `modVersion` in `package.json`.
2. `pnpm release`, which packs `mod/` into `releases/streamer_wands--<modVersion>.zip`.
3. Commit the zip with the change. The zip is in the image, so it reaches the site only through CI.

Every zip in `releases/` is offered for download, newest first. Earlier versions stay as the escape hatch for a broken release; about three is the intent. Delete a zip to stop offering it.
