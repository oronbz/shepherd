# Manual verification

Checks the GitHub issues ask for that no test can reach, run by hand on the
owner's Mac. Everything a test process can observe is covered by
`ShepherdTests`.

Build and run from Xcode (scheme `Shepherd`, destination `My Mac`), or install
with `tools/install.sh`. The app has no Dock icon and no menu-bar icon:
Shepherd himself is the whole interface, and right-clicking him opens his menu.

## A real Rex session (#17)

Partly verified on 2026-12-08 with a dev build against Rex.app 1.0.1-preview.1
and its server 1.0.2-preview.1 (control API revision 37). Quit the installed
Shepherd first (one instance runs at a time) and run the dev build; reopen the
installed one afterwards. Rex.app is running and Claude Code runs in a Rex
pane.

- [x] Sending a prompt makes him concentrate.
- [x] When the response ends he hops once, then idles.
- [x] Subagents starting and finishing add no hop or flicker; he hops once
      when the main turn ends.
- [x] A permission prompt or a question makes him wave, then hold the
      questioning pose; answering it sends him back to concentrating.
- [x] Exiting Claude Code mid-turn or a turn ending in an error never leaves
      him stuck: he rests or hops like a finished turn.
- [x] Choosing Disconnect and then Connect from his menu while the agent is
      finished does not make him hop.
- [x] An upgrade keeps a disconnect: with the previous release disconnected,
      the new build shows Connect and rests.
- [x] With Rex's Remote Control off (Rex Settings > General), switch Rex.app to
      another workspace, then click him: Rex.app comes forward and the agent's
      block is focused on the server, though Rex.app stays on the other
      workspace.
- [x] With Remote Control on, the same click lands Rex.app on the agent's
      workspace with its window selected, also for a pane opened after he
      connected.
- [x] With no session to show and Rex running, clicking him brings Rex.app
      forward.
- [ ] Restarting the Rex server (`rex server stop`, then `rex server start`)
      makes him rest, then show the current state within the backoff without
      hopping; starting Rex after him is picked up on its own; quitting Rex
      leaves Herdr's sessions driving him.
- [ ] With Rex.app quit (its server still running), clicking him launches
      Rex.app.
- [ ] The Rex-only install (`brew install --cask oronbz/tap/shepherd`, no
      Herdr) reacts to Rex agents.
- [x] Herdr behaves as before: a Herdr agent stuck at a prompt makes him
      wave and hold the questioning pose, a working one makes him
      concentrate, and a finished response makes him hop; a Herdr hop plays
      while a Rex agent keeps working.
- [ ] Clicking him on a Herdr session focuses the Herdr pane and raises
      Ghostty.
- [ ] Herdr running inside a Rex pane: clicking him focuses the Herdr pane and
      brings Rex.app forward (launching it if only its server runs); with
      Herdr clients in both Ghostty and Rex, Ghostty is raised.
- [x] Open at Login (right-click him) adds him to System Settings > General >
      Login Items & Extensions, enabled with no approval prompt; choosing it
      again disables the login item.
- [ ] With Open at Login on, logging out and back in starts him.

## Install through the Herdr plugin (#6)

Verified by the owner on 2026-09-23 with v0.1.0, installing from the
`feat/06-install-through-herdr-plugin` branch (`--ref`). Upgrade paths were
checked on later releases as noted below.

Start with no developer install (`tools/uninstall.sh`) and no cask
(`brew uninstall --zap --cask shepherd`). `tools/test-plugin.sh` passes.

- [x] `herdr plugin install oronbz/shepherd/plugin` shows a preview that lists
      the `bash shepherd-install-app.sh` build step.
- [x] Confirming it installs the `shepherd` cask into `/Applications`
      (`brew list --cask shepherd` succeeds) and registers the plugin
      (`herdr plugin list` shows `shepherd`).
- [x] The install starts him right away (after approving his first launch
      under Privacy & Security and running `Connect Shepherd`), watching the
      default Herdr session. The owner's Mac has Gatekeeper assessments
      disabled, so he started with no prompt and the approval step is still
      unobserved.
- [x] A new Herdr server (`herdr --session shepherd-check`) starts him from the
      startup hook, and `Connect Shepherd` wakes him when he has been quit.
- [x] With an older cask installed (`brew info --cask shepherd` shows it
      outdated), running the same `herdr plugin install` again upgrades it to
      the latest release rather than failing, and he is running again when it
      finishes. Verified on 2026-12-01: reinstalling the plugin upgraded
      v0.1.7 to v0.1.8, registered the new plugin revision, and started the
      release with Boba Buddy still selected.
- [x] With an older cask installed (`brew info --cask shepherd` shows it
      outdated), `brew upgrade --cask shepherd` upgrades him. Verified on
      2026-11-18, upgrading v0.1.6 to v0.1.7: he was quit, upgraded and
      reopened.

## Homebrew cask (#5)

Verified by the owner on 2026-09-23 with v0.1.0.

- [x] `tools/release.sh` refuses to run when the app's version and the plugin
      manifest's differ, and otherwise prints the zip path and its sha256.
- [x] `brew style` and `brew audit --cask --online oronbz/tap/shepherd` pass.
- [x] With no developer install present, `brew install --cask
      oronbz/tap/shepherd` puts `Shepherd.app` in `/Applications`, and he
      launches after approving him once under Privacy & Security. The owner's
      Mac has Gatekeeper assessments disabled (`spctl --status`), so he
      launched with no prompt and the approval step is still unobserved.
- [x] `brew info --cask shepherd` shows the released version.
- [x] With him running, `brew uninstall --cask shepherd` quits him before the
      app is removed.
- [x] After reinstalling and launching him, `brew uninstall --zap --cask
      shepherd` leaves no `/Applications/Shepherd.app`, no
      `~/Library/Application Support/Shepherd` and no
      `~/Library/Preferences/com.oronbz.Shepherd.plist`
      (`defaults read com.oronbz.Shepherd` fails).

## Remove launch at login (#4)

Verified by the owner on 2026-09-23.

- [x] Right-clicking him offers only Avatar, Disconnect from Herdr / Connect
      to Herdr and Quit Shepherd, and the connection item swaps its title when
      chosen. A Debug build also shows the development-only Reaction submenu.
- [x] `tools/uninstall.sh` quits him, unlinks the plugin, and removes the app,
      preferences, support files and the plugin config dir without launching
      the app; Herdr's config, other plugins and `~/.claude` are untouched.
