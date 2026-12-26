# Import and export

## Netflix viewing history

1. On netflix.com in a browser (not in the Netflix app): **Konto** (account) → **Einstellungen** (settings) →
   **Titelverlauf** (viewing history) → at the very bottom **Alle herunterladen** (download all).
2. In WatchSwifty, upload the file `NetflixViewingHistory.csv` under **Konto → Import** (account → import).
3. Unambiguous series and movies are matched to TMDB automatically. Unclear names appear under **Zu prüfen** (to
   review) with the days Netflix lists for them; the rows themselves fold out under „Zeilen anzeigen“ (show rows).
   Each candidate links to its TMDB page, and clicking its poster shows it larger. Episodes that could not be found
   appear under **Nicht zugeordnet** (not matched). Wrong matches can be changed or reset under **Zuordnungen**
   (matches).

Matching needs your [TMDB token](tmdb.md). Each account keeps up to 200,000 Netflix rows; an upload that would go
beyond that is refused. Titles longer than 500 characters are cut.

## WatchSwifty export

Every user can take their own data along: as a copy, or to move to another WatchSwifty server.

1. **Export:** **Konto → Import → Daten exportieren** (account → import → export data) downloads
   `watchswifty-export-<date>.json`.
2. **Read it back:** on the other server, upload the file under **Konto → Import → Export einlesen** (read an export;
   the page is called **Aus Datei importieren**, import from a file). The titles are fetched from TMDB in the
   background, so that account needs a [TMDB token](tmdb.md). Titles that cannot be matched for certain appear under
   **Zu prüfen** (to review).

The file holds everything you recorded about series and movies: viewings (also repeated and undated ones), ratings,
comments on titles and seasons, **Beobachten** (follow), **Ausgeblendet** (hidden) and **Später ansehen** (watch
later). It does not hold your account, settings, password, tokens or e-mail address, nor the rows and matches of the
Netflix import. The file is not encrypted.

### Reading it into an account with data

An import never deletes viewings, ratings or comments. Reading the same file again changes nothing.

- **Viewings** already there (same movie or episode, same day ±1) are not added again. Each of them stands for one
  viewing of the file, so an episode watched three times stays watched three times.
- **Ratings** of the file replace existing ones. **Comments** are appended unless the text is already there.
- **Beobachten** starts on the day of the import, so older episodes are not reported as new.
- **Ausgeblendet** is only taken over for series that were not in the library before. New viewings show a hidden series
  again.
- **Später ansehen** keeps the original day. Titles you watched after that day are not put on the list again, and
  new viewings from the file dated on or after the day of adding take a title off your list. Offers of
  the streaming services appear after the next daily run.

### File format

JSON in UTF-8, at most 20 MB and 20,000 titles. Everything except `format`, `version`, `kind` and `title` is optional;
empty values are left out.

```json
{
  "format": "watchswifty-export",
  "version": 1,
  "exported_on": "2026-12-25",
  "titles": [
    {
      "kind": "series", "title": "Severance", "year": 2022, "tmdb_id": 95396, "imdb_id": "tt11280740",
      "rating": 9, "comment": "Great", "following": true,
      "season_comments": [{ "season": 1, "comment": "Strong finale" }],
      "watches": [
        { "season": 1, "episode": 3, "watched_on": "2024-05-10", "service": "apple_tv",
          "recorded_at": "2024-05-11T18:30:00Z" },
        { "season": 1, "episode": 3, "recorded_at": "2025-01-02T20:00:00Z" }
      ]
    },
    { "kind": "movie", "title": "Dune", "year": 2021, "tmdb_id": 438631, "watch_later_since": "2026-12-01" }
  ]
}
```

| Field | Meaning |
|---|---|
| `kind` | `series` or `movie` |
| `title`, `year`, `tmdb_id`, `imdb_id` | Identify the title; an export always contains `title` and `tmdb_id` |
| `rating`, `comment` | Rating 1–10 and comment on the title |
| `following`, `hidden` | `true` when the series is followed or hidden |
| `watch_later_since` | Day the title was put on **Später ansehen** (`YYYY-MM-DD`) |
| `season_comments` | Comments on seasons (`season`, `comment`) |
| `watches` | One entry per viewing; for series with `season` and `episode` |
| `watched_on` | Day of the viewing; missing when undated |
| `service` | Same values as in the CSV below |
| `recorded_at` | When the viewing was entered (UTC). **Weiterschauen** (continue watching) places undated viewings by it; missing for dated viewings from the Netflix import |

Titles with an unknown `kind` or without `title`, and series viewings without `season` or `episode`, are skipped; the
upload message says how many. Unknown fields are ignored. Newer servers read files of all earlier versions, see
[Compatibility](releases.md#data-export).

## Other trackers (standard CSV)

History from another tracker (Letterboxd, IMDb, Trakt, TV Time, Simkl, …) or a list of your own can be imported
under **Konto → Import → Aus Datei importieren** (account → import → import from a file) as a CSV in the WatchSwifty standard
format. The page offers an [example file](../Public/import/watchswifty-import-example.csv) to download.

```
type,title,year,tmdb_id,imdb_id,season,episode,watched_on,service,rating,comment
movie,Dune,2021,438631,,,,2024-03-02,netflix,8,Im Kino besser
episode,Severance,2022,,tt11280740,1,3,2024-05-10,apple_tv,,
series,Severance,2022,,tt11280740,,,,,9,
```

| Column | Required | Meaning |
|---|---|---|
| `type` | yes | `movie`, `episode` or `series` |
| `title` | yes | Movie or **series** title (for `episode` the series title, not the episode name) |
| `year` | no | Release year of the movie, first air year of the series |
| `tmdb_id` | no | TMDB id of the movie or series (not of the episode) |
| `imdb_id` | no | IMDb id `tt…` of the movie or series; an episode's own IMDb id is resolved to its series |
| `season`, `episode` | for `episode` | Season and episode number (season 0 = specials) |
| `watched_on` | no | `YYYY-MM-DD` (a time after it is ignored), `DD.MM.YYYY`, `M/D/YY` |
| `service` | no | `netflix`, `prime_video`, `disney_plus`, `apple_tv`, `hbo_max`, `paramount_plus`, `wow`, `crunchyroll`, `cinema`, `purchased`, `other`; names like „Amazon Prime“ are recognised too, anything unknown becomes `other` |
| `rating` | no | 1–10; decimals are rounded |
| `comment` | no | Free text |

- Column names are case-insensitive, their order does not matter, and other columns are ignored. Lines above the
  header row are skipped. `,` and `;` both work as separators (German Excel), and so do UTF-8 and Windows-1252.
- Every `movie` and `episode` row is **one viewing**: a movie watched twice gets two rows. A row without a date (or
  with a future date) gives a viewing without a date. A `series` row adds the series to the library with its rating
  and comment, without a viewing.
- Rating and comment belong to the title, whichever row they are in.
- Rows with an unknown type, without a title, or (`episode`) without season and episode number are skipped. The upload
  message says how many. Files can be up to 5 MB.
- Matching: with `tmdb_id` or `imdb_id` the title is taken directly, as long as its title or year (±1) matches the
  file; otherwise it goes to **Zu prüfen** (to review). Without an id, title and year are searched as for Netflix.
  Unclear titles can be picked from suggestions there, searched with other words or skipped. Episodes TMDB does not
  list are counted per series („… Episoden nicht gefunden“, episodes not found).
- Importing the same file again does not create duplicate viewings (same movie or episode within ±1 day, or any viewing
  for an undated row). A new upload replaces the list on the page, but viewings already created stay.

### Converting exports

- **Letterboxd** (`diary.csv`): rename `Name` → `title`, `Year` → `year`, `Watched Date` → `watched_on`,
  multiply `Rating` by 2 → `rating`, and add a column `type` with `movie` in every row.
- **IMDb** (ratings export): rename `Const` → `imdb_id`, `Your Rating` → `rating`, `Title` → `title`, `Year` → `year`,
  and set `type` from `Title Type` (`Movie` → `movie`, `TV Series`/`TV Mini Series` → `series`). For movies,
  `Date Rated` → `watched_on` if the rating date should count as the viewing date.
- **Trakt, TV Time, Simkl**: these usually export ids. Fill in `tmdb_id` (or `imdb_id`), `season`, `episode` and the
  date, and put one row per watched episode.

Matching needs your [TMDB token](tmdb.md).

## Importing again

Importing the same (or a newer) export again does not create duplicates. A file saved again in (German) Excel, with
`;` as separator and dates as `DD.MM.YYYY`, is recognised as well.
