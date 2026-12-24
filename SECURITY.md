# Security notes

Halal Hisab keeps personal money records. This file lists how the data is protected,
and what the app trusts and what it does not.

## What is protected, and how

| Area | Protection |
|---|---|
| Database (SQL) | Every query with user data uses `?` parameters (sqflite). No user text is ever put into SQL. |
| Imports (CSV, Excel, PDF, JSON backup, pasted text) | Read as plain data and shown as a preview before anything is saved. Files over 15 MB are refused; zip/deflate data is unpacked with a 64 MB cap (`safe_inflate.dart`); XML is read with simple patterns (no entities, no external files). |
| Exports (CSV, Excel) | Text starting with `= + - @` is made harmless in CSV; Excel cells are written as plain text (`inlineStr`), never as formulas. |
| Google Drive (backup and sync) | Scope `drive.file`: the app sees only the files it made. The sync file is checked field by field (types, lengths, amounts) before it is used. |
| Use from PC (phone) | Listens only on the phone's WiFi address and answers only private network addresses. 4-digit code that changes every 5 minutes, growing wait after wrong codes, 64-hex-character session token. Host and Origin are checked (no DNS rebinding, no requests from other web pages). The page shows data only through `textContent` and a strict Content-Security-Policy (only the page's own script, by hash). Plain HTTP: use it only on a home WiFi or the phone's own hotspot. |
| App lock | Salted, 20,000-round SHA-256 of the PIN; growing wait after wrong PINs. Fingerprint / Windows Hello optional. On the computer it also locks after 5 minutes without use and when Windows is locked. |
| Windows sign-in | Google's desktop flow with PKCE and a random state, 127.0.0.1 only. The refresh token is encrypted with Windows DPAPI (current user only). |
| Android | No exported components except the launcher; `allowBackup=false`; CI fails if the APK asks for an unexpected permission. |

Limits worth knowing:

* The app lock hides the app, it does not encrypt the database. On a phone the database is
  inside Android's private app storage. On Windows it is a normal file in `%APPDATA%`, so
  protect the Windows account with a password and turn on device encryption / BitLocker.
* Backups and the sync file in Google Drive are not encrypted by the app; they are as safe
  as the Google account (use 2-step verification).
* The Windows app is not code-signed, so Windows SmartScreen warns on first start. Download
  it only from this repository's Releases page; `SHA256SUMS.txt` there lists each file's
  fingerprint.

## Keys and secrets

* The Android signing key and its password are never in this repository or its history. CI
  reads them from the `ANDROID_KEYSTORE_*` repository secrets; local builds read
  `android/key.properties`, which git ignores.
* The Cloudflare token and the Google desktop client ID and secret are repository secrets.
  Google does not treat a desktop app's client secret as confidential, so it being inside
  the .exe is expected. The web version has no secret at all.
* Commits use the GitHub `noreply` e-mail address.
* Test files in `test/fixtures/` are made-up data.

## Reporting a problem

Please write to hello@mdnasirulislam.com instead of opening a public issue for anything
that could put someone's data at risk.
