# TODO norville/dotfiles

## Instructions
Write each item as ``- [ ] `<distro>-<machine>`: <description>``, e.g.
``- [ ] `ubuntu-workstation`: …``. Tick finished items (`- [x]`) and delete them
once committed; git history keeps the record.

- `<distro>`: `darwin`, `arch`, `cachyos`, `fedora`, `ubuntu`, `debian`, `rocky`,
  `rpi` (Raspberry Pi OS), `linux` (every Linux distro), `all`.
  Combine several with commas: `arch,cachyos`.
- `<machine>`: `workstation`, `terminal`, `server`, `all`.

Values follow the repo's `osid` (without `linux-`) and `machine`. Valid combinations:
`darwin`, `arch`, `cachyos` and `fedora` are workstation-only; `debian`, `rocky` and
`rpi` are terminal or server; `ubuntu` can be any of the three.

## Features or fixes to implement
- [ ] `all-workstation`: `fastfetch` logo does not change with distro, it stays `cachyos`'s
- [ ] `all-all`: add a prompt style for the console (TTYs) that needs no Nerd/Unicode fonts
- [ ] `linux-all`: consider using `bash` instead of `zsh` inside the console
- [ ] `cachyos-workstation`: find a better way to reconcile `noctalia` config files
- [ ] `all-workstation`: add Joplin desktop app to package matrix and configure Dropbox sync with encryption
- [ ] `all-workstation,terminal`: consider installing Claude Code and Desktop via url
- [ ] `cachyos-workstation`: fix screenshot keybind, drop `niri` and use `noctalia`
- [ ] `all-workstation`: fix `zed` terminal, implement dedicated theme and prompt
- [ ] `all-workstation`: add `Joplin` to package matrix and track its dotfiles:
  - `~/.config/joplin-desktop/settings.json` except line `api.token`
  - `~/.config/joplin-desktop/userchrome.css`
  - `~/.config/joplin-desktop/userstyle.css`
- [ ] `linux-workstation`: fix `yazi`'s `vfs.toml`