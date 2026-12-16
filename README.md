# tern-fff

`fff-nav` is a [Tern](https://docs.stencil.so/tern) plugin. It opens a live fuzzy picker over every terminal pane, matched by working directory, session (space), tab, program and title.

What it adds over Tern's built-in navigator:

- **Grouped by space.** Rows sit under one header per space, so you can see which panes share a space. The current space is marked.
- **Recency first.** Every focus change is recorded, including native ones (click, key, tab or space switch). Panes and spaces you used lately rank higher, so a short query, or just the arrow keys, lands on your hot spots. With an empty query the previous pane is selected, so Enter jumps back.
- **All machines.** Panes on remote Tern hosts are listed under `<host> · <space>` and focus works across hosts.
- **Directories.** Queries also search directories under configured roots (fff's directory search) and open a match in a new tab.
- **Pin and jump back.** Pinned panes rank first; one command toggles between the last two panes.

## Install

```sh
tern plugin install github.com/ditwrd/tern-fff
```

Then run **Go to terminal (by cwd)...** from the palette, or bind it. Commands: `open`, `jump-back`, `toggle-pin`.

The matcher is a Rust helper, `fff-nav-match`. It is not in the repository. On first use the plugin downloads the helper for your machine from the GitHub Release that matches the plugin version (`v<version>`). It checks the tarball's SHA-256 against the release's `SHA256SUMS`, extracts it, and caches it in the plugin data directory (`tern.plugin.data`). The picker keeps working during the download with the built-in scorer, and a toast reports when the helper is installed or the download failed.

Supported platforms: macOS (arm64, x86_64) and Linux (x86_64, arm64, glibc). On other platforms, or when offline, the plugin uses the built-in scorer and directory search is off.

Local build: `bash helper/build.sh` writes `bin/fff-nav-match`. A dev build in `bin/` takes precedence over the cached download.

Release (maintainers): bump `version` in `helper/Cargo.toml` and `HELPER_VERSION` in `lib/helper.luau` together, then tag `vX.Y.Z`. The release workflow builds the four platform tarballs and `SHA256SUMS` and attaches them to the release.

Testing hook: setting `FFF_NAV_RELEASE_BASE` to a directory URL (for example `http://127.0.0.1:8000`) makes the plugin fetch `SHA256SUMS` and the tarballs from there instead of GitHub. It exists for local testing only.

## Query mode

**Mode L**: a live query. Rows re-rank and re-highlight on every keystroke. Up/Down move over rows (group headers are skipped), Enter goes to the pane or opens the directory.

## Query syntax

Plain words fuzzy-match the whole row. Tokens with a prefix are substring filters on one field: `@space` (also matches a host name for remote panes), `!program`, `/path` (working directory).

## Config

Optional `config.json` in the plugin data directory (`tern.plugin.data`):

```json
{ "roots": ["~/projects"], "max_depth": 4, "group": true }
```

## Develop

Tools come from [mise](https://mise.jdx.dev): `mise install`.

```sh
mise exec -- luau tests/helper_test.luau        # also match_test, model_test, dirs_test
mise exec -- luau-lsp analyze --definitions=tests/tern_stub.d.luau window.luau ui.luau lib/*.luau
bash helper/build.sh                            # build bin/fff-nav-match for local use
```

## Limits

- The picker shows at most 200 rows; the rest shows as `N more...`.
- The matcher helper is downloaded for macOS (arm64, x86_64) and Linux (x86_64, arm64). Elsewhere, or offline, the built-in scorer is used (ASCII only, no typo tolerance, no directory search).
- Directory search runs on this machine only, not on remote hosts.
- Remote pane `cwd` is empty until that pane's shell reports it.
