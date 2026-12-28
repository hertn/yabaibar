<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="YabaiBar icon: three tiled windows on a blue square">
</p>

<h1 align="center">YabaiBar</h1>

<p align="center">yabai tiling settings, made easy on Mac: every setting and shortcut in one place, right in your menu bar.</p>

<p align="center">
  <a href="https://github.com/hertn/yabaibar/releases/latest"><img src="https://img.shields.io/github/v/release/hertn/yabaibar?style=flat&labelColor=15181e&color=2f6fec&label=version" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-12%2B%20·%20Intel%20%2B%20Apple%20Silicon-555?style=flat&labelColor=15181e" alt="macOS 12 or later, Intel and Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat&labelColor=15181e" alt="MIT license"></a>
  <a href="https://ko-fi.com/hertn"><img src="https://img.shields.io/badge/support-❤%20Ko--fi-ff5e5b?style=flat&labelColor=15181e" alt="Support on Ko-fi"></a>
</p>

## What it does

- **On, off or pause.** Turn tiling off from the menu bar, or pause it for 5, 15 or 60 minutes.
- **2×2 grid in one click.** Make 2×2 Grid in the menu snaps four windows into equal quarters.
- **yabai is built in.** Install one app and you're done: no Homebrew, no config files.
- **Every setting in the app.** Layout, gaps, mouse, spaces, rules, shortcuts. Change it and it applies at once. Search finds any setting.
- **Shortcuts you can see.** All your keys are listed in the menu and in Settings, searchable, and you can record new ones.
- **Profiles.** Four built in. Save your own and share them as `.yabaibar` files.
- **Updates itself.** It checks for new versions and installs them with one click.

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/general.png" alt="Settings, General tab: yabai switch, pause buttons, accessibility allowed, open at login and update options"></td>
    <td><img src="docs/screenshots/windows.png" alt="Settings, Windows tab: a small layout preview, Tiled, Stacked or Floating, and how new windows split"></td>
  </tr>
  <tr>
    <td align="center">General</td>
    <td align="center">Windows</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/shortcuts.png" alt="Settings, Shortcuts tab: a search box and key caps like Option H next to Focus window left"></td>
    <td><img src="docs/screenshots/profiles.png" alt="Settings, Profiles tab: built-in Default, Roomy, Stacked and Floating profiles with previews, and your own profiles below"></td>
  </tr>
  <tr>
    <td align="center">Shortcuts</td>
    <td align="center">Profiles</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/rules.png" alt="Settings, Rules tab: Calculator and System Preferences set to float"></td>
    <td><img src="docs/screenshots/extras.png" alt="Settings, Extras tab: System Integrity Protection status, helper permission, and a plain explanation of SIP"></td>
  </tr>
  <tr>
    <td align="center">Rules</td>
    <td align="center">Extras</td>
  </tr>
</table>

## Install

1. Download the YabaiBar `.dmg` from the [latest release](https://github.com/hertn/yabaibar/releases/latest).
2. Open it and drag **YabaiBar** into the Applications folder.
3. Open it. macOS will say it can't check the developer: open **System Settings → Privacy & Security** and click **Open Anyway**.
4. Allow YabaiBar under **Accessibility** when asked. This lets yabai move and resize windows.

If you used yabai or skhd from Homebrew before, stop those services first (`yabai --stop-service`, `skhd --stop-service`) so the keys don't clash.

### Extras

Window transparency, hiding shadows, animations and instant space switching need System Integrity Protection partly turned off. Everything else works without it. The Extras tab explains what SIP is and walks you through it step by step.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh           # builds, runs the self-test, installs to ~/Applications
./build.sh release   # also makes the .dmg for a release
```

`build.sh` copies the yabai binary from Homebrew (`brew install asmvik/formulae/yabai`) into the app.

## Credits

YabaiBar bundles [yabai](https://github.com/asmvik/yabai) by Åsmund Vikane, MIT License ([notice](THIRD_PARTY_NOTICES.md)). YabaiBar is not made by or affiliated with the yabai project.

## Support

YabaiBar is free, with no ads and no tracking. If it saves you some fiddling, you can [buy me a coffee on Ko-fi](https://ko-fi.com/hertn).

## License

MIT, see [LICENSE](LICENSE).
