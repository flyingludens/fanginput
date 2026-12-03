# Contributing

## Where to ask

Open a GitHub issue for bugs, and for design questions about the scoring model. Include the macOS version, the Rime schema you are running, and the last few lines of `~/Library/Logs/fanginput.log`.

## Pull requests

Fixes and tests are welcome. For changes to the scoring model or the candidate ranking, open an issue first — those changes need a before/after number on the benchmark, not only a working build.

Before submitting:

```console
$ cd mac && ./build.sh
$ node --test --test-force-exit tests/architecture.test.js
$ swift tests/candidate_placement_test.swift
$ cd ../fang-material-style && npm run check   # only when web assets or styles changed
```

## Commits

Conventional Commits: `feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:`. One logical change per commit.

## Code layout

| Path | What lives there |
| --- | --- |
| `mac/Sources/InputController.swift` | IMK input controller: key handling, composition, candidate panel |
| `mac/Sources/RimeBridge.mm` | ObjC++ wrapper over librime: segmentation, N-best, user dictionary |
| `mac/Sources/SettingsWindow.swift` | Settings window shell and persisted preferences |
| `mac/Sources/SettingsWebView.swift` | Web settings page host and the JS ↔ Swift command bridge |
| `mac/Sources/ModelEditorWindow.swift` | Model profile editor as a separate window |
| `mac/Sources/ModelNet.swift` | Endpoint calls: connection test, model listing |
| `mac/Sources/Material/` | Hand-written Material Design port for AppKit / SwiftUI |
| `mac/web/` | Settings page sources, copied verbatim into the bundle |
| `mac/style/` | Swift token port and its checks |

`mac/Sources/Material/MdTokens.swift` is generated from the style library. Do not edit it by hand; edit the library and regenerate.

## Style

The visual source of truth is [fang-material-style](https://github.com/flyingludens/fang-material-style). Read its `STYLE_SPEC.md` before changing any appearance. When a Swift value is not covered by a token, register the reason in `mac/style/swift-token-registry.mjs` before writing it into code.
