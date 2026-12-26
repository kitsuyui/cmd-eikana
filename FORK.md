# Reviewed source builds

This fork tracks [dominion525/cmd-eikana](https://github.com/dominion525/cmd-eikana),
which derives from [iMasanari/cmd-eikana](https://github.com/iMasanari/cmd-eikana).
The upstream baseline is recorded as a full commit in `UPSTREAM_REVISION`.
Retain the MIT license and original attribution.

## Build and test locally

Use an Apple Silicon Mac running macOS 26 or later, full Xcode 26 or newer,
Git, Python 3 and Bash. Select the Xcode developer directory before building.

```sh
git clone git@github.com:kitsuyui/cmd-eikana.git
cd cmd-eikana
./Scripts/upstream-status.sh
./Scripts/test-local.sh
./build.sh
```

Install only `build/⌘英かな.app`. Quit other Command-key utilities before
launching it. The build script does not install or open the app.
The Xcode scheme retains the upstream editor, helper and remapping mode for
compatibility tests. Running the Xcode scheme as an app can register a login
item and request Accessibility. The test host skips these operations.

The distribution compiles the shared Command menu, detector and monitor with
a small entry point under `Fork/`. Its arm64 executable requires macOS 26,
uses Hardened Runtime and has only the App Sandbox entitlement. The release
does not include a login helper, URL handler, remapping engine, updater,
network entitlement or file access exception. It has a separate bundle ID,
`io.github.kitsuyui.cmd-eikana`. Other distributions keep their own settings.

The default signature is ad hoc. Rebuilding or moving the app may require
granting Input Monitoring again. For a certificate-based build, specify
`CODESIGN_IDENTITY='Developer ID Application: YOUR IDENTITY' ./build.sh`.
Public binary distribution also requires a notarization plan. The local
receipt in `build/build-receipt.txt` records the commit, working tree status,
toolchain, OS and executable hash. Keep the source and toolchain for recovery.

## Choose an action

Click **⌘⇄** or **⌘!** in the menu bar. For each Command key, choose an
enabled keyboard input source or **Send Eisu Key** or **Send Kana Key**.
An unset side does nothing. A disabled or removed source stays visible and
is never replaced automatically. Selecting an action saves it without
changing the active input source.

- **Input Monitoring** allows a passive tap to detect a single Command press.
  Use **Open System Settings** in the startup guide. Add this bundle with
  **+** if it is missing, then choose **Check Input Monitoring** or reopen
  the app if macOS asks. The app does not log typed characters.
- **Direct selection** uses the exact input source ID and never asks for
  event posting. Some input methods update the menu before the focused text
  field adopts the new mode.
- **Eisu and Kana** follow the system keyboard behavior. They cannot guarantee
  a specific input method. Confirming a key action while access is missing
  requests event posting once. On macOS 27.3 or later this can appear under
  [System & App Protection Override](https://developer.apple.com/forums/thread/857997).
  The OS permission is broader than these two keys. Denial or revocation
  suppresses posting while the other side can still select a source directly.
  Reopen the menu to check access or return both sides to direct selection.
  You can revoke unused access in System Settings.

Tap and release a single Command key within half a second. Other key presses,
modifiers (including Caps Lock), clicks, drags, scrolling, secure input and
monitoring interruptions cancel a tap. A permitted key action sends one
unmodified down/up pair. Test both sides and shortcuts in a text editor
after granting access. Never use a password field for a test.

### Optional setup before launch

With the installed app closed, set `app` to its path. List available IDs
and supply two of them in left-to-right order. Both are checked before any
preference changes. Neither command starts monitoring or sends events.

```sh
binary="$app/Contents/MacOS/⌘英かな"
"$binary" --check-sources
"$binary" --configure-direct "$leftID" "$rightID"
```

## Verification

CI uses a standard Apple Silicon runner with read-only repository access.
It runs the same test and build scripts. Tests use injected services for
permissions, switching and delivery. Coverage in the Actions summary refers
to the compatibility test host. The build verifies the shipped binary's
architecture, minimum OS, entitlements, signature, embedded files and imports.
These checks complement review. They do not exercise real system grants or
IME behavior.

Upstream publishing workflows are owner-gated. Never add upstream signing,
update-feed or Homebrew credentials to this fork.

## Follow upstream without automatic adoption

Run `./Scripts/upstream-status.sh` when updating or before the next macOS upgrade.
It recreates the read-only `upstream` remote after a fresh clone, fetches only
`master`, and compares it to `UPSTREAM_REVISION`. It never merges or executes new
upstream code. There is no scheduled auto-merge or app auto-update.

1. Read `git diff "$(cat UPSTREAM_REVISION)" upstream/master` and the upstream PRs.
   Review *all* changes, especially key-event handling, persistence, networking,
   package dependencies, Xcode build phases, signing and GitHub workflows.
2. On a clean checkout, create a topic branch and merge the chosen full upstream
   commit with `git merge --no-commit --no-ff <reviewed-sha>`. Resolve conflicts
   while retaining the local trust boundaries above. Do not use a blanket strategy
   that silently drops either upstream fixes or local protections.
3. Record the adopted SHA in `UPSTREAM_REVISION`, document the review scope, then
   run `./build.sh` and `./Scripts/test-local.sh`. Inspect the *entire* resulting
   diff, including the regression guard and workflows themselves.
4. Commit, review and merge into this fork's default branch. Only then build the
   installation candidate from that commit. Never push to upstream.
5. Before installing, preserve the previous app/settings. Check left/right Command,
   Command shortcuts, permission denial and sleep/wake behavior. Avoid
   running two key remappers with the same mapping simultaneously.

The initial baseline is v2.6.0. Initial review covered the updater, bundle IDs,
login-item paths, dependencies, build scripts and publishing workflows. It is not
an exhaustive audit of all inherited source or a guarantee of upstream safety.
The source remains available for independent maintenance if upstream stops.
