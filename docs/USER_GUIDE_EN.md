# mCLOUD: user guide

Version 1.0.15 · macOS 14 or later (Apple Silicon and Intel) · DESKTOP MAC TOOLKIT

mCLOUD opens your cloud accounts as drives in the Finder. The app runs a local WebDAV server, powered by [rclone](https://rclone.org), which macOS mounts itself. There is no kernel extension and no macFUSE.

## Install

1. Download `mCLOUD-<version>-macOS.zip` from the [Releases](https://github.com/starbudweiser/mCLOUD/releases) page.
2. Unzip it and drag `mCLOUD.app` to Applications.
3. Open the app. It is signed and notarized.

## Add an account

![Accounts window](img/accounts-en.png)

In **Accounts**, click **Add an account**, pick the service, name the drive, fill in the fields and click **Connect**. mCLOUD tests the connection before saving the account.

| Service | What you need |
| --- | --- |
| Google Drive, Dropbox, OneDrive, Box, pCloud | Browser authorization; client ID and secret optional |
| Infomaniak kDrive | kDrive ID, then browser authorization |
| iCloud Drive | Apple ID, password, verification code |
| MEGA | Username, password |
| Amazon S3, Wasabi | Access key, secret key, optional region |
| Other S3 | Endpoint, access key, secret key, optional region |
| Backblaze B2 | Account ID, application key |
| SFTP | Server, username; port, password or private key file |
| FTP | Server, username, password; optional port |
| Nextcloud | Address (URL), username, password |
| WebDAV | Address (URL); optional username and password |

If CloudMounter settings exist on the Mac, **Import from CloudMounter** brings over the account list. Tokens and passwords are not read, so each account has to be authorized again.

## Use the drives

- **Mount**, then **Open**: the drive appears in the Finder under `/Volumes`.
- An account's **…** menu gives its settings and unmounting.
- Closing the window leaves drives mounted. Quitting mCLOUD unmounts them.

## Account settings

![Account settings](img/edit-en.png)

- Drive name, mount at startup.
- **Minimal** cache (default): 1 GB at most, cleared on unmount; needs a network.
- **Balanced** cache: recently opened files, up to 2 GB and 6 h.
- **Offline** cache: opened files stay on the Mac and sync when the network is back (1 to 500 GB, 1 to 365 days).
- **Application ID** (Google Drive, Dropbox, OneDrive, Box, pCloud): with your own, the service throttles access less. Use **Authorize again**.
- **Remove this account** takes it out of mCLOUD without touching your online files.

## Encryption

Tick **Encrypt files before upload** when you create the account. Files and their names are encrypted and stored in an `mcloud-crypt` folder of the account. The password is kept in the Keychain. Without it, the files cannot be read.

## Copy a share link

1. In **Settings**, click **Manage extension…** and turn on the Finder extension.
2. On a mounted drive, right-click a file and choose **mCLOUD: Copy Share Link** (also in the Services menu).

Anyone with the link can open the file. Encrypted accounts give no link. If the service cannot create links, its error message is shown.

## Reconnection and watch

![Watch tab](img/watch-en.png)

- A mounted drive is checked every three minutes, when the Mac wakes and when the network returns, and mounted again if it dropped.
- Once a day, mCLOUD reads rclone's release notes on GitHub and tests each account.
- Findings (**Code fix needed**, **Reconnect**, **Information**) appear without notifications: a counter on the tab, a dot on the icon.
- **Open the report** opens a Markdown file, written in French.

## App settings

![Settings tab](img/settings-en.png)

- Launch at login.
- Show in the Dock, the menu bar or both. The cloud icon is filled when a drive is mounted; its menu mounts and unmounts accounts.
- Updates: a daily check on GitHub, installed automatically by default once the signature is verified.
- Languages: French, English, Spanish and Italian, following the system language (English otherwise).

## Troubleshooting

| Situation | What to do |
| --- | --- |
| Error while adding an account | Check the fields and the network, then try again |
| "Reconnect" in the watch | Authorize again with your application ID, or remove the account and add it again |
| Google Drive slow or throttled | Create your own application ID (link in the account settings) |
| No right-click command | Turn on the Finder extension from Settings |
| No icon anywhere | Open mCLOUD from Applications |

MIT license, provided as is. Independent app, not affiliated with the cloud services mentioned.
