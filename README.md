# dotfiles manager

`manage.sh` is a small command-line tool for managing dotfile sets from one
repository. Installed as `~/.local/bin/dotfiles`, it links files from a named
set folder into `~/.config`, protects local changes, and switches between sets
without deleting their files.

This is an independent project maintained in the owner's repository. It is not
a fork or copy of another dotfiles project.

## Concepts

- **Set** — a top-level folder in the repository (for example `Nought/`). Each
  set holds its own configuration tree; only one set is active at a time.
- **Active set** — stored in `$XDG_STATE_HOME/dotfiles/active-set` and used as
  the default when `DOTFILES_SET` is not set. `dotfiles sets` lists all sets and
  marks the active one.
- **Deployment** — files are symlinked, not copied, so edits made through
  `~/.config` are saved in the set folder. Switching sets removes links owned by
  other sets but never deletes their files; any dormant set can be activated
  again.
- **Path map** — an optional `.dotfiles-map` file in a set maps source prefixes
  to destinations outside `~/.config`, one tab-separated pair per line (for
  example `src` → `~/.local/share/<set>/src`).
- **Skip rules** — generated files, user-owned state, and entries in the
  built-in skip list are reported as `LOCAL` or `SKIP` and are never rewritten.
  A set can override this with a `.dotfiles-force` file listing patterns.

## Installation

Clone the repository, enter it, and expose the command on your `PATH`:

```sh
git clone https://github.com/Mahiru857/dotfile-manager.git
cd dotfile-manager
ln -sfn "$PWD/manage.sh" ~/.local/bin/dotfiles
```

`~/.local/bin` must be on `PATH`. Verify with `dotfiles help`.

## Commands

| Command | Purpose |
| --- | --- |
| `dotfiles sets` | List set names and show which one is active |
| `dotfiles status` | Show the link state of every file in the active set |
| `dotfiles list [--all]` | List managed files; `--all` includes local/skipped files |
| `dotfiles diff [file]` | Compare set files against deployed files |
| `dotfiles link [--dry-run] [--force]` | Flatten nested `.config/` folders, then link files |
| `dotfiles clone <url> [name] [--activate]` | Clone a repository into one folder named after the set |
| `dotfiles get <url> [path] [--force]` | Download a file into the active set and link it |
| `dotfiles normalize [name]` | Flatten `.config/` or `config/` into a set folder |
| `dotfiles activate <set>` | Switch the active set, restart its shell, and reload the compositor |
| `dotfiles deactivate` | Stop the active shell and remove its links; set files stay untouched |
| `dotfiles adopt [path...] [--force]` | List unmanaged `~/.config` entries, or adopt them into the set |
| `dotfiles add <file> [--force]` | Move a real config into the active set and link it back |
| `dotfiles unlink <file>` | Replace a symlink with an independent real file |
| `dotfiles remove <file>` | Remove one managed file, keeping a backup |
| `dotfiles remove <name>` | Remove a dormant set by name, keeping a backup tarball |
| `dotfiles remove --set <name> [--yes]` | Same, with an explicit confirmation step |
| `dotfiles backup` | Archive locally modified managed files |
| `dotfiles update [--packages]` | Pull with autostash, then link files |
| `dotfiles install` | Run the repository's `install.sh` when present |
| `dotfiles doctor` | Check for broken, stale, or diverged files |

## Environment variables

| Variable | Meaning |
| --- | --- |
| `DOTFILES_REPO` | Repository root (default: `~/dotfiles`) |
| `DOTFILES_SET` | Set folder to use (default: the active set) |
| `XDG_STATE_HOME` | Location of `dotfiles/active-set` (default: `~/.local/state`) |

## Safety

Real files that differ from the set are kept unless `--force` is used; replaced
files are moved to `~/.config-backups/<timestamp>/`. The active set cannot be
removed, and removed sets are archived as tarballs before deletion. Use
`dotfiles backup` and `dotfiles doctor` before major changes.

## Repository files

| File | Exact use |
| --- | --- |
| `manage.sh` | The executable command line tool. Defines every `dotfiles` subcommand: set listing/switching, status, linking, clone/get, adopt/add, diff, backup, update, install delegation, removal, and health checks. Installed as `~/.local/bin/dotfiles`. |
| `README.md` | This document. Explains the concepts, installation, every command, environment variables, safety rules, and the purpose of each repository file. |
| `.gitignore` | Prevents generated theme output and local runtime state from being committed when the manager is used from this checkout. |
| `LICENSE` | The MIT license terms covering this repository. |

## License

See [LICENSE](LICENSE).
