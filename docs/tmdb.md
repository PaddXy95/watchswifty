# TMDB

Movie and series data come from [TMDB](https://www.themoviedb.org). This product uses the TMDB API but is not endorsed
or certified by TMDB.

## Getting a token

Every user stores their own free TMDB *Read Access Token* under **Account** (Konto):

1. Create a free account at https://www.themoviedb.org/signup and confirm your e-mail address.
2. Signed in, go to **Settings → API**: https://www.themoviedb.org/settings/api
3. Request an API key (personal, non-commercial use), accept the terms and fill in the form.
4. Copy the long **API Read Access Token** (starts with `eyJ`), **not** the short "API Key".
5. Paste it in WatchSwifty under **Account** and save.

Without a token, search and Netflix matching do not work; titles you already use (watched, in your library or
followed, or matched by an import), “Continue watching” (Weiterschauen), history and library still do. Other titles do
not open without a token, even if another user has them, so nobody can tell what others track. WatchSwifty checks the
token with TMDB when you save it, stores it encrypted (see [Encryption key](configuration.md#encryption-key)) and
afterwards only shows its last four characters. Admins cannot see it either.

All users share one rate limit towards TMDB.

## Cached data

WatchSwifty keeps a local copy of the titles and episodes its users track. Following the TMDB terms:

- cached titles are fetched again after 60 days at the latest, with the token of a user who uses the title (the next
  user's if TMDB rejects one);
- titles nobody uses any more are deleted;
- TMDB texts (synopsis, runtimes, genres) are removed after 180 days without a refresh.

Running series are refreshed every day, and a title's page reloads it when its data is older than 7 days. To reload
all your series and movies at once (for example after an update that brings new data), use “Reload all data from TMDB”
(Alle Daten von TMDB neu laden) under **Account → TMDB token** (Konto → TMDB-Token). It runs in the background with
your token and shows its progress there; with a large library it takes a few minutes.

## Changing the language

The language of the TMDB data is set with `TMDB_LANGUAGE` (default `de-DE`), see
[Configuration](configuration.md#language). After you change it and restart, the app switches at once, while titles
already in the cache are loaded again step by step:

- a title's page reloads it when you open it, with your own token;
- the daily run reloads up to 200 titles a day that somebody uses, with the token of a user who uses them;
- “Reload all data from TMDB” (Alle Daten von TMDB neu laden) under **Account → TMDB token** (Konto → TMDB-Token)
  reloads all your series and movies at once. As long as some of them are in another language, their number is shown
  there.

Only the language counts: from `en-US` to `en-GB` nothing is reloaded. Reloading sends no notifications. Existing
accounts keep their country for streaming availability; only new ones start with the country in the tag. The matching
of a Netflix file compares episode names with the catalog, see [Import](import.md#netflix-viewing-history).

## Streaming availability

Where a title streams comes from TMDB's watch provider data, which TMDB gets from
[JustWatch](https://www.justwatch.com). WatchSwifty names JustWatch as the source wherever it shows or sends this
data, as TMDB requires.

- Titles on a **Watch later** (Später ansehen) list are checked once a day in the daily run, one request per title no
  matter how many users list it, with the token of a user who lists it. There is no monthly limit, only TMDB's shared
  rate limit.
- On a series or movie page the block **Availability** (Verfügbarkeit) loads after the page when its data is missing
  or older than 7 days, with your own token.
- Only the countries users have chosen are stored. Availability data that has not been fetched for 30 days is
  deleted, and it never keeps a title in the cache.



