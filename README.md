<!-- LOGO -->
<h1>
<p align="center">
  <img src="assets/icon-pwr.png" alt="Zentty PWR" width="128">
  <br>Zentty PWR
</h1>
  <p align="center">
    A personal fork of <a href="https://github.com/dedene/zentty">Zentty</a>, the native macOS terminal for agent-driven development.
    <br />
    Same app underneath. A few changes that matter to one workflow.
    <br />
    <a href="#whats-different-here">What's different</a>
    ·
    <a href="#build">Build</a>
    ·
    <a href="#upstream">Upstream</a>
  </p>
</p>

> Not a product, and not a competing distribution. This exists so one person's
> machines can run the same customized build. Everything good here is Zentty's;
> see [Upstream](#upstream) for credit and [License](#license) for terms.

## What's different here

- **Worklane borders.** Each worklane group is outlined with a 2-3px border in its own color, so lane boundaries read at a glance instead of blending into one long list.
- **Lane colors: 8 families × 3 shades.** The color picker is a grid with one hue family per column (red, orange, yellow, green, cyan, blue, purple, pink) and three shades per family: the bright neon on top, two clearly darker shades below. Darker lanes get a stronger border and lighter title text on a dark sidebar so they stay as visible as the bright ones. Retired color names still work for existing lanes. See [Zentty CLI](docs/cli.md#color) for the names.
- **Collapsible worklanes.** The chevron on a worklane title (or right-click → Collapse Worklane, or View → Collapse All Worklanes) folds the lane to one line, such as "1 working · 1 needs you · 2 unread" (an idle lane just says "4 panes"). On a collapsed lane, a red count shows how many panes are waiting on you and a green count how many have a reply you haven't seen. Clicking anywhere on a collapsed lane expands it and opens the pane that needs you, else the newest unread reply, else the pane you last used there.
- **Collapse the worklane you leave.** With `collapse_inactive_worklanes = true` under `[sidebar]`, switching worklanes collapses the one you leave and expands the one you enter. Off by default. See [Configuration](docs/configuration.md#collapse-inactive-worklanes).
- **Sort worklanes by activity, pin lanes to top.** With `sort_worklanes_by_activity = true` under `[sidebar]`, the worklane with the newest prompt or reply moves to the top, and lanes hold still while the pointer is over the sidebar. Right-click → Pin to Top keeps a lane above the rest, sort on or off. Off by default. See [Configuration](docs/configuration.md#sort-worklanes-by-activity).
- **Pane rows show the latest activity.** Under each pane title is your last prompt ("You: …") or the agent's last reply (from Claude Code hooks). Within a worklane the most recently active pane sorts first, and the order holds still while the pointer is over the sidebar. The working-directory line, listening ports and scroll bar are gone; `show_server_ports = true` under `[sidebar]` brings the ports back.
- **Unread replies stand out.** A pane whose agent replied since you last looked shows a green dot and a bold green title, like an unread email. Clicking into the pane marks it read. Unread panes stay green across a quit and relaunch, while their resumed agents start up, until you open them or start a new turn.
- **Drag pane rows.** Drag a pane row to reorder it within a worklane or move it to another one.
- **New panes can start a program.** `new_pane_command = "claude --dangerously-skip-permissions"` under `[panes]` types that command into every pane you open inside a worklane (⌘D, splits, add pane below or above). New worklanes, restored panes and panes opened by `zentty` commands stay plain shells. See [Configuration](docs/configuration.md#new-pane-command).
- **`zentty pane add`.** Adds a pane to any worklane, where Add Pane Right would put it, and runs a command in it without switching worklanes or moving focus, even when that worklane is off screen. See [Zentty CLI](docs/cli.md#add).
- **No freeze when a pane closes mid-search.** A patch to the bundled Ghostty engine (`scripts/patches/`) fixes a deadlock that could hang the whole app when a pane closed while terminal search was still reporting results. `scripts/build_ghosttykit.sh` applies it.
- **`--json` actually works on `list` commands.** Upstream accepts the flag but the parent command consumed it before the subcommand could see it, so the human table printed regardless. Fixed by sharing one options group instead of declaring the flag twice.
- **Pane and worklane JSON carry stable identity.** Each object now includes its raw ID plus the full, untruncated title, so an external tool can resolve a pane ID to its current title. The human tables still truncate, as before.
- **Distinct name and icon.** The app installs as `Zentty-PWR.app` and ships its own icon, so it is never confused with an upstream install. The bundle identifier is deliberately unchanged, which keeps existing worklane and session state intact.

Everything else, including features, keybindings and behavior, is upstream Zentty. See the [upstream README](https://github.com/dedene/zentty#readme) for the full feature list, and [Zentty CLI](docs/cli.md) for command-line usage.

## Install

Download the latest build from the [releases page](https://github.com/pauldoubleyouare/zentty-pwr/releases/latest):

```bash
unzip Zentty-PWR-*.zip
xattr -dr com.apple.quarantine Zentty-PWR.app
mv Zentty-PWR.app /Applications/
```

The `xattr` step is required: these builds are not notarized, so macOS blocks a downloaded copy without it.

Or build from source:

```bash
git clone https://github.com/pauldoubleyouare/zentty-pwr.git
cd zentty-pwr
./scripts/build_ghosttykit.sh
xcodebuild -scheme Zentty -configuration Release -destination 'platform=macOS' \
  -derivedDataPath build build \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
./scripts/install_to_applications.sh
```

A build you make yourself carries no quarantine flag, so it needs no `xattr` step.

Unlike upstream, these builds are not notarized, and Sparkle auto-update is not configured. Pull and rebuild to update.

### Permission prompts and the signing identity

macOS keys permission grants (Desktop, Documents, Downloads, Full Disk Access, Accessibility) to an app's code signature. `xcodebuild` produces an ad-hoc signature, which has no stable identity, so every rebuild looks like a brand-new app and macOS re-prompts for everything. Terminal apps hit this hard: every permission a session or hook needs comes back after each build.

`scripts/install_to_applications.sh` fixes that by signing each build with the same local certificate before it lands in `/Applications`. Create the certificate once:

1. Open Keychain Access.
2. Menu: Keychain Access > Certificate Assistant > Create a Certificate.
3. Name: `Zentty PWR Local`. Identity Type: Self Signed Root. Certificate Type: Code Signing.
4. Create, then Done.

The script refuses to run if the certificate is missing. Set `SIGN_IDENTITY` to use a different name, or a real Developer ID if you have one. The previous install is kept at `/Applications/Zentty-PWR.app.previous`.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode
- `zig` on `PATH`
- `gettext` on `PATH`

## Build

Zentty requires a local `GhosttyKit.xcframework` before the app can build normally.

Build the framework:

```bash
./scripts/build_ghosttykit.sh
```

Then build the app:

```bash
xcodebuild -project Zentty.xcodeproj -scheme Zentty -destination 'platform=macOS' build
```

If you need to regenerate the Xcode project from [`project.yml`](project.yml):

```bash
bundle exec fastlane mac generate_project
```

### Dependencies

Swift package versions are pinned in `Zentty.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`, which is committed. The version ranges in `project.yml` say what is allowed; the resolved file says what actually ships. Release builds run with automatic package resolution disabled, so they fail rather than drift when the pins no longer satisfy the ranges.

To bump a dependency, update the range in `project.yml` if needed, then resolve and commit the new pins:

```bash
xcodebuild -resolvePackageDependencies -project Zentty.xcodeproj -scheme Zentty
git add Zentty.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
```

The release lane builds Sparkle's `generate_appcast` from the pinned Sparkle revision. It reuses a checkout that already sits at that revision (the release build's `build/SourcePackages`, or Xcode's DerivedData) and otherwise clones it into `build/sparkle-tools`. `bundle exec fastlane mac build_generate_appcast` builds the tool on its own.

More detail about the Ghostty bootstrap flow lives in [`docs/ghosttykit-setup.md`](docs/ghosttykit-setup.md).

## Test

Run the full test suite:

```bash
ZENTTY_TEST_DISPLAY_PROVIDER=betterdisplay scripts/test-on-virtual-display
```

Note: several tests assert against the upstream maintainer's home directory and
fail anywhere else. They fail on a clean checkout of upstream too, so treat that
set as a known-red baseline rather than a regression.

## Upstream

Zentty is built and maintained by [Peter Dedene](https://github.com/dedene) and Zenjoy BV. The worklane model, the Ghostty integration, the agent-status sidebar, and effectively all of the engineering are theirs. This fork is a thin layer on top.

To pull upstream changes in:

```bash
git remote add upstream https://github.com/dedene/zentty.git
git fetch upstream
git merge upstream/main
```

Changes here that are generally useful get sent back as pull requests rather than kept private.

## License

GNU General Public License v3.0 only (`GPL-3.0-only`), inherited from upstream. See [`LICENSE`](LICENSE).

If your organization cannot or does not want to comply with GPLv3, alternative commercial licensing may be available from Zenjoy BV. Contact `hallo@zenjoy.be`.

## Trademarks

The GPL covers the code, not the branding. Per [`TRADEMARKS.md`](TRADEMARKS.md), the Zentty name, logo and icons are not licensed for redistribution.

This fork ships its own icon and installs under its own app name for that reason. It is a personal build, not a distribution, and it is not affiliated with or endorsed by Zenjoy BV.
