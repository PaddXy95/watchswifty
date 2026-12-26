# Changelog

All notable changes to WatchSwifty. Versions follow [SemVer](https://semver.org).

## [Unreleased]

## [0.9.0] – 2026-12-26

### Added
- **English:** the whole app is now available in English: pages, mails, notifications, the messages of the App API, the
  log and the command line. The language applies to the whole server and follows `TMDB_LANGUAGE`: set `en-US` in `.env`
  and restart; the default stays German (`de-DE`). See [Language](docs/configuration.md#language).
- **Netflix import in English:** season and episode names such as “Chapter 2”, “Book 1”, “Miniseries”, “Episode 4” and
  “Part 1 & 2” are recognised, on German servers too.
- **Reload after a language change:** titles in the old language are loaded again, up to 200 a day in the daily run, when
  you open them, or all at once with **Reload all data from TMDB** (Alle Daten von TMDB neu laden). The page
  **Account** (Konto) shows how many are left. See [Changing the language](docs/tmdb.md#changing-the-language).
- **Automatic actions in the server log:** `docker compose logs` now shows the daily run, every series and movie that
  is added, updated or deleted in the TMDB cache, imports with their counts, sent notifications and update checks.
  Before, the Docker image hid all of this and showed little more than the server start. Which titles a user watched
  is not logged. `LOG_LEVEL=notice` makes the log quiet again, see [Log](docs/operations.md#log).
- **Data export and import:** **Account → Import → Export data** (Daten exportieren) downloads your viewings, ratings,
  comments and lists as a JSON file; another WatchSwifty reads it back, including repeated and undated viewings, season
  comments, followed and hidden series and **Watch later** (Später ansehen). In the App API: `GET /v1/export`, and
  `POST /v1/imports/standard` accepts the file. See [WatchSwifty export](docs/import.md#watchswifty-export).

### Changed
- **`TMDB_LANGUAGE` now also sets the language of the app.** If yours is not German (`de…`), the app switches to English
  with this update and loads its titles once more, step by step. To keep the German app, set `TMDB_LANGUAGE=de-DE`; the
  titles are then German as well.
- New accounts start with the country in `TMDB_LANGUAGE` for streaming services (`de-AT` → Austria, `en-US` → US)
  instead of always Germany. Existing accounts keep theirs.
- The page **Aus anderen Trackern importieren** (import from other trackers) is now called **Import from file** (Aus
  Datei importieren) and takes both the CSV and the export. The CSV import works as before.

### Fixed
- **Large imports from other trackers:** the first title could stay unfinished with “database is locked” until “Try again”
  (Erneut versuchen).

## [0.8.1] – 2026-12-22

### Fixed
- **Weiterschauen** (continue watching) **when you watch seasons out of order:** the card now continues after the
  episode you watched last instead of the highest one. If you have watched season 11 and then start season 10, it shows
  S10E02; before, the series was missing or continued after season 11. The season opened on the series page and `next`
  on `SeriesDetail` in the App API follow the same rule.

## [0.8.0] – 2026-12-19

### Added
- **Jahresrückblick** (year in review): a page per year that tells the year in full-screen cards you scroll through,
  opened with „Jahresrückblick 2026 ansehen“ on **Statistik** (statistics) when a year is selected. It shows your
  time, episodes, series and movies with the change against the year before, the series of the year, top series and
  your best movies, time per month and per weekday, your record day, the most days in a row and the fastest season
  („Binge des Jahres“), series started and finished, genres and services, your ratings, episodes watched on their air
  day or the day after, the oldest title and a summary. Cards without data are left out.
- **Catch-up filter** in the year in review: episodes or movies checked several times on the same day count once,
  and a day with more than 16 hours is treated as entered afterwards and left out completely. A note on the first
  card says how many viewings on how many days were left out. The statistics page keeps counting everything.
- **App API:** `GET /v1/stats/review?year=2026` returns the same year in review (schema `YearReview`).
- **Crunchyroll** as a service for watches: choose it when checking off episodes and movies, in the history and in the
  standard import (`crunchyroll`, or the name „Crunchyroll“). „Weiterschauen“ (continue watching) and a Crunchyroll
  offer under where a title streams get the button „Auf Crunchyroll suchen“ (search on Crunchyroll). App API: new
  value `crunchyroll` in `Service`.

## [0.7.1] – 2026-11-27

### Added
- **Compatibility policy:** [Releases](docs/releases.md#compatibility) lists what stays stable from 1.0.0 on: updates
  from any earlier release, environment variables, the volume, image tags, CLI commands, and which changes `/api/v1`
  may and may not get.

### Changed
- **Weiterschauen** (continue watching) **when you watch a series again:** a series you have watched completely comes
  back with a card as soon as you watch episodes of it again („Erneut gesehen“, watched again), like a series watched
  for the first time: after watching S01E01 again the card shows S01E02. Its button records a new viewing of the next
  episode, and the card leaves the shelf once the new round is complete. The next episode on the series page and in
  the App API (`next` on `SeriesDetail`) follows the same rule. Watching single episodes again while a series is not
  finished yet does not move the card back.

## [0.7.0] – 2026-11-21

### Added
- **Später ansehen** (watch later): a list of series and movies you want to watch. Add titles with **+ Später** in
  the search or with „Später ansehen“ on a series or movie page. The page splits the list into **Bei deinen Diensten**
  (at your services) and **Noch nicht bei deinen Diensten** (not at your services yet), with where the rest can be
  watched („Im Abo bei …“, „Nur leihen oder kaufen“, „Derzeit nirgends verfügbar“). A title leaves the list as soon as
  you record a watch; imported watches only count when they are dated on or after the day you added the title.
- **Streamingdienste** (streaming services) under **Konto** (account): choose your country (default Germany) and the
  services you subscribe to, with their logos.
- **Verfügbarkeit** (availability) on every series and movie page: where the title streams in your country, split
  into „In deinen Abos“ (your subscriptions, marked with ✓), „Weitere Abos“ (other subscriptions) and „Gratis / mit
  Werbung“ (free / with ads), with „Leihen oder kaufen“ (rent or buy) folded. The block loads after the page when its
  data is missing or older than 7 days. The data comes from JustWatch through TMDB (no extra account or key needed)
  and is credited to JustWatch.
- **Notification for watch later titles:** under **Konto → Benachrichtigungen** you can get a message when a title on
  your list becomes available at one of your services in a subscription or for free. Each title and service is
  reported once, in the daily digest by mail or webhook; titles that already ran there when you added them, chose the
  service, changed the country or switched the notification on are not reported. Renting or buying never triggers a
  message.
- **Standard import from other trackers:** under **Konto → Import → Aus anderen Trackern importieren** (import from
  other trackers) a CSV in the WatchSwifty standard format (movies, episodes and series with TMDB or IMDb id, date,
  service, rating and comment) can be imported, for example from Letterboxd, IMDb, Trakt, TV Time or Simkl. Titles with
  an id are taken directly, others are matched by title and year; unclear ones can be picked, searched again or
  skipped. An example file is offered on the page, see [Import](docs/import.md).
- **App API:** `GET /v1/watch-later`, `PUT /v1/{tv,movies}/{tmdbID}/watch-later`,
  `GET /v1/{tv,movies}/{tmdbID}/availability`, `GET`/`PUT /v1/me/streaming-services`, `GET /v1/streaming-providers`,
  `GET /v1/streaming-regions`, and `/v1/imports/standard` (upload, status, accept, search, skip, retry). New fields:
  `watchLater` on `SeriesDetail`, `MovieDetail` and `SearchHit`, and `titleAvailable` on the notification settings
  (optional when saving, so older apps keep the stored value). The Swift client gets the open type `OfferKindValue`.

### Changed
- **Smaller menu:** „Weiterschauen · Später ansehen · Bibliothek · Statistik · Suche · Konto · Admin“. Pages that
  belong together have tabs at the top: **Bibliothek** has „Titel“ and „Verlauf“ (history), **Konto** has
  „Einstellungen“ (settings) and „Import“, and the new entry **Admin** has „System“ and „Benutzer“ (users). The
  addresses of the pages stay the same; hints now say „unter Admin → System“.
- **The film list import is replaced by the standard import.** The film list page and its API `/v1/imports/films` are
  removed (**breaking** for apps that used it); entries still waiting there are dropped, viewings already created stay.
  A film list can be imported again in the standard format: one `movie` row per viewing with `title`, `year`,
  `watched_on`, `service`, `rating` (1–10) and `comment` (see [Import](docs/import.md)).
- The daily run also checks the availability of all titles on watch later lists (one TMDB request per title, no matter
  how many users list it) before it sends notifications.

### Security
- Users without their own TMDB token cannot open other users' cached titles through the new import or watch later
  routes either: accepting an import entry, adding a title to the list and the availability block follow the same rule
  as the title pages (only titles the user already uses).
- The standard import is hardened like the 0.6.0 parsers: overlong titles are cut, implausible years dropped, ratings
  clamped before converting, and one upload is capped at 20,000 titles.

## [0.6.0] – 2026-11-14

### Fixed
- **Suche** (search): the results no longer stick to the search field; there is space between them, so the focus
  ring no longer overlaps the first result. Typing a new search replaces the result list instead of nesting a second
  one inside it.

### Security
- A request with a malformed `Host` or `X-Forwarded-Host` header (for example `:`) no longer crashes the server; the
  origin check rejects it with 403. Before, a single anonymous request ended the process for every user.
- **Statistik** (statistics): a year outside 1–9999 in `/stats?year=` or `GET /api/v1/stats` now shows all years
  instead of crashing the server.
- **Filmliste** (film list) import: ratings such as `1e300`, `nan` or `inf` in „Detail“ or „Bewertung“ no longer crash
  the server; huge values are capped and non-numbers ignored. Release years outside 1800–9999 are dropped when the list
  is read, and entries stored earlier with such a year no longer crash the film-list matching for everyone.
- **Web sessions** are stored only as a fingerprint of the session cookie, so a copy of the database can no longer be
  used to sign in, and a session unused for 30 days ends (the daily pass removes it). Requests without a valid session
  no longer leave empty sessions behind. **Everyone has to sign in once more after the update.**
- **„Mit SSO verknüpfen“** (link with SSO): the provider's answer is only accepted in the browser session that started
  the link, so a prepared link can no longer attach someone else's provider account to yours.
- **„Verknüpfungslink“** (linking link): opening one now shows the confirmation page „SSO verknüpfen“ with the provider
  account and the WatchSwifty account; the accounts are linked only after „Verknüpfen“ (link). While another account
  is signed in in that browser, the link is refused.
- App sign-in: a return address with control characters (such as a line break) is refused instead of ending up in the
  redirect header.
- Changing the password under **Konto** (account) ends open links for setting a password.
- **„Passwort vergessen“** (forgot password): requests sent at the same moment no longer get around the 5-minute limit
  and send at most one mail.
- **Import:** one account's very large Netflix history can no longer stop the matching for everyone: the matching
  queries stay small however much is stored, each account keeps at most 200,000 Netflix rows (a larger upload is
  refused with a message), and the import progress is counted in the database instead of loading every row. Titles
  longer than 500 characters are cut when a Netflix history or film list is read, and long runs of spaces in titles no
  longer slow the server down.
- One user's rejected TMDB token no longer holds back others: their Netflix rows are still matched from the cache or
  with their own token, and the daily refresh, the cache upkeep and the loading of runtimes and genres try the next
  user's token.
- **Benutzer** (users): granting admin rights, and setting the password of or a linking link for another admin, now
  need a confirmation with the admin's own password (or a sign-in through the provider for accounts without a
  password), valid for 5 minutes. In the App API these requests carry `currentPassword` (`403 confirmationRequired`;
  `confirmInBrowser` for admins without a password). Before, a stolen admin device could create a second admin and
  use it to take over the owner's account. Apps need an update to create admins.
- Without a TMDB token, only titles you use (watched, in your library or followed, with season comments, or matched by
  an import) open from the cache; other titles answer as if they were not cached, so you can no longer tell what other
  users track. Search shows episode counts only for series in your library.

## [0.5.2] – 2026-11-13

### Changed
- **Deleting single viewings:** the details of an episode and the movie page list every viewing (date · service)
  with „Löschen“ (delete), which removes just that one after asking. Before, unchecking an episode deleted all of
  its viewings at once, without asking, and „Nicht gesehen“ (not watched) on the movie page deleted all of the
  movie's; both are gone.
- **Episode list:** watched episodes show a green check instead of a checkbox; aired, unwatched ones show a circle
  that marks them as watched today with one click, as the checkbox did.

### Performance
- **Weiterschauen** (continue watching) loads about four times faster: per series only the next episode and the
  number of episodes left are read, instead of every episode of every series you started, and watches only for
  series that get a card.
- **Statistik** (statistics) loads about twice as fast: watches come with their episode runtimes in one query, and
  titles and ratings are read without building full records.
- New database index on watches by user and title; it is created automatically on start.

### Fixed
- **Statistik → Dienste** (services) is as tall as the other panels in its row again; opening „weitere Dienste“
  (more services) only makes this panel taller.

## [0.5.1] – 2026-11-13

### Added
- **Reload all data from TMDB:** under **Konto → TMDB-Token** (account → TMDB token), „Alle Daten von TMDB neu
  laden“ reloads all your series and movies in the background with your token (watched, rated, hidden or followed,
  also finished series), titles without genres or runtime first. The block shows the progress and the result. Useful
  after an update that brings new data, such as the genres in 0.5.0.
- **App API:** `POST /v1/library/refresh` starts the reload, `GET /v1/library/refresh` returns its progress.
- **Watching a season or series again:** once every aired episode is watched, the buttons read „Ganze Staffel
  erneut gesehen“ / „Gesamte Serie erneut gesehen“ (whole season / series watched again) and add one more watch per
  episode; episodes already watched again one by one are not counted twice. In the App API with `rewatch: true` on
  `POST /v1/tv/{id}/seasons/{n}/watch` and `/watch-all`.

### Changed
- Episode titles on the series page are no longer underlined, and the episodes have more space between them.
- **Statistics → Dienste** (services) shows the five services with the most time, like the other lists, so the panel
  is no taller than its neighbours; the others fold out under „N weitere Dienste“ (N more services).

### Fixed
- **System → Version & Updates:** after an update the page no longer claims „Du nutzt die neueste Version“ (you use
  the newest version) with the older release found before the update; it says the installation is newer than the
  release found by the last check. With automatic checks on, the check runs right after an update instead of up to 12 hours later.

## [0.5.0] – 2026-11-13

### Added
- **Genres:** series and movies show their TMDB genres below the title, and the library can be filtered by genre
  (only genres that occur in your own library). Series and movies share one list with German names; TMDB's mixed
  series genres are split („Action & Adventure“ → Action + Abenteuer, „Sci-Fi & Fantasy“ → Science-Fiction + Fantasy,
  „War & Politics“ → Krieg + Politik). Existing titles get their genres when their page is opened or in the daily run.
- **More statistics:** „Längste Filme“ (longest movies), „Meistgesehene Filme“ (most watched movies),
  „Meistgesehene Folgen“ (most watched episodes), „Meistgesehene Serien“ (how often a series was watched completely,
  over all years) and „Genres“ (series and movie time per genre). „Dienste“ (services) also counts episodes and movies
  per service. The former „Meistgesehen“ list is now called „Längste Serien“ (longest series).
- **Service for a whole season or series:** „Ganze Staffel gesehen“ and „Gesamte Serie gesehen“ (whole season / whole
  series watched) let you choose the streaming service, preset to the one last used for the series.
- **Netflix import, „Zu prüfen“ (to review):** every entry shows when Netflix says it was watched, and the single rows
  fold out under „Zeilen anzeigen“ (show rows). Candidates have a larger poster (click to enlarge) and a link to TMDB.
- **App API:** `genres` on `SeriesDetail`, `MovieDetail` and `LibraryEntry`, `GET /v1/library?genre=`;
  `GET /v1/stats` returns `longestMovies`, `mostWatchedMovies`, `mostWatchedEpisodes`, `mostCompletedSeries`,
  `genres`, and `episodes`/`movies` per service; `MappingReview` returns `firstDay`, `lastDay` and `rows`. All new
  response fields are optional, so apps keep working with older servers. The Swift client gets the open type
  `GenreValue`.

### Changed
- **Episodes on the series page** are folded: the episode title opens description and watch form (replacing
  „Details“), the checkbox still marks it watched right away. After „Gesehen“ (watched) the episode stays open.
- **System** and **Konto** (account) are split into collapsible blocks; the block of the last action stays open. The
  update notice in the footer opens „Version & Updates“.
- **Webhook key** under **Konto → Benachrichtigungen** (account → notifications) no longer needs the current password,
  in the web UI and the API (`currentPassword` is still accepted and ignored).
- **Pocket ID** is the example identity provider in the SSO setup and in [docs/sso.md](docs/sso.md), with a short
  setup section.
- The Netflix instructions name the current path (**Konto → Einstellungen → Titelverlauf → Alle herunterladen**).
- Pages without login (sign-in, forgotten password, new SSO account) no longer show the version in the footer.
- TMDB genres count as TMDB texts and are removed with them after 180 days without a refresh.

### Fixed
- Episode titles stay readable on phones.
- The service choice for a season and the whole series is refreshed after every watch.
- Browsers no longer fill the login password into the webhook key field.
- After an update, a cached old stylesheet or htmx file no longer styles the page: asset links carry a version.
- More space between the buttons under **Konto → Benachrichtigungen** and between the buttons of an episode.

### Performance
- Statistics, library and „Weiterschauen“ (continue watching) read watches as a lean SQL projection instead of full
  models, and the library is loaded once per page. Measured with 4,152 watches (release build): `/stats` 0.71 s →
  0.11 s, `/library` 0.35 s → 0.07 s, `/` 0.21 s → 0.11 s.

## [0.4.0] – 2026-11-11

### Added
- **Notifications about new episodes:** for followed series, every user can be told as soon as a new episode is
  known, 3 days before it airs and on the air date, in one daily message, by mail or through a
  [KNot](https://github.com/nexus421/KNot) webhook (**Konto → Benachrichtigungen**, account → notifications). The
  notice about newly connected devices uses the same channel.
- **Time of the daily run:** the admin sets it under **System → Benachrichtigungen** (default 07:00, server time
  zone), together with the KNot webhook address. After a restart the run only repeats when the last one is more than
  24 hours old.
- **App API:** `GET/PUT /v1/me/notifications`, `PUT/DELETE /v1/me/notifications/webhook-key`,
  `POST /v1/me/notifications/test`, `GET/PUT /v1/admin/notifications`; error codes `notificationsNotConfigured` and
  `notifyFailed`. The Swift client gets the open type `NotifyChannelValue`.
- **App API: next episode of a series:** `GET /api/v1/tv/{id}` now also returns the next episode (`next`, as in
  „Weiterschauen“ (continue watching)) and, per season, whether the web UI shows it expanded (`isOpen`).
- **Client library for the iOS app:** The Swift package now also offers the `WatchSwiftyClient` library, generated from
  the same API description as the server. Values that can grow with new versions (streaming services, import and
  matching status, device kind) are open there, so older apps keep understanding newer servers.
- **Login via OIDC (SSO):** Sign in through your own identity provider (Authentik, Keycloak, Authelia, Pocket ID …)
  with „Mit SSO anmelden“ (sign in with SSO). Existing accounts are linked under **Konto** (account), new ones are
  created after confirmation on first login, and invitations can be accepted via SSO. The **Benutzer** (users) page
  shows who is already linked and generates linking URLs. Everything is set up under
  **System → Anmeldung über OIDC (SSO)** (stored encrypted, with „Verbindung testen“ (test connection)); password login
  can be switched off there afterwards. Emergency switch `PASSWORD_LOGIN=true`, emergency exit `link-oidc`, provider
  address change with `oidc-move-issuer`.
- **App API:** `Me` and `UserSummary` report `ssoLinked`, `Me` additionally `passwordLogin`; new endpoint
  `POST /v1/admin/users/{id}/sso-link`, SSO settings under `/v1/admin/oidc` (incl. test and password login switch);
  new error codes `passwordLoginDisabled`, `emailFromProvider` and `oidcCheckFailed`.
- **Mail for a new device:** When an app connects to an account, a mail goes to the address stored under **Konto**,
  with device name, time and a link to sign out (only if e-mail is set up).
- **License:** WatchSwifty is released under the MIT license (`LICENSE`), as are the `WatchSwiftyClient` client library
  and the API description. The Docker image carries the license as a label.

### Changed
- **Documentation in English:** The README is now short (features, quick start, links); setup and operation are
  described in topic pages under `docs/`. CHANGELOG, API description (`/api`), `docker-compose.yml` and `.env.example`
  are English as well; the web UI stays German. Hints on the **System** page link to the matching page. The privacy
  policy of the iOS app is also available in English (`docs/privacy-ios-app.md`).
- **App login:** The redirect URI is now `dev.patmei.watchswifty:/auth` instead of `watchswifty://auth` (scheme in
  reverse-DNS form, RFC 8252). Apps must be updated; the old URI is rejected.
- App API: A failed mail delivery responds with **503** `mailFailed` instead of 502.

### Fixed
- **Followed but hidden series** were never refreshed from TMDB when no other user had them visible: the daily refresh
  now also uses the token of a user who follows the series.
- **Behind Cloudflare**, a failed test mail or invitation shows the message with the cause again instead of
  Cloudflare's „Bad gateway“ page. Cloudflare replaces every 502 response; WatchSwifty now responds with 503 in such
  cases. The same applies to „TMDB nicht erreichbar“ (TMDB unreachable).
- **System → E-Mail:** A password without a user name was silently discarded on save, and mails then went out without
  authentication. Now a notice appears and nothing is saved.

### Security
- **New session on every login:** Password login, SSO and setting a password via a reset or invitation link now issue a
  new session ID and delete the old one. A session planted in the browser beforehand (for example by another service on
  the same server) can therefore never become a logged-in one (session fixation).
- **SSO accounts and apps:** Accounts that can only sign in through the provider go through the provider once before an
  app is connected and before a manually created token; anyone blocked there gets no new token.
- No page can be embedded in other sites any more (`X-Frame-Options: DENY`, `frame-ancestors 'none'`). This protects
  against clickjacking, including by other services on the same server or under the same domain.
- The API docs under `/api` no longer store a pasted token in the browser; a previously stored one is deleted on
  opening.
- **Mail client updated to SwiftySMTPClient 0.1.2:** line breaks in addresses and SMTP commands are rejected before
  anything is sent (CWE-93), with a German message under **System → E-Mail**.

## [0.3.0] – 2026-11-09

### Added
- **E-mail (optional):** SMTP delivery, set up as admin under **System → E-Mail** (system → e-mail) and stored
  encrypted; with „Testmail senden“ (send test mail). Works with [SwiftyRelay](https://github.com/PaddXy95/SwiftyRelay)
  (CA file from its volume) and ordinary providers.
- **Invitations:** The admin creates an account with a user name and e-mail address, and the person sets their own
  password via the link (valid for 7 days, can be resent). Admins only see addresses in abbreviated form.
- **Passwort vergessen** (forgot password) on the login page: link by mail to the address stored under **Konto**
  (account), valid for 1 hour.
- **Konto:** store your own e-mail address (stored encrypted, changing it requires the current password).
- App API: mail settings, invitations and your own address (`/api/v1/admin/mail`, `/api/v1/admin/users/{id}/invite`,
  `/api/v1/me/email`).

### Security
- Login no longer reveals through the response time whether a user name exists.

## [0.2.6] – 2026-11-08

### Added
- **App icon:** „WS“ with a swift taking off – as the favicon in the browser tab, in the page header, as the icon on
  the home screen (iPhone/Android) and in the README.
- **Forgot password:** `reset-password <user>` resets a password on the server, even for the only admin
  (`docker exec -it watchswifty /app/docker-entrypoint.sh reset-password <user>`, the password is prompted for without
  echo).

## [0.2.5] – 2026-11-08

### Added
- **Clearer statistics:** Pick the period at the top (all years or one year) – key figures with change from the
  previous year, a „Zeit pro Monat“ (time per month) chart (series and movies stacked, values on hover), share per
  service, „Meistgesehen“ (most watched, top 5 series) and ratings as a chart. The previous tables are under
  „Alle Zahlen“ (all figures). The App API returns the same fields (`GET /api/v1/stats?year=` now filters everything).

### Performance
- Posters are loaded in a suitable size, lazily and asynchronously.
- „Weiterschauen“ (continue watching) opens much faster.

### Fixed
- App API: no more tokens, cookies or passwords in error logs; malformed requests give 4xx instead of 500; size limits
  for requests; huge page numbers no longer crash the server.

## [0.2.4] – 2026-11-08

### Added
- **App API (phase 5):** user management (never for your own account) and system (version, update check) – so the API
  can do everything the web UI can.

### Changed
- **Benutzer (web)** (users): Admins can no longer change their own password and admin right through user management
  (own password under **Konto**, account).

## [0.2.3] – 2026-11-08

### Added
- **App API (phase 4):** Netflix import (upload up to 10 MB, status, „Zu prüfen“ (to review), change matches, assign
  unmatched rows) and movie list (upload up to 2 MB, suggestions, search, skip).

## [0.2.2] – 2026-11-08

### Added
- **App API (phase 3):** history (paging, change/delete a viewing), library, statistics and account (password, TMDB
  token, watched series).

## [0.2.1] – 2026-11-08

### Added
- **App API (phase 2):** „Weiterschauen“ (continue watching) incl. „next episode watched“ and service link, notices
  (new episodes, upcoming), search, series (details, check off episodes/season/series, rating, comments, watching,
  hiding) and movies.

## [0.2.0] – 2026-11-08

### Added
- **App API (phase 1):** JSON API under `/api/v1`, described in an OpenAPI file (the server code is generated from it),
  docs with „Ausprobieren“ (try it out) under `/api`.
- **App login:** Login in the browser window with confirmation („App verbinden“ (connect app)), followed by a device
  token (valid for 90 days, stored only as a hash). Under **Konto → Geräte** (account → devices) see all devices and
  sign them out, and create tokens for scripts.

## [0.1.2] – 2026-11-08

### Added
- **Weiterschauen** (continue watching)**:** Button for the most recently used service instead of only „Auf Netflix
  suchen“ (search on Netflix) – search on Netflix, Prime Video, Apple TV+ and Paramount+; „Disney+ / HBO Max / WOW
  öffnen“ (open; there is no web search there without login).
- **TMDB terms:** daily cache maintenance – every title is re-fetched after 60 days at the latest with the token of a
  user who uses it; unused titles are deleted, old suggestion lists are discarded. The footer on the right shows the
  TMDB logo and notice (instead of „GitHub“).

## [0.1.1] – 2026-11-07

### Added
- **Import movie list:** your own CSV (e.g. from Numbers) with date, service, rating 0–100 → 1–10 and comment from
  „Mit …“ (with …), „Übeltäter“ (culprit) and „Bemerkung“ (remark); unclear movies are suggested for selection.
- **Update notice:** admin page „System“ with an optional check for new releases on GitHub (every 12 hours, off by
  default) and „Jetzt prüfen“ (check now).
- **Operations:** `docker-compose.yml` reads all settings from an `.env` (template `.env.example`); without
  `TOKEN_KEY`, Compose does not start.


### Fixed
- Data folder as a bind mount (e.g. `/home/docker/watchswifty:/data`): At start, the container hands the folder to the
  app user (UID 999) instead of crashing with „cantOpen“; if that is not possible, a message explains what to do.

### Changed
- CI: GitHub Actions on Node 24 versions; the image build runs in parallel with the tests, dependencies are cached in
  the Docker build – a push now only rebuilds the app.

## [0.1.0] – 2026-11-07

First version.

### Added
- **Weiterschauen** (continue watching)**:** one card per series with the next episode, „✓ gesehen“ (watched), hide,
  link „Auf Netflix suchen“ (search on Netflix); only series from the last 3 months (older ones via „N ältere Serien
  anzeigen“ (show N older series)).
- **Watching:** watch series on the series page; box „Neue Folgen“ (new episodes, with „Erledigt“ (done)) and
  „Demnächst“ (upcoming, episodes of the next 14 days) on the home page; list of watched series under Konto (account).
- **Manual tracking:** check off episodes/movies with date and service (Netflix, Prime Video, Disney+, Apple TV+,
  HBO Max, Paramount+, WOW, Kino (cinema), Gekauft (bought), Sonstiges (other)), watched again, „Ganze Staffel“
  (whole season), „bis hier“ (up to here) and „Gesamte Serie gesehen“ (whole series watched), rating 1–10, private
  comments on series, season and movie.
- **Detail pages:** synopsis for series, movie and every episode; links to TMDB, IMDb, Rotten Tomatoes and SeriesGraph.
- **Netflix import:** viewing activity as CSV (including Excel variants), automatic TMDB matching, „Zu prüfen“ (to
  review), „Nicht zugeordnet“ (unmatched), „Zuordnungen“ (matches), „Erneut versuchen“ (retry) and automatic retry.
- **Verlauf** (history) and **Bibliothek** (library) with filter and sorting.
- **Statistics:** movies, series, episodes and time spent (TMDB runtimes) – overall, per year and month, and by
  rating.
- **Users:** multiple accounts with separate data, admin management, own TMDB token per user (encrypted in the
  database with AES-GCM, key via `TOKEN_KEY`).
- **UI:** WatchSwifty branding, smartphone layout with burger menu, loading bar and loading animation on tiles, German
  error pages.
- **Operations:** Docker image via GitHub Actions (`ghcr.io/paddxy95/watchswifty`), Compose file, SQLite database in
  the volume, version in the footer and at `/version`.
