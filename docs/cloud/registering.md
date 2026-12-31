# Registering SpinRack with a cloud

A cloud only answers an app it knows. Registering gives SpinRack an id for that
cloud; the id goes in `Makefile.local`, and the next build shows the cloud. It
is not a secret (signing in uses PKCE, and there is none in the app), but it
stays out of the repo. With no id, nothing about that cloud shows.

Registering means an account and the cloud's developer terms, so it is Ryan's.

## Dropbox

Free. Up to 50 people can sign in before Dropbox has to approve the app; see
"Before the App Store" below.

1. Open <https://www.dropbox.com/developers/apps>, sign in and press **Create app**.
2. Choose **Scoped access**, then **Full Dropbox**, and name it `SpinRack`.
   (App folder would only see a new, empty folder.)
3. On **Permissions**, tick `files.metadata.read` and `files.content.read`
   (`account_info.read` is already on). Press **Submit**. Nothing that writes.
4. On **Settings**, copy the **App key**. Leave the App secret alone: SpinRack
   never uses it.
5. Still on **Settings**, under **OAuth 2**, add the redirect URI
   `db-APPKEY://2/token` with the key in place of APPKEY, and leave
   **Allow public clients** on **Allow**.
6. Under **Development users**, press **Enable additional users**, so the
   account that made the app isn't the only one that can sign in.
7. Put this line in `Makefile.local`: `DROPBOX_APP_KEY = <the key>`

**Before the App Store:** press **Apply for production** on the app's page
before a release with Dropbox in it. Two weeks after the 50th person, new
sign-ins stop until it is approved.

## OneDrive

Rules read on 31 December 2026. Free. Personal accounts have no review and no
published limit on people. New work and school sign-ins mostly stop at "needs
admin approval": Microsoft treats a new app from an unverified publisher as
risky, and verifying takes a partner account. Comics are mostly in personal
OneDrives, so leave that.

1. Sign up at <https://azure.microsoft.com/free>. Microsoft wants a phone and a
   card, may hold $1 for a moment, and charges nothing for an app registration.
   Needed because since June 2024 an app has to belong to a directory, which
   the sign-up makes.
2. At <https://entra.microsoft.com> open **Entra ID** → **App registrations** →
   **New registration**. Name it `SpinRack`, choose **Any Entra ID Tenant +
   Personal Microsoft accounts**, leave the redirect URI empty, press **Register**.
3. **Authentication** → add the platform **iOS / macOS**, bundle id
   `com.ryanhaines.gutter`. It shows `msauth.com.ryanhaines.gutter://auth`,
   which every build of SpinRack uses.
4. **API permissions** → **Microsoft Graph** → **Delegated**: `Files.Read`
   (`User.Read` is already there). Nothing that writes, and not `Files.Read.All`:
   folders other people shared stay out.
5. Copy the **Application (client) ID** into `Makefile.local`:
   `ONEDRIVE_CLIENT_ID = <the id>`

From 1 April 2027 Microsoft stops handing out download addresses that need no
sign-in. SpinRack takes both answers (`OneDriveDrive._ask`), the new one tried
only against the stand-in: open a comic from a real OneDrive after that day.

## Google Drive

Rules read on 31 December 2026. Free. SpinRack asks for `drive.file`: it can
open only the comics a person picks on Google's own page. That permission is
"non-sensitive", so there is no security check, no warning page and no limit of
100 people.

Reading a whole Drive (`drive.readonly`) is "restricted". Google keeps it for
backup, productivity and reporting apps, a comic reader is not on that list, and
an app that has it may need a paid security check every year. Don't add it.

What a person notices: they choose comics, not a folder (a picked folder comes
without its files), and come back to pick new ones. A file called only `001.cbz`
has no folder to name its series.

1. Make a project at <https://console.cloud.google.com>. Turn on the **Google
   Drive API** and the **Google Picker API**.
2. **Google Auth Platform**: audience **External**, name `SpinRack`, home page
   and privacy page on `getgutter.app`. Under **Data access** add only
   `.../auth/drive.file`.
3. **Clients** → **Create client** → **iOS**, bundle id `com.ryanhaines.gutter`.
   Copy the client ID into `Makefile.local`: `GOOGLE_CLIENT_ID = <the id>`
4. Under **Audience**, add your own address as a test user and try a build.
   While the app is in **Testing**, sign-ins last 7 days.
5. Before the App Store: prove `getgutter.app` is yours in Google Search
   Console, press **Verify branding**, then **Publish app**. Without that check
   people see the web address where the name and logo should be.

**Try first with a real account**, because only Google can answer these:

- An iOS client may open the picking page (`trigger_onepick`). Google's guide
  neither says so nor rules it out.
- What was picked shows in the library, also on a second device.
- A CBZ and a CBR can be ticked on that page.
- After Sign out on one device, whether the other must sign in again.

## Trying a build

On the iPad: More, Servers, **Open Dropbox** (or **Open a cloud drive**, with
more than one). Sign in on the cloud's own page, open
the folder the comics are in and press **Use this folder**. In Google Drive, pick
the comics on Google's page instead.
