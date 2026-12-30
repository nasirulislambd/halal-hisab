# Halal Hisab

A personal income and expense tracker for Android, Windows and the web (for the iPhone).
No ads, not on the Play Store, and all data stays on your own devices (plus your own Google Drive, if you turn on
backup or sync). Built with Flutter. The app is in English by default, with a full Bangla option.

## Install on a phone

GitHub builds the APK automatically (5–6 minutes after every push to `main`).

1. On the phone, open the **Releases** page in the browser (no GitHub account needed):
   https://github.com/nasirulislambd/halal-hisab/releases/latest
2. Under **Assets**, tap the first `halal-hisab-....apk` file to download it
   (for a very old phone, take `...-old-phones.apk`).
3. Open the downloaded file. If Android asks to allow "Install unknown apps" for the
   browser, allow it, then tap **Install**.
4. If Play Protect shows a warning, tap **More details → Install anyway**
   (it shows this because the app is not from the Play Store).
5. Install new versions the same way. Your data stays.

## Install on a Windows computer

The Windows app is the full app (every feature of the phone app), running on its own; it
does not need the phone. GitHub builds it together with the APK.

1. Open https://github.com/nasirulislambd/halal-hisab/releases/latest on the computer.
2. Download `halal-hisab-...-setup.exe` and open it. It installs for your Windows
   user only (no administrator rights) and adds Halal Hisab to the Start menu.
3. If Windows shows "Windows protected your PC", click **More info → Run anyway** (it shows
   this because the app is not from the Microsoft Store and not code-signed).
4. Install new versions the same way. Your data stays (it is kept in
   `%APPDATA%\Nasirul Islam\Halal Hisab`, not in the program folder).

The `-portable.zip` file is the same app without installing: unzip it anywhere and open
`HalalHisab.exe`. Needs Windows 10 (version 1809 or later) or Windows 11, 64-bit.

On a computer the app shows Overview and Transactions side by side. Shortcuts: **Ctrl+E**
new expense, **Ctrl+I** new income, **Ctrl+F** filter, **Esc** ends selecting. Reports and
backups are saved as files (with an **Open** button) instead of shared. The app lock can
use **Windows Hello** (face, fingerprint or the Windows PIN).

## Use on an iPhone (web version)

The web version is the same app running in the browser, made for Safari on the iPhone (it
also works in any modern browser). There is no server of ours behind it: the site only
delivers the app's files, and the data is kept in the browser's own storage on that device.

1. On the iPhone, open **https://halalhisab.mdnasirulislam.com** in **Safari** (the same
   app also opens on `https://halal-hisab.pages.dev`; each address keeps its own data).
2. Tap **Share** → **Add to Home Screen** → **Add**.
3. **Always open it from the Home Screen icon**, not from a Safari tab. The Home Screen app
   has its own storage, which iOS keeps (iOS can clear the data of a site used only in a
   Safari tab after 7 days of Safari use without visiting it). Data in a Safari tab and in
   the Home Screen app are separate.
4. Turn on **⋯ → Sync phone & computer** (and/or Drive backup) with the same Google account
   as the phone, so the data is also in your Drive.

Notes:

* It opens and works without internet (an offline copy of the app is kept on the device).
  A new version is picked up automatically the next time it opens with internet.
* The app lock is the PIN only (a web page cannot use Face ID).
* Reports and backup files go to the iPhone's share sheet (Save to Files, AirDrop, apps)
  or are downloaded (Files → Downloads).
* Google sign-in: the first time, Google's page opens and comes back to the app. Google gives
  a web page access for 1 hour at a time, so when it runs out the app quickly visits Google
  again when it opens or comes back to the front (nothing to tap; the screen blinks once).
* "Use from PC" is a feature of the Android app only (the web version cannot run a server).

## Sync between phone and computer

**⋯ → Sync phone & computer**: turn it on in the phone app and in the Windows app (and in
the web version on an iPhone, if you use it), with the same Google account. Then both always have the same data: whatever is added, changed or
deleted on one appears on the other, within about a minute while both are online.

* Both apps share one file in your Drive: `Halal Hisab Backup/halal_hisab_sync.json`.
* Every category and transaction has an id that is the same on every device, plus the time
  it was last changed. A delete is remembered (a "tombstone"), so it reaches the other device.
* Syncing combines the two sides record by record. **If the same entry was changed on both
  before they synced, the later change wins.** Different entries are never lost.
* Two categories with the same name (made separately on each device) become one; a category
  deleted on one device comes back if the other still uses it; entries added to a category
  that the other device merged into another one follow the merge.
* The first time sync is turned on where both this device and Drive already have different
  entries, the app asks: **Combine both** or **Use Drive's data** (this device only).
* It works offline: changes wait and are sent when the internet is back. The Windows app sends
  waiting changes before it closes.
* App lock, language, theme and backup settings stay separate on each device.
* Sync runs when the app opens or comes back to the front, a few seconds after every change,
  and every minute while the app is on screen (a quick "did the file change?" check).

## Features

* Overview with balance, income, expense and a donut chart by category.
  Tap a slice to see its amount; tap the popup to see its entries.
* Transaction list grouped by day. No swipe-to-delete; deleting always asks first, and the
  Undo bar closes by itself after a few seconds.
* **Select many transactions** (long press, then tap more) and move them all to another
  category or sub-category (existing or new), or delete them, with Undo.
* **Sub-categories** (optional, one level): e.g. Transport › Rickshaw. A main category can be
  made a sub-category of another (its transactions go with it), a sub-category can become a
  main category again, and any category can be merged into another. The chart and the
  filter count a main category together with its sub-categories. In the filter and the report
  the arrow next to a main category opens its sub-categories, to pick just one of them.
* The most used categories come first when adding an entry (recent use counts more).
* Period chips (all time, which is where the app opens, this week, this month, last month, this year, last year, custom) and a filter
  (date, type, category, note text) with an on/off switch.
* Report as PDF or Excel (.xlsx), by date or by category. The Excel file imports back into the app.
* **Loans** tab: money taken and given, each with a name, date and note. Tick a loan when it is
  paid back (the app asks the day); it stays in the list. Loans count in the balance, on the day
  they were taken or given and the other way round on the day they were paid, and never as income
  or expense. They are part of sync, the JSON backup and the PDF / Excel report (not the CSV).
  **Move to Loans** (in a category's menu, or "Bring entries from a category" on the Loans tab)
  turns existing entries of any category into loans: you check the list first, a repayment can be
  joined to its loan, the balance stays the same, and it can be undone right after.
  Once there is a loan, every synced device needs a version with loans; an older one asks for an
  update instead of syncing.
* **Automatic Google Drive backup**: daily, every 3 days, weekly or monthly.
* **Bulk import** from CSV, Excel (.xlsx) or PDF, including the old Bookkeeper app's PDF
  and bank statements, with column matching, category matching and a preview.
* **Use from PC**: see, add, edit and delete entries from a computer's browser on the same
  WiFi (see below).
* English and Bangla (with Bangla or English digits), light and dark theme.
* The Halal Hisab logo as the app icon (adaptive, with a themed icon on Android 13+), and a
  short logo animation when the app opens.

## Privacy and security

* The app uses the internet **only** for Google Drive backup, and only while that switch
  is on (Backup & restore screen). "Use from PC" works only inside the local WiFi. There are no ads, analytics or servers of ours.
* Drive access uses the `drive.file` scope: the app can only see the files it created
  (the "Halal Hisab Backup" folder), nothing else in your Drive.
* The database is only touched through parameterised queries (no SQL is built from text).
* Imported files are only read, never run. .xlsx and .pdf contents are unpacked with a size
  limit (no "zip bombs"), and CSV export guards notes that start with `=`, `+`, `-` or `@`
  so Excel does not run them as formulas.
* Every GitHub build lists the APK's permissions and fails if anything outside the list
  below shows up.
* Permissions: INTERNET (Drive backup, Use from PC on the local WiFi), FOREGROUND_SERVICE /
  POST_NOTIFICATIONS / WAKE_LOCK (Use from PC while a computer is connected), USE_BIOMETRIC
  (app lock). The build fails if anything else appears.
* `allowBackup=false`: Android's own cloud backup and phone-to-phone transfer never copy
  the database. Use Drive backup or a JSON backup file to move to a new phone.

## Use from PC (same WiFi)

1. Put the phone and the computer on the same WiFi (or connect the computer to the phone's hotspot).
2. In the app: **⋯ → Use from PC**, turn the switch on (it stays on). While the app is open
   the screen shows an address such as `192.168.1.7:8080` and a 4-digit code.
3. Type the address in the computer's browser (Chrome / Edge), then the code.

The page has the same features and look as the app, laid out for a big screen:

* Overview and transactions side by side: balance, the donut chart by category (click a
  slice or a row for its popup and entries), the period chips and the filter.
* Add and edit entries with the calculator keys (+ − × ÷ =), the most used categories first,
  and new categories or sub-categories made on the spot (shortcuts: **E** expense, **I** income).
* Tick entries to **Move** them to another category or **Delete** them, each with **Undo**.
* **⋯ → Categories**: add, rename, recolour, add sub-categories, make a category a
  sub-category (or a main one again), merge, delete.
* **⋯ → Report**: PDF (through the browser's "Save as PDF") or Excel, by date or by category.
* **⋯ → Backup & import**: download a backup (JSON or CSV); import a CSV, Excel, PDF or
  backup file, or pasted CSV text, after a preview, with **Undo this import**; the AI master
  prompt with a copy button.
* **⋯ → Settings**: language, Bangla digits and theme for that computer.

The balance on the page includes loans; adding or ticking a loan is done in the app itself.

Every change is saved straight into the phone's database; changes made on the phone appear
on the page within a few seconds. Replacing all data with a file is only possible on the phone.

When it runs:

* With the switch on, the phone listens for a computer **only while the app is open**.
* Once a computer is connected you can close the app: it keeps serving the computer in the
  background, with a small notification ("A computer is connected") and a **Disconnect**
  button. The Wi-Fi is kept awake meanwhile, which uses a little battery.
* When the last computer disconnects (Disconnect on the page or in the notification, or 10
  minutes without hearing from it), the background part stops. With the app closed and no
  computer connected, nothing runs in the background.

How it stays private:

* It answers only devices on the local network (192.168.x.x, 10.x.x.x, 172.16–31.x.x).
  Nothing goes to the internet and there is no hosting or cloud.
* Nothing can be read without the code. The code changes every 5 minutes; a connected
  computer stays connected, a new or returning one needs the current code.
* After 5 wrong codes a new code is made and new connections must wait (1, 2, 4 … up to
  30 minutes). The phone shows how many wrong codes were typed; **New code** on the phone
  lifts the wait.
* Requests through another host name (DNS rebinding) or from another web page (Origin
  check, JSON-only API) are refused. The page has a strict Content-Security-Policy (only the
  page's own script may run, checked by its hash) and shows every name and note as plain text.
* Error answers carry no details, and Undo works only with the one-time ids the phone hands out.
* The computer keeps nothing: the page holds the data only while it is open.
* The connection is plain HTTP inside your network, so use it on your own WiFi, not on
  public WiFi.

## App lock

**⋯ → Settings → App lock**: a 4–8 digit password asked when the app opens, and again after
it was in the background for over a minute. It can also be opened with the fingerprint /
face or the phone's own screen lock. Only a salted, many-round SHA-256 hash of the password
is stored. Wrong passwords make you wait (30 s, then longer), even if the app is restarted.
Changing or turning off the lock asks for the current password first.

## Google Drive backup: one-time Google Cloud setup

Google only lets an app use Drive after it is registered. This is done once:

1. Open https://console.cloud.google.com with the Google account whose Drive should hold
   the backups.
2. Create a project named `Halal Hisab`.
3. Search for **Google Drive API** and click **Enable**.
4. Open **Google Auth Platform** → **Get started**: app name `Halal Hisab`, your e-mail as
   support and contact e-mail, audience **External**, then **Create**.
5. **Audience** → **Publish app** (otherwise Google asks you to sign in again every week).
6. **Clients** → **Create client** → type **Android**:
   * Package name: `com.nasirulislam.halal_hisab`
   * SHA-1: `5B:43:57:EF:43:A8:B5:5C:0D:3F:19:C4:E4:41:88:2D:E8:41:AC:72`

Nothing has to be copied into the app: Google recognises it by the package name and the
signing key. Then, in the app: **⋯ → Backup & restore → Back up to Drive**.

### For the Windows app (Drive backup and sync)

7. In the same project: **Clients** → **Create client** → type **Desktop app**, name
   `Halal Hisab` (this name is never shown in the app) → **Create**. Copy the **Client ID** and **Client secret**.
8. In GitHub: this repository → **Settings → Secrets and variables → Actions → New
   repository secret**, twice:
   * `GOOGLE_DESKTOP_CLIENT_ID` = the Client ID
   * `GOOGLE_DESKTOP_CLIENT_SECRET` = the Client secret
9. Build again (push to `main`, or **Actions → Build APK and Windows app → Run workflow**).

Google treats a desktop app's client secret as not secret (anyone with the app could read
it), so this is safe; it is kept as a GitHub secret only so it is not in the code. The
Windows app signs in through the computer's browser (the app listens once on `127.0.0.1`
for Google's answer, with PKCE), with the same `drive.file` scope, so it sees the same
"Halal Hisab Backup" folder as the phone. The sign-in is stored encrypted with Windows' own
data protection (DPAPI), readable only by the same Windows user. While the Google app is in
**Testing** (not published), Google asks to sign in again every 7 days.

### For the web version (Drive backup and sync on the iPhone)

10. In the same project: **Clients** → **Create client** → type **Web application**, name
    `Halal Hisab Web`.
    * **Authorized JavaScript origins**: every address the web version is opened on, e.g.
      `https://halalhisab.mdnasirulislam.com` and `https://halal-hisab.pages.dev`
      (no `/` at the end).
    * **Authorized redirect URIs**: the same addresses **with** `/` at the end, e.g.
      `https://halalhisab.mdnasirulislam.com/` and `https://halal-hisab.pages.dev/`.
      A missing one shows Google's "Error 400: redirect_uri_mismatch" on that address.
    * **Create**, then copy the **Client ID** (a web app has no secret to keep).
11. In GitHub: **Settings → Secrets and variables → Actions → Variables → New repository
    variable**: `GOOGLE_WEB_CLIENT_ID` = the Client ID (a secret with that name works too).
12. Build again. The app shows the exact address to register under **⋯ → Backup & restore**
    when the Google setup does not match.

The web version uses Google's sign-in for browser apps: the page goes to Google's sign-in
page, and Google sends it back to the registered address with a short-lived (1 hour) token
for the same `drive.file` scope, so it sees the same "Halal Hisab Backup" folder as the
phone and the computer. No refresh token and no client secret exist in the web version.

The backup is checked when the app is opened and when it is closed or sent to the
background. Entries can only change while the app is open, so no change is ever missed.
The last 10 backups are kept in Drive.

## Putting the web version online (Cloudflare Pages, free)

GitHub builds the web version with every push to `main` (job "Web version (iPhone)") and
puts it on Cloudflare Pages, which is free. One-time
setup:

1. Make a free account at https://dash.cloudflare.com (no domain needed).
2. Copy the **Account ID** (Workers & Pages → Overview, right side; or the long id in the
   dashboard's address).
3. **My Profile → API Tokens → Create Token → Custom token**: permission
   **Account → Cloudflare Pages → Edit**, then **Create** and copy the token.
4. In GitHub: **Settings → Secrets and variables → Actions → New repository secret**:
   `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
5. **Actions → Build APK and Windows app → Run workflow** (or push to `main`). The run shows
   the address ("Web version online"), normally `https://halal-hisab.pages.dev`; if that
   name is taken, Cloudflare adds a few letters. Use that exact address in the Google setup
   (step 10 above). A different project name can be set with the repository variable
   `CLOUDFLARE_PAGES_PROJECT`.

Security headers (Content-Security-Policy and others) are in `web/_headers`: the page may
only load its own files and talk to Google Drive / Google sign-in.

## Home page and privacy policy (for Google's Branding page)

The site also has two plain pages (not the app), written in `web/about.html` and
`web/privacy.html`:

* **Home page:** `https://halalhisab.mdnasirulislam.com/about`
* **Privacy policy:** `https://halalhisab.mdnasirulislam.com/privacy`

(The same pages also open on `https://halal-hisab.pages.dev/about` and `/privacy`.)

They are what Google needs to publish the sign-in for everyone (Google Cloud → Google Auth
Platform → **Branding**): put the first under **Application home page**, the second under
**Application privacy policy link**, and add `mdnasirulislam.com` under **Authorized
domains** (a domain you own, so Google can verify it). Then **Audience → Publish app**. If
the site moves to another address, use that one instead (and change the address written in
`web/privacy.html`). The contact address on both pages is `hello@mdnasirulislam.com`.

`web/sitemap.xml` lists these two pages and `web/robots.txt` points to it, so the sitemap
to submit in Google Search Console is `https://halalhisab.mdnasirulislam.com/sitemap.xml`.
The app itself stays out of search (`Disallow: /` and `X-Robots-Tag: noindex`).

The privacy policy describes what the app really does with data. When a change makes the
app keep, send or use data in a new way, update `web/privacy.html` (and its effective date)
in the same pull request.

## Bulk import (CSV, Excel, PDF)

**⋯ → Backup & restore → Import from a file**, then pick the file:

* A Halal Hisab JSON backup goes straight to the summary (merge or replace all).
* Any other file opens the **Import transactions** screen. The app guesses which column
  is the date, amount, income / expense, type, category and note; you can change any of
  them. Dates like `31/12/2024`, `12/31/2024`, `2024-12-31`, `31 Dec 2024`, Excel dates
  and Bangla digits are understood. Amounts like `-1,500.00`, `৳ 1,500`, `(250)`,
  `1,234 Dr` too.
* Categories that the app does not have yet are created automatically (same icon and colour
  style as your own), or can be matched to an existing one.
* A **Title** column (title, item, subject, purpose...) is added in front of the note.
* PDF: the text of each page is read with its position and rebuilt into a table. Notes
  that wrap onto a second line are joined back. Scanned (picture) PDFs and password
  protected PDFs cannot be read.
* **Merge** never adds the same transaction twice, and **Undo this import** removes only
  the rows of that import.
* **Any other file, with a free AI chat**: under Import there is a master prompt with a
  **Copy prompt** button. Paste it into ChatGPT, Gemini or Claude together with the file
  (PDF, bank statement, photo…); the AI answers with a CSV in the format below plus a row
  count and totals to check. Import that CSV file, or copy its text and use
  **Paste CSV text**. The app itself never contacts an AI. Sub-categories come as
  `Main > Sub` (for example `Transport > Rickshaw`). With **Add my category names** on, the
  prompt also lists your own categories so the AI reuses those names (off by default).

The simple CSV format the app itself exports:

```
date,time,type,category,note,amount
24/11/2026,15:30,debit,Bajar,dal,-140.00
23/07/2026,,credit,Fiverr,,6990.00
```

## Language

**⋯ → Settings**: English / Bangla, and in Bangla, Bangla (১২৩) or English (123) digits.
In code, show text with `tr('Bangla', 'English')` and numbers with `nd(123)`
(`lib/l10n/lang.dart`). The launcher name is "Halal Hisab", or "হালাল হিসাব" on phones set
to Bangla.

## Screenshots (for developers)

`flutter test tool/screens_test.dart --update-goldens` renders the main screens with demo
data, plus sample PDFs, into `tool/screens/`.

## Code layout (`lib/`)

| Folder / file | What is in it |
|---|---|
| `main.dart`, `app.dart` | App start, theme and language, automatic backup check |
| `theme/` | Brand colours (green, lime, yellow, black and white; `app_colors.dart`) and light/dark themes (`app_theme.dart`). Fonts in `assets/fonts/` (Inter + Hind Siliguri, Montserrat for the app name). Logo in `assets/brand/` |
| `data/` | Data models (`models.dart`) and the SQLite database (`database.dart`). The app starts with no categories; everyone makes their own |
| `state/` | `app_state.dart`: all sums (totals, chart slices, filters) in one place |
| `filters/` | Period chips, filter sheet, filter on/off banner. The first day of the week is set in `period.dart` |
| `loans/` | The Loans tab, its add / edit sheet, and "Move to Loans" for the entries of a category |
| `screens/` | `home_screen.dart` (three tabs), `overview_screen.dart`, `transactions_screen.dart` |
| `entry/` | Add / edit sheet (calculator, category chips, note suggestions) |
| `categories/` | Category management, the category picker and the checklist with arrows (filter, report) |
| `backup/` | Google Drive backup: REST client (`drive_client.dart`, HTTP in `drive_http_io.dart` / `drive_http_web.dart`) and schedule (`drive_backup.dart`). Android sign-in is in `android/.../MainActivity.kt`; Windows sign-in (browser + DPAPI) in `desktop_auth.dart`; web sign-in (Google redirect, 1-hour token) in `web_auth_web.dart` |
| `sync/` | Phone ↔ computer sync: the records and how two copies are combined (`sync_data.dart`), the sync itself (`drive_sync.dart`), its screen (`sync_screen.dart`) |
| `platform/` | `isDesktop` / `isWeb` / `isPhoneApp`, where the database lives (`db_setup_*.dart`), saving / sharing files (`files_io.dart`, `files_web.dart`) and opening a saved file. Files ending in `_web.dart` are used only by the web version (conditional imports), so the APK and the Windows app do not grow |
| `import_export/` | JSON / CSV backup (`backup_service.dart`), bulk import: table readers (`table_import.dart`, `xlsx_reader.dart`, `pdf_text.dart`), column matching screen (`import_screen.dart`) |
| `widgets/` | Glass cards and buttons (`glass.dart`), donut chart, category icon, opening / closing animation (`app_intro.dart`) |
| `l10n/` | Language (English/Bangla) and Bangla digits |
| `settings/` | Settings screen |
| `security/` | App lock: password hash and wait (`app_lock.dart`), lock screen (`lock_screen.dart`), settings card. Fingerprint / phone lock is in `MainActivity.kt`, Windows Hello in `windows/runner/flutter_window.cpp` |
| `pc_access/` | "Use from PC": the small local web server (`pc_server.dart`) and its phone screen (`pc_screen.dart`). The web page itself is `assets/web/index.html` (plain HTML/CSS/JS, no outside files) |
| `report/` | PDF report: options screen, page drawing, a small PDF writer |
| `utils/` | Money format (28,60,785), small calculator, dates |

`web/` is the web version's page: `index.html` (loading screen, iOS Home Screen tags),
`boot.js` (keeps Google's sign-in answer, registers the offline copy), `sw.js` (the offline
copy; `tool/web_finish.py` fills in the file list after a build), `manifest.json` and icons,
`_headers` (security headers for Cloudflare Pages), `about.html` and `privacy.html` (the
site's home page and privacy policy, see above). `web/sqlite3.wasm` and
`web/sqflite_sw.js` are made by `dart run sqflite_common_ffi_web:setup` (not in git). To try
it locally: `flutter build web --no-web-resources-cdn && python3 tool/web_finish.py build/web`,
then serve `build/web` (e.g. `python3 -m http.server -d build/web 8090`).

`test/` has tests for money formatting, the calculator, periods, the importers (with small
synthetic CSV / Excel / PDF files in `test/fixtures/`), the Drive client and the "Use from PC"
server. `flutter test tool/pc_demo_test.dart` runs that server on this computer with demo data
(http://127.0.0.1:8080, code printed) to try the page in a browser.

## How data is stored

* Money is stored in paisa as whole numbers (150 taka = 15000), so sums have no decimal errors.
* Each transaction: type (expense/income), amount, date and time, category, note, and source
  (typed in / which import).
* The same category can be used for both income and expense (e.g. Brother, Lend).
* A sub-category is a category with a `parent_id` (database version 4). In CSV/JSON/Excel
  files it is written as `Main › Sub`, and importing such a name creates both.
* Database version 5 (for sync): every category and transaction has a random `uid` and an
  `updated_at` time, and deletes leave a row in `tombstones`.
* The Windows app uses the same database through `sqflite_common_ffi` (SQLite bundled with
  the app); on Android nothing extra is added to the APK (see `hooks:` in `pubspec.yaml`).
* The web version uses the same database too: SQLite compiled to WebAssembly
  (`sqflite_common_ffi_web`), running in a worker, with the file kept in the browser's
  storage for the site (the "origin private file system", or IndexedDB in older browsers).

## The Windows app (for developers)

`windows/` is the Flutter Windows runner: window title, size and minimum size, one copy at a
time (`runner/main.cpp`), Windows Hello for the app lock (`runner/flutter_window.cpp`), icon
(`runner/resources/app_icon.ico`). The installer is made with Inno Setup from
`windows/installer/halal_hisab.iss`. To build on a Windows PC (needs Visual Studio 2022 with
"Desktop development with C++"): `flutter build windows --release
--dart-define=GOOGLE_DESKTOP_CLIENT_ID=... --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=...`.

## Building on a PC

The tools are in `E:\DevTools` (Flutter, JDK 17, Android SDK). In PowerShell:

```powershell
cd "E:\Money Management app\halal_hisab"
E:\DevTools\flutter\bin\flutter.bat build apk --release
```

The APK is written to `build\app\outputs\flutter-apk\app-release.apk`.

### Signing key

Every official APK is signed with one shared key. With the same key, a new version installs
over the old one and keeps the data, and Google Drive sign-in keeps working (its SHA-1 is
registered in Google Cloud). The key is **not** in this repository:

* GitHub Actions reads it from the repository secrets `ANDROID_KEYSTORE_BASE64` (the key file
  as base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`.
  A push to `main` fails if they are missing; a pull request without them builds with
  Android's debug key.
* To sign on your own computer, create `android/key.properties` (git-ignored):

  ```
  storeFile=app/halal_hisab_shared.jks
  storePassword=...
  keyAlias=...
  keyPassword=...
  ```

  and put the key file at that path (`*.jks` is git-ignored too). Without it the build
  uses the debug key, which installs only on a phone without the official app.
