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
- [ ] `rpi-terminal`: fix `op` error after `chezmoi apply`
> ```bash
> chezmoi: .ssh/ansible_at_chikyu.pub: template: private_dot_ssh/private_ansible_at_chikyu.pub.tmpl:6:4: executing "private_dot_ssh/private_ansible_at_chikyu.pub.tmpl" at <onepasswordRead "op://chikyu.lan/ansible_at_chikyu/public key">: error calling onepasswordRead: onepassword.mode is account, but OP_SERVICE_ACCOUNT_TOKEN is set
> ```
- [ ] `linux-workstation`: fix `yazi`'s `vfs.toml`
- [ ] `cachyos-workstation`: find a better way to reconcile `noctalia` config files
- [ ] `all-workstation`: track `tokyonight-*` themes for Claude Code Desktop
- [ ] `all-terminal`: track `tokyonight-*` themes for Claude Code CLI
- [ ] `all-workstation,terminal`: consider installing Claude Code CLI and Desktop via url
- [ ] `all-workstation`: add `Joplin` to package matrix and track its dotfiles:
  - `~/.config/joplin-desktop/settings.json` except line `api.token`
  - `~/.config/joplin-desktop/userchrome.css`
  - `~/.config/joplin-desktop/userstyle.css`
- [ ] `all-workstation`: config `Joplin` Dropbox sync with encryption
- [ ] `all-all`: add a prompt style for the console (TTYs) that needs no Nerd/Unicode fonts
- [ ] `linux-all`: consider using `bash` instead of `zsh` inside the console
- [ ] `all-workstation`: fix `zed` terminal, implement dedicated theme and prompt
