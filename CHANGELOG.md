# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- About page checks for a newer release and reports the result inline.
- Polish and continue requests now report "nothing to change" and "request failed"
  as separate outcomes, with the failure reason shown in the panel.

### Changed
- Candidate order comes from librime alone. The app-side reordering by user word
  counts is gone, so high-frequency single characters no longer push longer
  matches down the list.

### Removed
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
