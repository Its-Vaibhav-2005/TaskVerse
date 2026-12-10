# 2.10.0 — December 10, 2026

- Preserve all existing features; add dated priority history with next-day priority edits.
- Migrate SQLite without resetting habits, completions, rewards or repairs.
- Export backup format 2 across both apps, while importing older format 1 backups.
- Compare equivalent repair histories independent of key order; conflicting purchases still require an explicit version choice.
- Add a tablet navigation rail and constrain wide mobile content; scroll the desktop sidebar on short screens.
- Generate isolated SQLite sample databases and Windows/Android UI previews from the production widgets.
- Prepare maximum Windows package compression and Android release shrinking, external debug symbols and architecture-specific APK packaging.
- Bump app version to 2.10.0, Android build 13 and Store package 2.10.0.0. Published distribution: 170.5 MiB unsigned Store-submission MSIX and 20.0 MiB ARM64 release-optimized, test-signed APK (plus ARMv7 and x64). Store certification and physical-device acceptance remain pending.

# 2.7.0 — December 7, 2026

### New in 2.7.0

- Streak card with current streak, VP balance and a short motivational quote.
- Completion celebrations when a daily target earns VP.
- Priorities: High earns 30 VP, Medium earns 20 VP (default), Low earns 10 VP.
- A persistent reward record prevents repeated check/uncheck rewards for the same habit and day.
- Repair a missed scheduled day for 100 VP, once every seven days per tracker.
- Repaired gaps are marked separately and never increase completed-day totals or earn VP.

Existing features remain available. Past check-ins migrate without retroactive rewards.
VP is awarded on reaching the whole daily target, not for each count. Repair bridges
one missed scheduled day with a completed scheduled day before it; unscheduled days
are skipped. The cooldown is seven full days from purchase. Concurrent offline repair
purchases require a sync version choice. Rewards and repair history travel in backups.

# Changelog

## 2.2.0 — 2026-11-12

- Sync on opening/resuming, reconnection, edits, and randomized 1–3 minute intervals while running. Refresh all linked trackers for the connected account.
- Android retries restored sign-in and expired authorization, bounds the entire HTTP request, and lets Sync Now recheck a previously conflicted tracker.
- Merge independent edits using the common journal snapshot; preserve explicit choices for overlapping edits and append-only recovery history.
- Windows no longer rewrites Google summary sheets on every unchanged poll, reducing quota pressure. Manual sync waits for completion; reconnect clears retry backoff.
- Both apps display 2.2.0; Android build 8, Store package 2.2.0.0. The APK retains the existing debug signing identity. The MSIX is unsigned Store-submission input.


## 2.0.0 — 2026-10-28

Rebuilt on 2026-10-29 to correct the Windows Settings version label. Windows
and Android share the same 2.0.0 display value, checked against both package
manifests. Android build number is 7. Microsoft Store servicing package version
is 2.0.1.0 because the earlier 2.0.0.0 package was already published.

- Added native Android Today, Progress, Focus and Sync screens with local SQLite storage.
- Added Google sign-in and the same versioned Google Sheets backup journal as Windows.
- Added Settings → Create tracker and switching between independent trackers on Android.
- Retry pending inactive Android tracker changes while the app is open, including after switching and resuming.
- Added a subtle 21-day consistency curve behind the Android Today headline.
- Added integration coverage that exchanges edits between the actual Windows and Android sync engines.
- Preserved the Windows MSI upgrade identity and Store MSIX identity.
- Distribution: unsigned Windows MSI, unsigned Store-submission MSIX, debug-signed Android test APK. Trusted Windows signing and Android production signing remain separate setup steps.


## 1.3.0 — 2026-10-25

Minor feature update from 1.2.1 (Flutter build 5), following Major.Minor.Micro.

### Fixed and improved
- Removed the oversized blank sheet preview from tracker settings; tracker cards
  stay compact and long lists load as they are scrolled.
- Creating a tracker now returns promptly while its first backup sync runs in the
  background. Cloud actions show progress instead of appearing frozen.
- Serialized rapid typography changes and applied selected fonts consistently
  across controls, with a clearer size readout and live preview.
- Added privacy-policy and support links to Settings.
- Bounded Google credential refreshes so stalled requests report an error and
  preserve local data.

### Distribution
- Windows x64 MSI, compatible in-place upgrade identity retained.
- Added a separate unsigned MSI build and audit command; signed release builds
  continue to require a configured signing identity.
- This MSI is unsigned because no signing certificate is configured on the
  release host. Keep Windows security protections enabled; Smart App Control may
  block it. Trusted signing remains pending.

## 1.2.1 — 2026-10-24

### Fixed
- Completed daily targets show the normal check mark instead of a full n/n
  counter. Partial progress continues to show n/target; corrections reopen it.

### Website
- Redesigned the download page with a clearer product preview, concise feature
  sections, an interactive habit-counter example, and responsive layouts.
- Kept the tutorial, theme gallery, privacy information, and signing status accessible.

### Distribution
- Windows x64 MSI, compatible upgrade identity retained. Installer and app remain
  unsigned; Smart App Control may still block execution. SignPath approval,
  clean-machine installation and upgrade acceptance remain pending.

## 1.2.0 — 2026-10-24

A backward-compatible minor feature update, distributed unsigned at the
maintainer's request. Trusted signing and clean-machine upgrade acceptance remain
pending. Smart App Control may still block the application.

### Added
- Daily targets from 1–99, with partial progress counters and correction controls.
- Editable first reminder time and repeat interval for each habit.
- Windows notifications on scheduled days until the daily target is complete.
- A system tray menu so reminders can continue after closing the main window.
- Counter progress and reminder settings in SQLite and local/Google backups.

### Upgrade and distribution
- Version numbers follow Major.Minor.Micro: 1.2.0 adds compatible features to 1.1.0.
- Preserve the existing MSI UpgradeCode, application ID, per-user installation
  scope, installation name, and data directory for an in-place MSI upgrade.
- Existing habits default to one completion per day; existing history is retained.
- New release builds require signing; the audit verifies trusted signatures,
  timestamps, and the expected publisher before generating release evidence.
- The unsigned 1.2.0 MSI was submitted to Microsoft for review. A clean malware
  scan is not signing approval or confirmation of Smart App Control acceptance.

## 1.1.0 — 2026-10-22

A minor feature release with UI refinements and timer fixes. Existing habit data remains compatible; export a backup before upgrading.

### Added
- Pomodoro sessions linked to a habit, with adjustable work (1–180 minutes) and break (1–60 minutes) durations.
- Always-on-top focus widget, compact/resizable running view, pause/resume, and smooth circular wave animation.
- SQLite focus-time history, backup recovery, and a monthly time-invested breakdown in Insights. Breaks do not count.
- All 42 requested theme names plus TrackVerse, each with paired light/dark palettes, searchable previews, and offline fonts.
- System appearance for new profiles, with explicit light/dark overrides and persisted theme choices.

### Improved and fixed
- Organized Settings: appearance, typography with live preview, portable backups, daily rules, and expandable tracker management.
- Higher-contrast light-mode text, clearer chart labels, and neutral charcoal/white app branding.
- Timer z-order is reasserted without taking keyboard focus from the active app.
- Fixed setup-window dimensions; removed widget scrollbars and bottom instructional copy.
- Partial work is saved on pause/reset. Interrupted sessions recover paused without counting application downtime.
- A running focus session stays attached to its original tracker when switching workspaces.

### Distribution
- Windows x64 MSI, per-user installation, bundled assets, clean first run, and SHA-256 checksum.
- Personal SQLite databases, exported backups, test/demo fixtures, and Google token vaults are excluded from the installer.
- The installed-app Google OAuth client configuration is public client metadata; personal tokens remain encrypted on the user's Windows device.
- This build is unsigned. WiX ICE validation is unavailable under the build host policy. No claim of code-signing or external security certification is made.
- Linux and Android are not released.

## 1.0.0 — 2026-10-22

Initial Windows release: SQLite habit grid, independent monthly plans, automatic progress dashboards, local backups, and optional private Google Sheets sync.
