# PowerShellBookmark

[![CI](https://github.com/gvijaikumar9/PowerShellBookmark/actions/workflows/ci.yml/badge.svg)](https://github.com/gvijaikumar9/PowerShellBookmark/actions/workflows/ci.yml)

Save, recall, and run your favourite command-line commands. Bookmark any command — or the one you just ran — recall it by name or from a picker, fill in `{{placeholders}}`, and promote things from your shell history into a curated favourites list.

PowerShell gives you *history* (Ctrl+R) and *profile functions*, but nothing in between: no named, curated, quick-recall list of the commands you actually reuse. This fills that gap.

![The bookmark picker — press Ctrl+B](assets/picker.png)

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
Save-Bookmark -FromHistory                  # this window's history
Save-Bookmark -FromHistory -AllSessions     # history from ALL past windows (survives restarts)
Save-Bookmark -FromHistory -Count 100       # show more candidates (default 50)
```

While typing a command, press **Alt+S** to save the current line as a bookmark.

Aliases: `bms` = `Save-Bookmark`, `bml` = `Get-Bookmark`, `bm` = `Invoke-Bookmark`.

## Recalling and running

```powershell
bm push            # run the "push" bookmark (shows the command first)
bm <Tab>           # Tab-completes your saved bookmark names
bm                 # no name -> open the picker
bml                # list all (sorted by frecency: most used + most recent first)
bml -Tag git       # list one tag
bml -Search docker # search inside the command text (and names/tags)
bm push -Print     # just return the command, don't run it
bm push -Copy      # copy the command to the clipboard instead of running it
```

**Tab completion** works on `bm`, `Invoke-Bookmark`, `Set-Bookmark`, `Rename-Bookmark`, and `Remove-Bookmark` — press Tab to cycle your saved names.

![Get-Bookmark table](assets/list.png)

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

### Bulk editing

Because it is just JSON, you can open it and change many bookmarks at once — rename, re-tag, reorder, or delete in bulk. Changes take effect on your next command (no reload):

```powershell
Show-BookmarkStore                 # opens bookmarks.json in your editor
Show-BookmarkStore -Editor notepad
Test-BookmarkStore                 # after editing, confirm the JSON still parses
Get-BookmarkStorePath              # print the path, e.g.  code (Get-BookmarkStorePath)
```

## The picker

`Invoke-Bookmark` and Ctrl+B use the best interactive list available: `Out-ConsoleGridView` (from `Microsoft.PowerShell.ConsoleGuiTools`) if installed, else `fzf` if on your PATH, else a plain numbered menu — so it works everywhere with no hard dependency.

## Terminal UI (optional)

For a full-screen, keyboard-driven view, `Show-BookmarkUI` (alias `bmui`) opens a retro, Turbo-Vision-style cockpit — a menu bar, a bookmarks table, a live detail pane, and function-key shortcuts — without leaving the console.

```powershell
Show-BookmarkUI     # or: bmui
```

![The Show-BookmarkUI terminal UI](assets/ui.png)

- **F2** Add · **F3** Edit · **F4** Rename · **F6** Copy · **F7** Details · **F8** Remove · **F5** Refresh · **F9** Menu · **Ctrl+Q** Quit
- **Arrow keys** move the selection; the detail pane below follows, showing the full command, tags, description, and usage stats.
- **Enter** runs the selected bookmark: it closes the UI and executes in your current session, so `{{placeholders}}` prompt normally and usage stats update.

It is built on **Terminal.Gui**, which ships with `Microsoft.PowerShell.ConsoleGuiTools`. That module is an **optional dependency**, loaded only when the UI runs — the core cmdlets stay dependency-free. If it is missing, `Show-BookmarkUI` tells you how to install it:

```powershell
Install-Module Microsoft.PowerShell.ConsoleGuiTools -Scope CurrentUser
```

## Editing bookmarks

```powershell
Set-Bookmark push -Command 'git push origin HEAD'   # change the command, keep the stats
Set-Bookmark push -Tag git,daily                    # change the tags
Rename-Bookmark push push-main                      # rename, keep command/tags/usage
Remove-Bookmark push                                # delete
```

## Persistence — everything survives a restart

- **Bookmarks are permanent.** They live in a JSON file, so they persist when you close the window or restart the machine — nothing to configure.
- **Safe across windows.** Saves are serialised with a named mutex, so two PowerShell windows writing at the same time can't clobber the file.
- **History across restarts.** `Save-Bookmark -FromHistory -AllSessions` reads PowerShell's own **persistent** history (`(Get-PSReadLineOption).HistorySavePath`), which already survives restarts. To keep a larger history, raise the cap in your `$PROFILE`:
  ```powershell
  Set-PSReadLineOption -MaximumHistoryCount 50000
  ```

## Commands

| Command | Alias | Does |
|---|---|---|
| `Save-Bookmark` | `bms` | Save a command (`-Last`, `-FromHistory` `-AllSessions` `-Count`, `-Tag`, `-Force`) |
| `Get-Bookmark` | `bml` | List / search (`-Tag`), sorted by frecency, tidy table |
| `Set-Bookmark` | | Edit an existing bookmark's command / tags / description (keeps stats) |
| `Rename-Bookmark` | | Rename a bookmark (keeps command / tags / usage) |
| `Invoke-Bookmark` | `bm` | Run or pick a bookmark; fills `{{placeholders}}`; `-Print` to only return it |
| `Remove-Bookmark` | | Delete a bookmark |
| `Show-BookmarkStore` | | Open the JSON in an editor for bulk edits |
| `Get-BookmarkStorePath` | | Print the JSON file path |
| `Test-BookmarkStore` | | Validate the JSON after a bulk edit |
| `Enable-BookmarkKeys` | | Wire the Ctrl+B / Alt+S PSReadLine keys |
| `Show-BookmarkUI` | `bmui` | Open the full-screen terminal UI (needs `Microsoft.PowerShell.ConsoleGuiTools`) |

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
