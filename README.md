# PowerShellBookmark

Save, recall, and run your favourite command-line commands. Bookmark any command — or the one you just ran — recall it by name or from a picker, fill in `{{placeholders}}`, and promote things from your shell history into a curated favourites list.

PowerShell gives you *history* (Ctrl+R) and *profile functions*, but nothing in between: no named, curated, quick-recall list of the commands you actually reuse. This fills that gap.

## Install

```powershell
Install-Module PowerShellBookmark -Scope CurrentUser
```

Then, to turn on the keyboard shortcuts, add this to your `$PROFILE`:

```powershell
Import-Module PowerShellBookmark
Enable-BookmarkKeys      # Ctrl+B = picker, Alt+S = save the current line
```

## Saving

```powershell
# explicit
Save-Bookmark deploy 'gulp bundle --ship; gulp package-solution --ship' -Tag spfx

# bookmark the command you just ran (no retyping)
git push origin main
Save-Bookmark -Last -Name push -Tag git

# pick one from your recent history to bookmark
Save-Bookmark -FromHistory
```

While typing a command, press **Alt+S** to save the current line as a bookmark.

Aliases: `bms` = `Save-Bookmark`, `bml` = `Get-Bookmark`, `bm` = `Invoke-Bookmark`.

## Recalling and running

```powershell
bm push            # run the "push" bookmark (shows the command first)
bm                 # no name -> open the picker
bml                # list all (sorted by frecency: most used + most recent first)
bml -Tag git       # list one tag
bm push -Print     # just return the command, don't run it
```

Press **Ctrl+B** to open the picker and **insert** the chosen command onto your prompt, ready to review and edit before you press Enter.

### Placeholders

Use `{{name}}` for values to fill at run time (double braces so they don't clash with PowerShell's own `{ }`):

```powershell
Save-Bookmark checkout 'git checkout {{branch}}' -Tag git
bm checkout        # prompts:  branch: feature-x   ->   git checkout feature-x
```

## Where bookmarks live

A single JSON file, so it is easy to read, edit, and sync (drop it in OneDrive or a dotfiles repo):

- default: `%APPDATA%\PowerShellBookmark\bookmarks.json`
- override with the `POWERSHELLBOOKMARK_PATH` environment variable

## The picker

`Invoke-Bookmark` and Ctrl+B use the best interactive list available: `Out-ConsoleGridView` (from `Microsoft.PowerShell.ConsoleGuiTools`) if installed, else `fzf` if on your PATH, else a plain numbered menu — so it works everywhere with no hard dependency.

## Commands

| Command | Alias | Does |
|---|---|---|
| `Save-Bookmark` | `bms` | Save a command (`-Last`, `-FromHistory`, `-Tag`, `-Force`) |
| `Get-Bookmark` | `bml` | List / search (`-Tag`), sorted by frecency |
| `Invoke-Bookmark` | `bm` | Run or pick a bookmark; fills `{{placeholders}}`; `-Print` to only return it |
| `Remove-Bookmark` | | Delete a bookmark |
| `Enable-BookmarkKeys` | | Wire the Ctrl+B / Alt+S PSReadLine keys |

## Tests

```powershell
Invoke-Pester -Path .\Tests
```

## Roadmap

- Export favourites as `doskey` macros for Command Prompt users
- Per-directory / per-repo bookmark scopes
- Optional inline preview of what a `{{placeholder}}` expands to

## License

MIT — see [LICENSE](LICENSE). Free and open source.
