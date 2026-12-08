# WatchSwifty – Jahresrückblick (Kurz-Design)

Stand: 2026-12-08 · Status: vom Nutzer freigegeben (Mockup `.dev/mockups/jahresrueckblick-2026.html`, Filter-Regel A)

**Warum:** Die Statistik ist zum Nachschlagen da (Kennzahlen, Diagramme, Listen). Der Nutzer möchte zusätzlich einen
Rückblick pro Jahr, der das Jahr als Geschichte erzählt – große Karten mit je einer Aussage, ähnlich „Wrapped“.

## Umfang [Nutzer, 2026-12-08]

Eine Seite **„Jahresrückblick“** pro Jahr unter `/stats/rueckblick?year=2026` (ohne `year`: das laufende Jahr). Karten
in voller Bildschirmhöhe mit Scroll-Snap, ohne JavaScript, im Look der App. Auf der Statistikseite führt ein Link
„Jahresrückblick 2026“ dorthin, wenn ein Jahr gewählt ist. Im laufenden Jahr steht „Stand 8. Dezember“ dabei.

**Nachtrag-Filter (Regel A, Nutzer):** Ein Tag, an dem zusammen mehr als **16 Stunden** gesehen wurden, gilt als
Nachtrag-Tag; alle Sichtungen dieses Tages fallen aus dem Rückblick. Dieselbe Folge (derselbe Film) mehrfach am selben
Tag zählt im Rückblick einmal *(Claude: fängt doppelte Klicks ab; vor der 16-Stunden-Prüfung angewendet)*. Nachträge
zählen damit wie Sichtungen ohne Datum: gar nicht – auch nicht in Gesamtzeit, Listen und Monaten *(Claude: sie gehören
vermutlich gar nicht in dieses Jahr)*. Ein dezenter Hinweis nennt, wie viele Sichtungen an wie vielen Tagen
herausgefiltert wurden und wie viele doppelt abgehakte Sichtungen wegfielen – nur die Ursachen, die vorkamen. Die Statistikseite bleibt unverändert. Unbekannte Laufzeiten zählen bei der Prüfung als 0.

Bulk-Markierungen („Ganze Staffel“, „Ganze Serie“, „Bis hier gesehen“) sind schon heute ohne Datum und spielen keine
Rolle.

## Karten

Reihenfolge wie im Mockup; eine Karte ohne Daten entfällt *(Claude)*. Alles bezieht sich auf die gefilterten
Sichtungen des Jahres.

1. **Dein Jahr:** Zeit (Std., ≈ Tage ab 1 Tag), Folgen, Serien, Filme, Tage mit Sichtungen; Veränderung gegenüber dem
   Vorjahr (Vorjahr mit demselben Filter) wie auf der Statistikseite.
2. **Serie des Jahres:** die Serie mit der meisten Zeit, Stunden und Folgen; Abstand zur zweiten.
3. **Top 5 Serien** nach Zeit (wie „Längste Serien“).
4. **Deine besten Filme:** bis 5 Filme, nach eigener Bewertung (unbewertet zuletzt), dann Zeit.
5. **Monate:** Zeit pro Monat, Rekordmonat hervorgehoben, ruhigster Monat genannt; im laufenden Jahr sind spätere
   Monate „offen“.
6. **Rekordtag:** der Tag mit der meisten Zeit (Gleichstand: mehr Sichtungen, dann früher), Zeit, Folgen und Filme,
   der meistgesehene Titel des Tages mit Poster und die übrigen Titel.
7. **Dranbleiben:** längste Folge von Tagen mit Sichtungen (ab 2 Tagen), mit Zeitraum. **Binge des Jahres:** die
   Staffel mit mindestens 6 erschienenen regulären Folgen, deren Folgen alle im Jahr gesehen wurden, mit dem kürzesten
   Abstand erste–letzte Folge (höchstens 7 Tage; Gleichstand: mehr Folgen); dazu die zweitschnellste.
8. **Lieblingstag:** Zeit pro Wochentag (Mo–So), stärkster Tag hervorgehoben.
9. **Neu und fertig:** Serien, deren erste datierte Sichtung überhaupt im Jahr liegt und die weder Sichtungen ohne
   Datum noch Sichtungen an einem Nachtrag-Tag des Jahres haben (beides heißt: schon vorher gesehen; Anzahl, bis 8
   Poster); Serien, die im Jahr komplett wurden: jede bis Jahresende (bzw. heute) erschienene reguläre Folge mindestens
   einmal gesehen, und der Tag, an dem die letzte noch fehlende Folge erstmals gesehen wurde, liegt im Jahr und ist
   kein Nachtrag-Tag *(Claude, nach dem Review: so ändert sich ein vergangener Rückblick nicht, wenn später eine neue
   Staffel erscheint; Binge zählt ebenso nur bis Jahresende erschienene Folgen)*; Wiederholungen (Sichtungen von Folgen/Filmen, die schon an einem
   früheren Tag gesehen wurden) mit dem häufigsten Titel.
10. **Dein Geschmack:** Top 5 Genres nach Zeit (ein Titel zählt bei jedem Genre), Dienste mit Anteil an der Zeit.
11. **Bewertet und aktuell:** Durchschnitt der Bewertungen der im Jahr gesehenen bewerteten Titel, die Titel mit der
    höchsten Bewertung (bis 4). „Immer am Ball“: Folgen, die im Jahr erschienen und spätestens am Tag nach der
    Ausstrahlung gesehen wurden, von allen im Jahr erschienenen und gesehenen Folgen; häufigste Serie dabei.
    „Zeitreise“: ältester gesehener Titel (Erscheinungsjahr) und das Jahrzehnt mit den meisten Sichtungen.
12. **Auf einen Blick:** Zusammenfassung (Zeit, Folgen/Filme, Serie und Film des Jahres, Rekordmonat, Lieblingstag,
    Top-Genre, Hauptdienst).

Leeres Jahr: „Für 2026 gibt es nichts zurückzublicken.“ Jahre außerhalb 1…9999 zählen als das laufende Jahr.

## Ansätze

| Thema | Gewählt | Verworfen |
|---|---|---|
| Nachtrag-Filter | A: Tag über 16 Std. fällt ganz heraus (Nutzer) | B: nur die Serie über 16 Std. (versagt bei mehreren nachgetragenen Serien); C: ausdrückliche Markierung beim Abhaken (neue Daten, hilft nicht für Bestand) |
| Berechnung | eigener `YearReviewService` mit einer SQL-Projektion der Sichtungen des Jahres (plus Vorjahr) und den Folgen gesehener Serien | `StatsService` erweitern (andere Zählregeln wegen Filter, wird unübersichtlich) |
| Darstellung | Seite mit Scroll-Snap-Karten, serverseitig | Story-Ansicht mit JavaScript (Projekt hat keinen JS-Build) |

**App-API** *(Claude: neue Funktionen kommen in beide Zugänge)*: `GET /v1/stats/review?year=2026`, Schema
`YearReview` mit denselben Daten wie die Seite (Texte und Formatierung macht der Client). Keine neuen Enum-Werte.

**Nicht-Ziele:** teilbares Bild oder öffentlicher Link, Benachrichtigung „Dein Rückblick ist da“, Filter auf der
Statistikseite, Rückblick über alle Jahre.

## Tests

`YearReviewTests`: Filter (Tag über 16 Std. fällt heraus, genau 16 Std. bleibt, Doppelklick zählt einmal, Hinweiszahlen),
Vorjahr mit Filter, Top-Listen und Filmreihenfolge, Rekordtag, Streak über Monatsgrenze, Binge (Schwelle 6 Folgen,
höchstens 7 Tage), Wochentage, neu/fertig/Wiederholung, Bewertungsschnitt, „Immer am Ball“, ältester Titel, leeres
Jahr, Isolation (fremde Sichtungen zählen nicht). Seite: Rendering mit Daten, leeres Jahr, Link auf der Statistikseite.
API: Antwort für ein Jahr, ohne Token 401.

## Dem Builder überlassen

Genaue Texte der Karten, Farben/Abstände im Rahmen der App-Tokens, Anzahl Poster je Reihe.
