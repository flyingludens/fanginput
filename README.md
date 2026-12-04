# fanginput

[简体中文](README.zh-CN.md) · English

[![npm](https://img.shields.io/npm/v/fanginput)](https://www.npmjs.com/package/fanginput)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A macOS input method that treats word-frequency learning as an explicit model instead of a hardcoded formula.

Rime picks candidates well but learns slowly and forgets on a schedule you cannot see. fanginput keeps librime as the engine and replaces the scoring layer: evidence is capped per `(app, code)`, the decay clock is wall time rather than dictionary-write count, and a challenger has to lead by a margin before it displaces the incumbent you have muscle memory for.

The result on a 9000-keystroke synthetic benchmark, five seeds, all schemes fed the same event stream: first-choice hit rate 49.5% against Rime's 38.7%, MRR 0.714 against 0.635.

## Contents

- [Install](#install)
- [Usage](#usage)
- [Limitations](#limitations)
- [Development](#development)
- [Contributing](#contributing)
- [License](#license)

## Install

Requirements:

- macOS 14 or later on Apple Silicon. The build targets `arm64-apple-macosx14.0`; Intel Macs are not supported by the current build script.
- A Rime schema under `~/Library/Rime`. The engine needs `~/Library/Rime/default.yaml` to produce candidates. This repo does not ship a schema — fanginput is developed and tested against the [万象](https://github.com/amzxyz/rime-wanxiang) layout. Without a schema the input method registers and switches but types nothing.

From npm, if you just want the built installer:

```console
$ npx fanginput
```

That runs the packaged `fanginput.pkg`, which installs to `/Library/Input Methods` and asks for an admin password.

From a source checkout, which is what you want if you are changing the code:

```console
$ cd mac
$ ./install.sh
```

The script builds the bundle, copies it to `~/Library/Input Methods/fanginput.app`, clears the quarantine attribute, and registers the input source. `./package.sh` produces the `fanginput.pkg` and `fanginput.dmg` that npm ships.

Verify the install:

```console
$ ls ~/Library/Input\ Methods/fanginput.app/Contents/MacOS/
fanginput
$ tail -3 ~/Library/Logs/fanginput.log
[2026-12-03 04:06:07] server created: com.yg.inputmethod.fanginput_Connection ok=true
[2026-12-03 04:06:07] librime setup 361 ms ready=yes
[2026-12-03 04:06:07] hotkey Cmd+; register=true
```

`ready=yes` means the engine loaded. Then open System Settings → Keyboard → Text Input → Input Sources → Edit → `+` → Chinese, Simplified → 小方输入法.

## Usage

Type pinyin; candidates appear in a panel next to the caret. Space commits the highlighted candidate, digits pick by position.

| Action | Default |
| --- | --- |
| Toggle Chinese / English | Tap `Control` then `Shift` (tap, not hold) |
| Open settings | `Cmd` + `;`, or the menu bar item |
| Next / previous candidate | `=` / `-`, or arrow keys |
| Expand page | `.` when more candidates exist |

The settings window covers input behaviour, hotkeys, per-app Chinese/English switching, context, appearance, models, user dictionary, and About.

### Models

The model pane configures OpenAI-compatible endpoints used for polish suggestions and continuation. Endpoints are stored per profile with the API key in the login keychain. Fetching a model list filters to text models — image, video, embedding, speech, and rerank entries are dropped before they reach the picker, and only the filtered list is saved.

### User dictionary

Learned frequencies live in `~/Library/Rime/*.userdb`, the same place librime keeps them, maintained by librime itself. The dictionaries pane adds dictionaries and enables or disables the installed ones.

## Limitations

- **Apple Silicon only.** `mac/build.sh` hardcodes an arm64 target. Building for Intel needs a universal target and a universal librime.
- **No bundled schema.** You supply `~/Library/Rime`. Without it there are no candidates.
- **librime is not a system dependency.** `mac/build.sh` links against `mac/vendor/librime.dylib`, built with the octagram grammar plugin. Homebrew's librime does not include it, so the vendored copy is required.
- **Windows and iOS are not shipped.** `windows/` and `ios/` hold scaffolding; neither builds a working input method today.
- **No code signing identity.** The bundle is ad-hoc signed. macOS may re-prompt for input source permissions after an update.

## Development

```console
$ cd mac && ./build.sh          # build build/fanginput.app
$ node --test --test-force-exit tests/architecture.test.js
$ swift tests/candidate_placement_test.swift
```

`mac/build.sh` copies `mac/web/` into the bundle verbatim. Web assets come from the [fang-material-style](https://github.com/flyingludens/fang-material-style) library; `md-runtime.js` and `fd-runtime.js` are generated there, while `fd-app.js`, `fd-styles.css`, and `index.html` are edited in this repo.

Style changes require the library's full check:

```console
$ cd ../fang-material-style && npm run check
```

Debug logging is off by default. Set `FANGINPUT_DEBUG=1` when launching the binary to log every keystroke and query:

```console
$ FANGINPUT_DEBUG=1 ~/Library/Input\ Methods/fanginput.app/Contents/MacOS/fanginput
```

## Contributing

Open an issue for bugs and design questions; pull requests are welcome for fixes and tests. Run the test commands above before submitting. Details in [CONTRIBUTING.md](CONTRIBUTING.md).

Security issues: see [SECURITY.md](SECURITY.md).

## License

MIT © 2026 flyingludens. See [LICENSE](LICENSE).
