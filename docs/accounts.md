# Accounts

WatchSwifty has several users with separate data. The first admin is created from `ADMIN_USERNAME` and
`ADMIN_PASSWORD` on the very first start (see [Installation](installation.md)). After that the admin creates accounts
under **Admin → Users** (Benutzer) or, with [mail](email.md) set up, invites people by mail: they choose their
password themselves, the link is valid for 7 days. With [single sign-on](sso.md), accounts can also be created on the
first sign-in through the provider.

Admins never act on their own account under **Admin → Users**; their own password changes under **Account**. Granting
admin rights (a new admin account or “Make admin” (Zum Admin machen)) and setting the password of, or an SSO link for,
another admin first need a confirmation that it is really them: the page asks for the admin's password, or for a
sign-in through the provider for accounts without a password, and the confirmation lasts 5 minutes. In the [App
API](app-api.md) these requests carry the admin's current password. This way a stolen device or session cannot create
a second admin and use it to take over the owner's account.

Every user enters their own [TMDB token](tmdb.md) and, optionally, their e-mail address under **Account** (Konto).
Changing the address requires the current password. Admins only see other users' addresses shortened, for example
`p•••@example.org`.

## Streaming services

Under **Account → Streaming services** (Konto → Streamingdienste) every user picks their country and the services they
subscribe to; the list of services comes from TMDB, so a [TMDB token](tmdb.md) is needed to choose. New accounts start
with the country in `TMDB_LANGUAGE` (see [Configuration](configuration.md#language)); the list always shows the
services of the chosen country. Your services are shown first, with a green ✓, in the block **Availability**
(Verfügbarkeit) on series and movie pages and on **Watch later** (Später ansehen). Changing the country fetches the
availability of your list for it in the background.

## Watch later

**+ Later** (+ Später) in the search or **Watch later** (Später ansehen) on a series or movie page puts a title on
your list. The page **Watch later** splits it into **On your services** (Bei deinen Diensten) and the rest, with where
the rest can be watched. A title leaves the list as soon as you record a watch; imported watches only count when they
are dated on or after the day you added the title, so importing an old history does not empty the list. With the
notification “When a title from “Watch later” becomes available on one of my services” you get a message when a listed
title arrives at one of your services (see [Notifications](notifications.md)).

## Forgot password

If [mail](email.md) is set up and the user has an address under **Account**, no admin is needed: choose “Forgot
password?” (Passwort vergessen?) on the sign-in page, enter the username and open the link from the mail (valid for
one hour). An admin can also reset other users' passwords under **Admin → Users**.

Without mail, or when nobody can sign in any more (including the only admin), set the password on the server:

```bash
docker exec -it watchswifty /app/docker-entrypoint.sh reset-password <username>
```

The command asks for the new password twice without echoing it, so it ends up neither in the shell history nor in
`.env`. A changed `ADMIN_PASSWORD` in `.env` does not help here, because it is only used on the first start.

## Sessions and apps

A web session stays signed in as long as it is used; every use extends it by 30 days, and a session unused for 30 days
ends. Signing in starts a new session. The database holds only a fingerprint of the session cookie, so a copy of it
cannot be used to sign in. Apps connect through the browser and get a device token valid for 90 days, see [App
API](app-api.md). Under **Account → Devices** (Konto → Geräte) users sign out apps or create a token for scripts.
