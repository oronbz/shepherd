# Shepherd

<p align="center">
  <img src="docs/images/avatars/ram/idle.png" width="96" height="96" alt="Ram">
  <img src="docs/images/avatars/block/idle.png" width="96" height="96" alt="Block">
  <img src="docs/images/avatars/soft-spark/idle.png" width="96" height="96" alt="Soft Spark">
  <img src="docs/images/avatars/catpuccino/idle.png" width="96" height="96" alt="Catpuccino">
  <img src="docs/images/avatars/unicorn/idle.png" width="96" height="96" alt="Unicorn">
  <img src="docs/images/avatars/squishy/idle.png" width="96" height="96" alt="Squishy">
  <img src="docs/images/avatars/butter-stick/idle.png" width="96" height="96" alt="Butter Stick">
  <img src="docs/images/avatars/boba-buddy/idle.png" width="96" height="96" alt="Boba Buddy">
  <img src="docs/images/avatars/gopher/idle.png" width="96" height="96" alt="Gopher">
</p>

<p align="center"><a href="assets/avatars/README.md#reactions">Meet the flock and every reaction</a></p>

A cute, quiet hand-drawn desktop companion for coding agents in Herdr and Rex.

Shepherd lives above ordinary macOS windows, reacts when agents work, finish, or need input, and takes you back to the relevant Herdr or Rex pane when clicked.

## Status

The macOS companion runs locally: he floats above ordinary windows, breathes and
blinks, reacts to hovering, remembers where he is dragged, and quits from his
own right-click menu. He watches every supported multiplexer that is running,
Herdr and Rex, at once. He concentrates while an agent works,
hops once when a response ends, and waves then holds a questioning pose while
an agent waits for you; sessions from both multiplexers combine into one
reaction. Turned on from his menu, the hop and the wave each
throw a short burst of sparkles around him so they catch your eye from across
the screen. Clicking him takes you to the pane behind his reaction. For a
Herdr session he brings the app running that Herdr forward: its Ghostty
terminal, or Rex when Herdr runs inside a Rex pane. For a Rex session he
focuses its pane and brings Rex forward, launching it if only its server runs. His right-click menu holds
his only controls: pick his avatar (Ram, Block, Soft Spark, Catpuccino, Unicorn, Squishy, Butter Stick, Boba Buddy or Gopher), turn
his sparkles on or off (off by default), connect or disconnect, turn Open at Login on or off (off by default), and quit. He never starts at login unless you turn on Open at Login: installing the
plugin, its startup hook or its `Connect Shepherd` action starts him, or you
launch him by hand.

## Installing him

Prerequisites: macOS 26.6 or newer, [Homebrew](https://brew.sh), Herdr 0.8 or
newer. Ghostty is needed only for Herdr running in Ghostty, where clicks bring
its exact terminal forward; Herdr running in Rex needs nothing extra.

```bash
herdr plugin install oronbz/shepherd/plugin
```

Herdr's preview lists the plugin's one build step, which installs the
`shepherd` cask from [oronbz/tap](https://github.com/oronbz/homebrew-tap) into
`/Applications`, or upgrades it when he is already installed. Without Homebrew
the install stops and points to it; if Homebrew fails, the install fails with
its output and the plugin is not registered. Once Homebrew is done the build
step starts him, watching Herdr's default session; in a named session, run
`Connect Shepherd` to point him at it. From then on the plugin's startup hook
wakes him with each Herdr server start and the `Connect Shepherd` action wakes
him on demand. No Xcode is needed.

He is ad-hoc signed, so macOS blocks his first launch. Open System Settings >
Privacy & Security, choose Open Anyway next to Shepherd, then run
`Connect Shepherd`. With Herdr in Ghostty, clicking
him asks once for permission to control Ghostty; that prompt can come back after an upgrade,
because each build carries a new signature.

To update him, reinstall the plugin with the same command, which also
restarts him, or run `brew upgrade --cask shepherd` and then
`Connect Shepherd`. To remove him, run
`brew uninstall --zap --cask shepherd`, then `herdr plugin uninstall shepherd`.

### With Rex only

Rex needs no plugin: Shepherd finds the Rex server on his own whenever it is
running, and reacts to any agent that reports its status to Rex, such as
Claude Code. Prerequisites: macOS 26.6 or newer, [Homebrew](https://brew.sh)
and Rex 1.0.2-preview.1 or newer (control API revision 37); he ignores an older Rex
server as if it were not running.

```bash
brew install --cask oronbz/tap/shepherd
```

Launch him once from `/Applications` (the first launch needs Open Anyway in
System Settings > Privacy & Security, as above), then right-click him and turn
on Open at Login so he starts with your Mac; Rex has no startup hook to wake
him. Tip: turn on Remote Control in Rex (Rex Settings > General) so clicking
him lands Rex on the exact workspace and pane; without it he focuses the pane
on the Rex server and brings Rex forward, but Rex stays on whichever workspace
it was showing. To update him, run
`brew upgrade --cask shepherd` and launch him again; to remove him, run
`brew uninstall --zap --cask shepherd`. If you also use Herdr, the plugin
install above is all you need: one Shepherd watches both.

### From a checkout

Developer builds need Xcode 27 and `herdr` on `PATH`.

```bash
tools/install.sh
```

This builds a Release `Shepherd.app` into `~/Applications`, links the Herdr
plugin from `plugin/`, and starts him. Re-running it rebuilds and replaces only
those pieces; Herdr's own configuration, other plugins and everything under
`~/.claude` are left alone. Linking skips the plugin's build step, so Homebrew
is not involved. Set `SHEPHERD_INSTALL_DIR` to install elsewhere.

```bash
tools/uninstall.sh
```

removes the app, the plugin link, and Shepherd's preferences and support
files, and nothing else. See
[Herdr integration](docs/herdr-integration.md) for what the controls do, the
state mapping, protocol notes, limitations and the live demo script, and
[Rex integration](docs/rex-integration.md) for the Rex wire details.

A developer install and a Homebrew install of Shepherd must not coexist: both
share one bundle id, and Herdr refuses to install the plugin over a linked
one. Remove one before installing the other; see
[releasing](docs/releasing.md).

## Developing him

Open `Shepherd/Shepherd.xcodeproj` and run the `Shepherd` scheme on `My Mac`. He
appears in the lower right of the screen, with no Dock icon and no menu-bar
icon; right-click him for his menu. He also watches the Rex server at
`~/Library/Application Support/rex/server.sock` when it is running. `Shepherd/Shepherd/Resources/Avatars` links
the committed avatar packs in `assets/avatars`, which are drawn in code; see
[the avatar README](assets/avatars/README.md). A development launch yields to an installed
copy that is already running; quit that one first. Without the plugin he
watches Herdr's default socket.

Tests: `Shepherd/ShepherdTests` (Swift Testing) covers every avatar's frame map, animation
timing, reaction selection, which reactions sparkle, drag-versus-click, position restoration, realistic
Herdr snapshots and events and recorded Rex control-API frames driving his
reactions through fake transports, the WebSocket framing Rex needs, and
his menu's avatar, sparkles, connect, disconnect, Open at Login and quit controls. `tools/test-plugin.sh`
runs the plugin's Homebrew build step against a fake `brew`. Checks the issues
ask for that no test can reach are listed in
[manual verification](docs/manual-verification.md).

Gopher adapts [Renee French’s Go Gopher](https://go.dev/doc/gopher/README); see the
[artwork credit and license](assets/avatars/gopher/ATTRIBUTION.md).

## Project docs

- [Domain glossary](CONTEXT.md)
- [Architecture decisions](docs/adr/0002-package-as-a-herdr-plugin-and-companion.md), [watching every multiplexer](docs/adr/0003-watch-every-running-multiplexer.md)
- [Herdr integration](docs/herdr-integration.md)
- [Rex integration](docs/rex-integration.md)
- [Releasing](docs/releasing.md)
