# Notifications

WatchSwifty can tell you about new episodes of the series you follow (**🔔 Follow**, Beobachten), by mail or through a
webhook. Everything is optional: without setup nothing changes.

## What you get

Under **Account → Notifications** (Konto → Benachrichtigungen) every user picks any of three notices:

- **as soon as a new episode becomes known** (sobald eine neue Folge bekannt wird): TMDB lists an episode that was not
  there when you started following the series
- **3 days before it airs** (3 Tage vor der Ausstrahlung): sent when the air date is 1 to 3 days ahead
- **on the day it airs** (am Tag der Ausstrahlung)

and, independently, **When a title from “Watch later” becomes available on one of my services** (Wenn ein Titel aus
„Später ansehen“ bei einem meiner Dienste verfügbar wird).

Only regular episodes of followed series count, also when the series is hidden in your library; specials (season 0)
do not. Everything due on a day arrives in **one** message per user, grouped by series, with episode, title and date
and a link to the series when WatchSwifty knows its own address (mail settings or SSO).

Good to know:

- Following a series does not report the episodes TMDB already lists; they still get the two reminders.
- The dates are TMDB's. For US series that is often one day before the episode is available elsewhere.
- A postponed episode gets its reminders again for the new date; “newly announced” (neu angekündigt) comes only once.
- If sending fails, the same items go out with the next daily run. A reminder for a day that has passed is dropped.
- The notice **New device connected** (Neues Gerät verbunden) uses the same channel and cannot be switched off.

### Watch later availability

A title on **Watch later** (Später ansehen) is reported once per service when it appears there in a subscription or
for free (with ads) in your country; renting or buying never triggers a message. Titles that already run at your
services when you add them, choose a new service, change the country or switch the notification on are not reported.
If a title leaves a service and comes back later, you hear about it again. Your services are set under **Account →
Streaming services** (Konto → Streamingdienste, see [Accounts](accounts.md#streaming-services)); the data comes from
JustWatch through TMDB (see [TMDB](tmdb.md#streaming-availability)).

## Daily run

Once a day WatchSwifty refreshes running series and the availability of titles on watch later lists from TMDB and then
sends notifications. The admin sets the time under **Admin → System → Notifications** (Benachrichtigungen, default
07:00). It uses the server's time zone, so set `TZ` in the container, for example `TZ=Europe/Berlin` (see
[Configuration](configuration.md)); the page shows the zone in use and the next run. After a restart the run is
repeated at once only when the last one is more than 24 hours old.

## Channels

- **E-mail** (E-Mail): needs [mail](email.md) set up by the admin and your own address under **Account** (Konto).
- **Webhook (KNot)**: needs the admin's webhook address and your own key.

When both are available you choose one; when your choice is not available any more, the other one is used.
Password resets, invitations and SSO links are always sent by mail, never through the webhook.

## KNot webhook

[KNot](https://github.com/nexus421/KNot) is a small webhook-to-mail bridge. WatchSwifty sends
`POST <address>` with the header `X-API-Key: <key>` and the JSON body `{"subject": "…", "body": "…"}`; KNot turns it
into a mail to the recipient configured for that key.

1. In KNot, add one target per person with their mail address and a key from `java -jar knot.jar key`.
2. As admin, enter the hook address (for example `https://knot.example.lan/hook`) under **Admin → System →
   Notifications**. Addresses with user info, `?…` or `#…` are rejected; the key belongs in the header.
3. Give each person their key. They enter it under **Account → Notifications** (no password needed) and can send a
   **test message** (Testnachricht).

The key is stored encrypted and never shown again. WatchSwifty waits up to 60 seconds for KNot (it delivers the mail
while the request is open) and does not follow redirects.

## App API

The same settings are available under `/api/v1/me/notifications` and, for admins, `/api/v1/admin/notifications`; see
[App API](app-api.md).
