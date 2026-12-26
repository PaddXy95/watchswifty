# App API

WatchSwifty has a JSON API for apps under `/api/v1`, used for example by
[WatchSwifty for iOS](https://github.com/PaddXy95/watchswifty-ios). The full OpenAPI description is at
`http://<server>:8080/api/openapi.yaml` (source: [`openapi.yaml`](../Sources/WatchSwiftyAPI/openapi.yaml)), a page to
read and try it out at `http://<server>:8080/api`.

## Connecting an app

Apps sign in with the Authorization Code flow and PKCE; the app never sees the password.

1. The app opens in the system browser window
   `/api/auth/authorize?redirect_uri=dev.patmei.watchswifty:/auth&state=…&code_challenge=…&code_challenge_method=S256&device_name=…`.
2. After signing in and “Connect” (Verbinden), the browser jumps to `dev.patmei.watchswifty:/auth?code=…&state=…`.
3. The app exchanges the code for a device token with `POST /api/v1/auth/token`.

Calls then send the header `Authorization: Bearer ws_…`. Tokens are valid for 90 days; after that the app connects
again. The API does not accept session cookies. Errors come as `{"code": …, "message": …}`. `message` is meant for
people and is in the [language of the server](configuration.md#language), like the names of countries and the labels
of watch links; `code` is the same in every language, so apps decide by `code` only.

## Managing devices

Under **Account → Devices** (Konto → Geräte) users sign out apps or create a token for scripts or the API page (it is
shown only once). The API page does not remember a pasted token, so paste it again after reloading.

Every newly connected app triggers a notice with the device name, the time and a link to sign it out. It goes out
through the user's [notification](notifications.md) channel: by [mail](email.md) when mail is set up and the user has
an address under **Account** (Konto), or through the KNot webhook when they chose it.

## Scope

Everything the web UI can do: continue watching and notices, search, series and movies (mark as watched, rate,
comment, follow, hide, watch later; with their genres and where they stream), history, library (filterable by `genre`, reload from TMDB), statistics (including genres and the longest and most watched titles) and the year in review, the watch later list, account (including
streaming services and country) and devices, the user's own data as a file (`GET /v1/export`), Netflix import and standard import (CSV from other trackers or a WatchSwifty export), and for admins
user management and system settings. Details and "Try it out" at `/api`.

Availability data (`/v1/{tv|movies}/{tmdbID}/availability`, `/v1/watch-later`) comes from JustWatch through TMDB;
apps that show it must name JustWatch as the source.

Granting admin rights (`POST /v1/admin/users` with `isAdmin`, `PUT /v1/admin/users/{id}/admin`) and setting the
password of, or an SSO link for, another admin need the acting admin's current password as `currentPassword` in the
request (`403 confirmationRequired` otherwise). Admins without a password do this in the browser
(`403 confirmInBrowser`).

## Swift client

The Swift package also offers the library `WatchSwiftyClient`, generated from the same OpenAPI description as the
server. Values that may grow with new versions (streaming services, genres, offer kinds, import and matching states, device kind) are open
there, so older apps keep understanding newer servers. Which changes `/api/v1` may get and which it never gets:
[Compatibility](releases.md#app-api).
