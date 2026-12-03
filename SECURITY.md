# Security

## Reporting a vulnerability

Open a private security advisory on GitHub: Security → Advisories → Report a vulnerability. Do not open a public issue for anything that could be exploited before a fix exists.

## What matters here

fanginput runs as an input method, which means it sees every keystroke in every application. The parts worth scrutiny:

- **Keystroke handling.** `mac/Sources/InputController.swift` decides which events it consumes and which it forwards. A bug that forwards a keystroke while still recording it, or that logs one to disk, is a security issue, not a usability one.
- **API keys.** Endpoint keys are stored in the login keychain via `Prefs.setAPIKey`. Anything that writes them to `UserDefaults`, a log file, or the web settings page is a leak.
- **Network calls.** `mac/Sources/ModelNet.swift` talks to user-configured endpoints. It should not send anything beyond the request the user asked for, and it must reject non-HTTPS endpoints.
- **Web settings page.** The settings UI is a `WKWebView` with a JS ↔ Swift bridge. A path that lets page content invoke a privileged command without user action is a vulnerability.

## Logging

`~/Library/Logs/BestInput.log` records keystrokes and query strings when `BESTINPUT_DEBUG=1` is set. Verbose logging is off by default for that reason. If you ship a build that logs by default, treat it as a privacy defect.

## Supported versions

The latest release on the `main` branch. There is no long-term support branch.
