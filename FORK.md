# Reviewed source builds

This fork tracks [dominion525/cmd-eikana](https://github.com/dominion525/cmd-eikana),
which derives from [iMasanari/cmd-eikana](https://github.com/iMasanari/cmd-eikana).
The upstream baseline is recorded as a full commit in `UPSTREAM_REVISION`.
Retain the MIT license and original attribution.

## Build and test locally

Requirements: Apple Silicon Mac, full Xcode with macOS SDK (Xcode 26 or newer),
Command Line Tools selected with `xcode-select`, Git, Python 3, and Bash.
The initial local verification uses Xcode 27.1 on macOS 27.0.1.

```sh
git clone git@github.com:kitsuyui/cmd-eikana.git
cd cmd-eikana
./Scripts/upstream-status.sh
./build.sh
./Scripts/test-local.sh
```

`build.sh` produces `build/⌘英かな.app` and `build/build-receipt.txt`, verifies
its identity and arm64 architecture, and verifies its signature. It does not
install or launch the app, register login items, or alter Accessibility settings.
Tests launch a separate host; startup registration and keyboard monitoring are
skipped in that host. Test settings may be written under this fork's bundle ID.

The build has no third-party package dependencies. It uses Apple SDK frameworks;
Sparkle and its binary package have been removed. Automatic package resolution
is disabled, and the preflight rejects reintroduced remote packages or Xcode
shell build phases until explicitly reviewed. This is a recoverable source build,
not a claim of bit-for-bit reproducibility across Xcode/SDK versions.

Signing defaults to ad-hoc, with no implicit Keychain identity selection or
notarization. To use your own certificate explicitly:

```sh
CODESIGN_IDENTITY='Developer ID Application: YOUR IDENTITY' ./build.sh
```

Ad-hoc builds are for local use and can require renewed Accessibility permission
when rebuilt. Public distribution requires a separate signing/notarization plan.
The receipt records the commit, dirty state, toolchain, OS and executable hash.
For a durable provenance record, build from a committed clean checkout. Preserve
that commit and toolchain; a hash alone does not preserve the source.

## Trust boundaries

- Main bundle ID: `io.github.kitsuyui.cmd-eikana`. Helper and URL scheme are also
  isolated from both upstream versions. Existing settings/permissions are not migrated.
- No updater controller, update feed or upstream update signing key is used.
  The settings UI states that updates are installed manually.
- Upstream publishing workflows are owner-gated. Do not add upstream signing,
  update-feed or Homebrew credentials to this fork.
- `Scripts/verify-fork.py` checks important invariants in source and build output.
  It is a regression guard, not a malware scanner or a substitute for code review.
- The app still requires powerful keyboard/Accessibility permissions when installed.
  Review event handling and any newly introduced networking before trusting a build.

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
   Command shortcuts, application exclusions, sleep/wake and login behavior. Avoid
   running two key remappers with the same mapping simultaneously.

The initial baseline is v2.6.0. Initial review covered the updater, bundle IDs,
login-item paths, dependencies, build scripts and publishing workflows. It is not
an exhaustive audit of all inherited source or a guarantee of upstream safety.
The source remains available for independent maintenance if upstream stops.
