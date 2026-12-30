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

Free to use, and no review for personal accounts, but the sign-up asks for a
phone and a card to check who you are. Work accounts mostly need their
company's admin to allow the app.

1. Sign up for Azure at <https://azure.microsoft.com/free>, then open **App
   registrations** at <https://entra.microsoft.com> and press **New registration**.
2. Name it `SpinRack` and choose **Accounts in any organizational directory and
   personal Microsoft accounts**. Leave the redirect URI empty.
3. **Authentication** → **Add a platform** → **iOS / macOS**, bundle id
   `com.ryanhaines.gutter`. It shows `msauth.com.ryanhaines.gutter://auth`,
   which every build of SpinRack uses.
4. **API permissions** → **Microsoft Graph** → **Delegated**: `Files.Read`
   (`User.Read` is already there).
5. Copy the **Application (client) ID** into `Makefile.local`:
   `ONEDRIVE_CLIENT_ID = <the id>`

Microsoft changes how downloads are addressed on 1 April 2027. SpinRack takes
both answers (`OneDriveDrive._ask`), the new one only against the stand-in: try
it after that day.

## Google Drive

Free at this size, but reading a whole Drive is a "restricted" permission.
Until Google approves the app: a warning page at every new sign-in, and at most
100 people ever. Google says about 6 weeks, with a video and a verified domain;
some apps have been sent to a paid yearly security check.

1. Make a project at <https://console.cloud.google.com> and turn on the
   **Google Drive API**.
2. **Google Auth Platform**: audience **External**, name `SpinRack`; under
   **Data access** add `.../auth/drive.readonly`; under **Audience** add your
   own address as a test user. While it is in **Testing**, sign-ins last 7 days;
   **Publish app** ends that, and the warning page stays.
3. **Clients** → **Create client** → **iOS**, bundle id `com.ryanhaines.gutter`.
4. Copy the client ID into `Makefile.local`: `GOOGLE_CLIENT_ID = <the id>`

## Trying a build

On the iPad: More, Servers, **Open Dropbox** (or **Open a cloud drive**, with
more than one). Sign in on the cloud's own page, open
the folder the comics are in and press **Use this folder**.
