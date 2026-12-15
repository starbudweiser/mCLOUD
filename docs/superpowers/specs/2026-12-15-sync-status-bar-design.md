# Sync status bar and safe-disconnect protection — design

Date: 2026-12-15 · Status: draft for approval (after builder review)

## Intent

Two everyday questions the app cannot answer today:

1. **"Why is it lagging?"** When a drive feels slow, the user wants to see whether something is actually happening (an upload or download running, and how fast) or whether it is just waiting.
2. **"Can I close the lid / go offline / unmount now?"** The user wants a clear *fully synced* signal before disconnecting or unmounting.

Today the app only knows each mount's lifecycle state (`MountState`: off / starting / on / healing / error). It has no view into rclone's upload queue, cache or transfers.

### A data-loss risk this also fixes

Every cache mode uses `--vfs-cache-mode full`, so writes land in the local cache first and are uploaded afterwards. `Mounter.unmount` ([Sources/Mounter.swift](../../../Sources/Mounter.swift)) ejects, terminates rclone, then — in **minimal** mode — deletes the account's cache folder (`purgeCache`). Files still waiting to upload live in that folder, so unmounting a minimal-mode drive with pending uploads can silently lose those changes. Quit (`applicationShouldTerminate` → `unmountAll`) and auto-update (`Updater.install` → `NSApp.terminate` then `exit(0)` after 1 s) go through the same path or skip it entirely.

## Goals

- Per-account live sync status in a bar at the bottom of the main window.
- A global "safe to disconnect" signal, in the bar and on the menu bar icon + its menu.
- Unmount, quit, re-authorize and auto-update never lose unsent files: they wait for uploads, with an explicit "Stop anyway". Deleting an account warns before dropping unsent files.
- A Settings checkbox to show or hide the bar (on by default).

## Non-goals

- No "queued for download" list: rclone's VFS reads on demand and has no download queue. Active downloads show only as live transfers/speed.
- No change to cache modes, sizes or rclone tuning flags.
- No per-file browser of the cache, no transfer history, no notifications.
- No preventing system sleep on lid close (macOS sleeps on lid close regardless; uploads pause and resume after wake).

## Anti-goals (would make this a failure even if it works)

- Showing "synced" / "safe" while files are in fact still pending or have failed.
- Any path (eject, menu bar eject, quit, auto-update) that can still delete or abandon unsent files without the user explicitly choosing "Stop anyway".
- The status polling itself making the app or the drives noticeably slower.
- Interface text not translated in all four languages (fr, en, es, it) — project rule (CONTRIBUTING.md).

## Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **Chosen** | **rclone remote-control API per mount.** Start each `rclone serve webdav` with `--rc` on its own `127.0.0.1` port with a per-mount random user/password; poll it over HTTP. | Accurate, live, supported API. Costs one extra local port per mount and light polling. |
| Rejected | Scan rclone's cache folders on disk for dirty files. | No process change, but relies on an undocumented internal format that can change when rclone updates (the app updates rclone regularly); cannot see speed/active transfers, so does not explain lag. |
| Rejected | Enable rclone's periodic stats logging and parse stderr. | Fragile text parsing; cannot reliably separate "queued" from "uploading", so "fully synced" would be a guess. |

Verified on the bundled rclone v1.76.1: `serve webdav … --rc --rc-addr 127.0.0.1:<port> --rc-user u --rc-pass p` answers `vfs/stats`, `vfs/queue` and `core/stats` while serving.

## Design

### 1. Data source (per mounted account)

- In `Mounter.mount`, add to the serve arguments: `--rc`, `--rc-addr 127.0.0.1:<freePort()>`, `--rc-user mcloud`, `--rc-pass <random>` (generated like the existing WebDAV password, kept in memory only, never written to disk). Do **not** add `--rc-serve` or `--rc-web-gui`.
- Keep the rc port and password per account alongside `procs`.
- A poller (new type, e.g. `SyncStatus`, `@MainActor ObservableObject`, published per-account values) queries each mount that is `.on` roughly every 2 s while the main window is visible or any account has pending work, and every ~10 s otherwise. Requests are HTTP POSTs to `http://127.0.0.1:<rcport>/<command>` with basic auth, short timeout (~2 s), off the main thread.
- Fields used:
  - `vfs/stats` → `diskCache.uploadsQueued`, `uploadsInProgress`, `erroredFiles`, `bytesUsed`, `files`, `outOfSpace`.
  - `core/stats` → `speed`, `transferring[]` (name, percentage, size) for the "what is moving" detail.
  - `vfs/queue` → names of queued files (for the tooltip/detail and the wait panel).
- Per-account derived state:
  - **synced**: queued = 0, in progress = 0, errored = 0, not out of space.
  - **uploading**: queued + in progress > 0 (show the count and speed).
  - **attention**: errored > 0 or out of space.
  - **unknown**: rc did not answer (keep last known values for one or two misses, then show unknown). Unknown is **never** treated as synced.
- Accounts with no rclone running:
  - **Off, cleanly** (last unmount saw a clean queue, or never mounted): contributes nothing, not shown in the bar.
  - **Off with unsent files left behind** (after **Stop anyway**, a shutdown timeout, or rc not answering at unmount): state **unsent kept** — "N files waiting for next mount". *(Decided in review: persisted per account as a small flag/count in UserDefaults, e.g. keyed by account UUID; cleared when that account's next mount reports a clean queue. This is not a secret, so persisting it is fine.)*
  - **Starting / healing / error** while the user wants it mounted: **unknown**. Not safe.

### 2. Global "safe to disconnect"

- Safe = no account is uploading / attention / unknown / unsent kept.
- With no mounted accounts and no unsent-kept accounts → safe.
- Wording distinction: "unsent kept" means the files are safe locally but not yet in the cloud. The global line says "Not fully synced" rather than implying that disconnecting will lose data.

### 3. Bottom status bar (main window)

- A thin bar at the bottom of `RootView`, visible on all tabs, styled with Socle tokens (`Socle.C`, `Socle.T.meta`, etc.) like the rest of the UI.
- Left/middle: one compact item per mounted account — provider symbol, account name, and its state (`✓ synced · cache 120 MB`, `↑ 3 waiting · 2.1 MB/s`, `⚠ 2 failed`). Right: the global state (`✓ Safe to disconnect` / `↑ Syncing… not safe to disconnect`).
- Hovering an account item shows a tooltip with detail: files currently transferring with percentages, queued file names (first few), cache size and file count.
- Hidden when the Settings checkbox is off. When no account is mounted, the bar shows only a neutral "No drive mounted" (or is empty) rather than disappearing, so the layout does not jump.
- Rough look:

```
┌───────────────────────────────────────────────────────────────────────────────────┐
│ ☁ Google Drive  ✓ synced · 120 MB │ ☁ Dropbox  ↑ 3 waiting · 2.1 MB/s │  ↑ Not safe to disconnect │
└───────────────────────────────────────────────────────────────────────────────────┘
```

### 4. Menu bar icon and menu

- Icon (`Presence.icon`): add an "uploading" variant — a small up-arrow badge — whenever the global state is not safe because of pending uploads; keep the existing filled/outline cloud and watch-alert dot behaviour. An attention state (errored/out of space) may reuse the dot or the arrow; builder's call, as long as it is distinguishable from "synced".
- Menu (`Presence.makeMenu`): a first, disabled line with the global state, e.g. `✓ All synced — safe to disconnect` or `↑ 3 files uploading (Dropbox)`, then a separator, then the existing items. The menu is rebuilt on each click, so it is current when opened. The icon refreshes when `SyncStatus` publishes.
- Tooltip of the icon: the same global line.

### 5. Protected unmount, quit and auto-update

Protection lives in one place: a "safe unmount" step in `Mounter` that every caller goes through. The callers are the card "…" menu, the menu bar item, quit, delete account and re-authorize, which all call `Mounter.unmount` today. Each caller decides what the panel offers.

**Unmount** (card "…" menu and menu bar item):
- If the account has queued or in-progress uploads, do not eject yet. First call rc `vfs/queue-set-expiry` (expiry 0 for each queued item, or equivalent) so pending uploads start immediately instead of waiting out the write-back delay.
- Show a small wait panel: "Uploading 3 files to Dropbox…" with the remaining count and a **Stop anyway** button. When the count reaches 0 (and nothing is errored), eject automatically and close the panel.
- **Stop anyway**: eject immediately, and **do not purge** the cache — unsent files stay and rclone uploads them on the next mount of that account.
- If uploads have **failed** (errored > 0), the panel says so and offers **Stop anyway** (cache kept) or **Retry/keep waiting**; it never auto-ejects into a purge.
- If rc does not answer, treat as "unknown": warn and offer **Stop anyway** (cache kept) rather than assuming it is synced.

**Cache purge rule** (minimal mode): purge on unmount **only** when the last rc answer before stopping showed queued = 0, in progress = 0, errored = 0. Otherwise keep the folder and mark the account **unsent kept**. A kept cache is purged at the next clean unmount of that account (the normal rule, applied again). *(Builder's call, settled in review.)*

**Quit**, when the user chooses it (menu bar Quit, ⌘Q, the app menu): `applicationShouldTerminate` shows the same panel, covering all accounts ("Uploading 5 files (Dropbox, Google Drive)…"). Its buttons:
- **Stop anyway**: unmount everything, keep caches that still hold unsent files, quit.
- **Cancel**: don't quit (`reply(toApplicationShouldTerminate: false)`).

When everything is synced, the app unmounts everything and quits by itself. A healing or unknown account can't report progress, so the panel says so and **Stop anyway** stays available. The app never waits on it forever without telling you.

**Logout / shutdown / restart** *(user decision)*: tell these apart from a normal quit using the Apple event's quit reason (`kAEQuitReason` on the current Apple event). Show the same panel, but hold shutdown for **at most ~30 seconds**. After that, quit as if **Stop anyway** had been clicked: unsent files stay in the cache and the account is marked **unsent kept**. No Cancel button here.

**Delete account** *(user decision: warn only)*: if the account has queued, in-progress or failed uploads, or is marked unsent kept, the delete confirmation shows a warning: "N files haven't been uploaded yet and will be lost." **Delete** goes ahead and **Cancel** aborts. There's no waiting panel. Deleting removes the account's cache folder and its unsent-kept flag, whatever they contain.

**Re-authorize** (edit sheet → `reauthorize()`): this switches the account to a **new rclone remote name** and deletes the old one. rclone's cache path includes the remote name, so files still waiting under the old name would never upload. Before switching, re-authorize waits for that account's uploads to finish. The sheet shows "Uploading N files before switching…" in its busy state, with **Cancel**, which aborts the re-authorization and leaves the old remote alone. Failed uploads block the switch with a message; the user can cancel or retry. *(Settled in review.)*

**Auto-update**:
- The updater's `busy` closure (App.swift) also returns true while any account has queued, in-progress or failed uploads. Automatic installs then wait for the next check.
- A **manual "Install"** skips the upload part of the busy check. It keeps the starting/healing part. Before it swaps the app, it goes through the same panel as a user quit.
- **Install stays blocked today:** `Updater.install()` currently stops at `guard !isBusy()` and checks again before `swapAndRelaunch`. The upload part therefore has to be left out of both checks for manual installs.
- **Script timing:** `swapAndRelaunch` must launch `swap.sh` only once the app is really quitting (uploads finished, or Stop anyway). If the user picks **Cancel**, no script is left waiting to replace the app at some later quit.
- **Forced exit:** the 1-second `exit(0)` fallback must not fire while the panel is open. Arm it only after the quit has been confirmed.

**Healing** (automatic remount): unchanged — it already does not purge the cache, and rclone resumes queued uploads on restart.

### 6. Settings

- New checkbox in the General card: "Show sync status bar" (fr/en/es/it), stored in UserDefaults via `@AppStorage`, default **on**.
- The checkbox only hides the bar. The menu bar indicator and the unmount/quit protection always stay on.

### 7. Text

All new strings go into `Sources/L10n.swift` in the four languages. Expected keys (names are the builder's call): bar states (synced, uploading N, failed N, unknown, no drive mounted), global safe / not safe, menu line, wait panel title/body/remaining count, Stop anyway, keep waiting, failed-uploads message, settings checkbox.

## Constraints

- macOS 14+, Swift 5 mode, built with `swiftc` from `build_app.sh` (no Xcode project). Note: with macOS 27.3 Command Line Tools the `@State` macro plugin is missing; building currently needs `SDKROOT=…/MacOSX26.5.sdk` or full Xcode.
- No new dependencies; use `URLSession` for rc calls.
- rc endpoint bound to `127.0.0.1` only, authenticated, random password per mount, never persisted.
- Follow the existing Socle design system and code style (compact SwiftUI, French comments in code).

## Left to the builder

- Exact polling intervals and backoff, within "light enough not to be noticed".
- Exact visual treatment of bar items and icon badge, within Socle styling.
- How the wait panel is presented (sheet on the main window vs. a small standalone window when the window is closed — it must work when unmounting from the menu bar with the window closed).
- Overflow when many accounts are mounted (truncate names, scroll, or collapse to a count).
- Whether `vfs/queue` is polled continuously or only for tooltips and the wait panel.
