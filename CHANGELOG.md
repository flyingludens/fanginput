# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.5] - 2026-12-07

### Fixed
- Installing the pkg over a running system-level copy left that process alive on the
  old bundle, which is what made the input method stop working right after an install.
  The postinstall now terminates it as well, so the next launch uses the new files.

## [0.2.4] - 2026-12-07

### Changed
- Removed the update confirmation step and the About-page signature row added in 0.2.3.
  They were not asked for: the administrator prompt for a system-level install is
  macOS's own, and the flow is back to 下载并安装 → 下载中 xx% → 校验 → 安装中 → 已安装.
  `FANGINPUT_UPDATE_FINGERPRINT` (opt-in pinning) stays; no UI was added for it.

## [0.2.3] - 2026-12-07

### Added
- System-level installs can now update in place: when the target is not writable
  (`/Library/Input Methods`), the installer asks macOS for administrator
  authorization (`do shell script … with administrator privileges`) instead of
  sending the user to the release page. The prompt is the system's own.
- The About page shows the running copy's signing certificate (authority + short
  SHA-256 fingerprint, full value on hover), and after a download the update row
  shows **both** fingerprints — current and incoming — with a 确认安装 button. That is
  the point where a human can compare them before anything is replaced.
- `FANGINPUT_UPDATE_FINGERPRINT` pins an expected SHA-256; when set, a package with
  any other certificate is rejected even if its team matches.

## [0.2.2] - 2026-12-07

### Fixed
- Opening settings did nothing after a pkg install: the pkg removes the user-level copy,
  but the already-running input method kept pointing at that deleted bundle, so launching
  `--settings` failed silently (`try?` swallowed the error). It now falls back to the
  installed location and logs the failure instead (`SettingsLaunch`).
- The pkg postinstall now terminates processes running from the copy it deletes, so the
  input method restarts from `/Library` instead of running off a removed bundle.
- Self-update wrote to `~/Library/Input Methods` even when the running app was the
  system-level copy, which would have produced a second install. The target is now the
  bundle that is actually running (`SelfUpdater.resolveInstallDir`).

## [0.2.1] - 2026-12-07

### Fixed
- Self-update refused an ad-hoc installed build when the release artifact was signed
  with a certificate (the normal case: `install.sh` copies an ad-hoc bundle, while
  `package.sh` signs with the local Apple Development identity). Upgrading from
  "no identity" to "signed" is now allowed; the reverse and cross-team swaps stay
  rejected (`SelfUpdater.Signature.allowsReplacing`).
- The 403 message now says *why* it can keep happening: GitHub limits unauthenticated
  requests to 60/hour per IP, and a shared proxy exit burns through that quickly.

## [0.2.0] - 2026-12-07

### Added
- Input method menu items carry icons: a gear for 「设置」, and 英 / 中 for the language
  toggle — the glyph shows the side you would switch to.
- The update download reports progress (`下载中 42%`) and can be cancelled from the
  About page mid-download; cancelling stops the transfer, removes the temporary
  directory, and leaves the retry row in place.
- The About page can install an update in place: it downloads the release's
  `fanginput-<version>.zip`, verifies bundle id / version / signature against the
  running copy, then swaps `~/Library/Input Methods/fanginput.app` from a detached
  helper and relaunches the input method. Falls back to "打开发布页" when the release
  has no asset or the install location is not writable.
- `mac/package.sh` now also produces `dist/fanginput-<version>.zip`, the artifact
  the in-app updater consumes.
- `--check-update` CLI prints the payload the settings page would receive, and
  `tools/update_fixture_server.py` serves fake release/tags/asset responses so the
  whole flow can be checked offline.
- About page checks for a newer release and reports the result inline.
- Polish and continue requests now report "nothing to change" and "request failed"
  as separate outcomes, with the failure reason shown in the panel.

### Fixed
- Update check took the *first* tag GitHub returned as the newest version, but the tags
  API is ordered by commit date, not by version: a tag cut on an older commit could hide
  a newer release. It now picks the highest version (`UpdateCheck.parseTags`).
- The update check can now be cancelled ("检查中…" shows a 取消 button, closing the
  settings window cancels too), and a superseded request's result is discarded instead
  of being rendered as a late answer.
- Update results are cached for 10 minutes, so two clicks no longer burn two of the
  60/hour unauthenticated GitHub requests.
- `UpdateCheck.check` no longer takes an unused `localVersion` argument.

### Changed
- The candidate panel no longer tears down and rebuilds its `NSButton`s on every
  keystroke. Cells are pooled and laid out with explicit frames, and the panel size
  is computed from cell widths instead of asking the layout engine. Per keystroke
  this cuts the panel's own CPU time by 5.8× folded and 7.4× for a 24-cell expansion
  (see `bench/` and `docs/03-性能基线.md` §6).
- A keystroke now reads the engine context once instead of three times: the symbol
  echo check and the panel refresh share one snapshot (context cost 31 µs → 3 µs).
- Candidate order comes from librime alone. The app-side reordering by user word
  counts is gone, so high-frequency single characters no longer push longer
  matches down the list.

### Removed
- `FangInputController.currentSentence` (unused) and `MdUI.hairline()` (its last
  caller, the candidate panel, now draws its own 1px divider).
- The user dictionary feature: the word-count store, the pane that managed it,
  and the `fang_full_first` Rime filter that reordered by input coverage.

## [0.1.0] - 2026-12-03

First release.

### Added
- macOS input method built on librime, installed to `~/Library/Input Methods/fanginput.app`.
- Scoring model with per-`(app, code)` evidence caps, wall-clock decay, and a displacement threshold, replacing Rime's fixed formula.
- Settings window: input behaviour, hotkeys, per-app Chinese/English switching, context, appearance, models, user dictionary, About.
- Model profiles for OpenAI-compatible endpoints, with connection test and model listing filtered to text models.
- User dictionary pane listing, enabling, and deleting learned entries.
- `install.sh`, `package.sh` producing a `.pkg` and a `.dmg`.
- `FANGINPUT_DEBUG=1` verbose logging to `~/Library/Logs/fanginput.log`.

### Changed
- Repository, package, bundle directory, and executable renamed to `fanginput`. Display name in the input source list is 小方输入法.
