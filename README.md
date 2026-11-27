Adding Unikey(VN)[Ibus] to the dotfile's settings

## Dotfiles manager

`manage.sh` is exposed as `dotfiles` (`~/.local/bin/dotfiles`). All files for a
set live in one folder named after the set — `Sekaipop/` here — and are
symlinked into `~/.config`. Set `DOTFILES_SET` to use a different set folder.

```sh
dotfiles status          # link state of every managed file
dotfiles list            # managed files (--all includes local/skipped)
dotfiles diff [file]     # compare repo vs deployed files
dotfiles link            # flattens any .config/ into the set folder, then re-links files
dotfiles clone <url> [name] [--activate]
                         # clone a dotfile repo into ONE folder named after it
dotfiles get <url> [path] [--force]
                         # download a dotfile into the set folder and link it
dotfiles normalize [name] # flatten .config/ into a set folder manually
dotfiles adopt            # list dotfiles in ~/.config not in the active set
dotfiles adopt <file>    # adopt one: move into the set, link back (nothing deleted)
dotfiles add <file>      # same as adopt for a single file
dotfiles unlink <file>   # turn a link back into an independent real file
dotfiles remove <file>   # remove a managed file (link + set copy, backed up)
dotfiles remove <name>   # remove a dormant set by name (backed up)
dotfiles remove --set <name> [--yes]
                         # same, explicitly; requires --yes to confirm
dotfiles backup          # archive locally-modified managed files only
dotfiles update          # git pull (autostash) + link (--packages also runs install.sh)
dotfiles install         # full install.sh (packages, links, theme)
dotfiles doctor          # health check
```

Files owned by SekaiPop or by the local machine (theme output, `monitors.lua`,
`starship.toml`, the old rice's configs) are listed as `LOCAL`/`SKIP` and are
never overwritten. Set `DOTFILES_REPO` to manage another checkout, or
`DOTFILES_SET` to point at a differently named set folder.
