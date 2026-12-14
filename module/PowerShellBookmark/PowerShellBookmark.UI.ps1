# PowerShellBookmark - optional terminal UI (Show-BookmarkUI / bmui).
#
# A retro, Turbo-Vision-style console UI (menu bar, table, live detail pane,
# status bar) for the bookmark cmdlets, built on Terminal.Gui.
#
# OPTIONAL DEPENDENCY: this file only DEFINES functions at import time - it never
# loads Terminal.Gui. The Microsoft.PowerShell.ConsoleGuiTools module (which ships
# Terminal.Gui + NStack) is loaded lazily the first time Show-BookmarkUI runs, so
# users who only want the cmdlets carry no extra dependency.

# ---- module-scoped pure helpers (no Terminal.Gui needed; unit-tested) ----

function fmtDate ($v) {
  if ($v) { try { ([datetime]$v).ToString('yyyy-MM-dd HH:mm') } catch { [string]$v } } else { 'never' }
}

# Defensive property read: tolerate bookmarks written by an older schema.
function bmProp ($obj, [string]$name, $default = '') {
  if ($null -ne $obj -and $obj.PSObject.Properties[$name]) { $obj.$name } else { $default }
}

function splitTagString ([string]$s) { @($s -split '[,\s]+' | Where-Object { $_ }) }

function buildBookmarkTable ($rows) {
  $dt = New-Object System.Data.DataTable
  foreach ($c in 'Name', 'Command', 'Tags', 'Uses', 'Last used') { [void]$dt.Columns.Add($c) }
  foreach ($b in $rows) {
    [void]$dt.Rows.Add(
      [string](bmProp $b 'name'),
      [string](bmProp $b 'command'),
      (@(bmProp $b 'tags' @()) -join ', '),
      [string][int](bmProp $b 'useCount' 0),
      (fmtDate (bmProp $b 'lastUsed' $null)))
  }
  , $dt
}

function Show-BookmarkUI {
  <#
  .SYNOPSIS
    Open a retro, Turbo-Vision-style terminal UI for your bookmarks - menu bar,
    table, live detail pane, and function-key shortcuts - without leaving the console.

  .DESCRIPTION
    A console cockpit for the PowerShellBookmark cmdlets. Add, edit, rename, remove,
    copy, view details, and run bookmarks from a classic text-mode window. Choosing
    Run closes the UI and executes the bookmark in your current session (so
    {{placeholders}} prompt normally and usage stats are updated).

    Requires the Microsoft.PowerShell.ConsoleGuiTools module (ships Terminal.Gui).
    It is loaded on demand; if it is missing you are told how to install it.

  .PARAMETER SelfTest
    Headless check of the module cmdlets, the data helpers, and every Terminal.Gui
    type/constructor the UI uses - WITHOUT starting the full-screen app. Writes
    PASS/FAIL and returns $true when everything passes.

  .EXAMPLE
    Show-BookmarkUI
  .EXAMPLE
    bmui
  .EXAMPLE
    Show-BookmarkUI -SelfTest

  .LINK
    https://github.com/gvijaikumar9/PowerShellBookmark
  #>
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
    Justification = 'Console tool: self-test results and the executed-command echo are user-facing console output.')]
  [CmdletBinding()]
  param([switch]$SelfTest)

  Set-StrictMode -Version 3.0
  $ErrorActionPreference = 'Stop'

  # --- lazy-load Terminal.Gui (the optional dependency) ---
  function ensureTerminalGui {
    if ('Terminal.Gui.Application' -as [type]) { return }
    $cgt = Get-Module -ListAvailable Microsoft.PowerShell.ConsoleGuiTools |
           Sort-Object Version -Descending | Select-Object -First 1
    if (-not $cgt) {
      throw "The bookmark UI needs Microsoft.PowerShell.ConsoleGuiTools. Install it with:`n  Install-Module Microsoft.PowerShell.ConsoleGuiTools -Scope CurrentUser"
    }
    $nstack = Join-Path $cgt.ModuleBase 'NStack.dll'
    $gui    = Join-Path $cgt.ModuleBase 'Terminal.Gui.dll'
    if (-not (Test-Path $gui)) { throw "Terminal.Gui.dll not found under $($cgt.ModuleBase)." }
    try {
      if (Test-Path $nstack) { Add-Type -Path $nstack }
      Add-Type -Path $gui
    } catch {
      throw "Failed to load Terminal.Gui from $($cgt.ModuleBase): $($_.Exception.Message)"
    }
    if (-not ('Terminal.Gui.TableView' -as [type])) {
      throw "This Terminal.Gui build lacks TableView. Update:  Update-Module Microsoft.PowerShell.ConsoleGuiTools"
    }
  }

  # Terminal.Gui.Key defines BOTH 'A'..'Z' and 'a'..'z', so PowerShell's
  # case-insensitive member lookup of e.g. [Terminal.Gui.Key]::Q throws a CLS error.
  # Resolve every Key value by reflection (case-sensitive GetField) to sidestep that.
  function guiKey ([string]$name) {
    $f = ([Terminal.Gui.Key]).GetField($name)
    if (-not $f) { throw "Unknown Terminal.Gui.Key '$name'." }
    [Terminal.Gui.Key][int]($f.GetRawConstantValue())
  }
  function ctrlKey ([string]$letter) {
    [Terminal.Gui.Key]([int](guiKey $letter) -bor [int](guiKey 'CtrlMask'))
  }

  # ---------------- SELF-TEST ----------------
  if ($SelfTest) {
    $fail = 0
    $checks = [ordered]@{
      'module cmdlets present' = {
        foreach ($c in 'Get-Bookmark', 'Save-Bookmark', 'Set-Bookmark', 'Rename-Bookmark', 'Remove-Bookmark', 'Invoke-Bookmark') {
          if (-not (Get-Command $c -ErrorAction Ignore)) { throw "missing $c" }
        }
      }
      'build data table' = {
        $rows = @(Get-Bookmark); $dt = buildBookmarkTable $rows
        if ($dt.Columns.Count -ne 5) { throw "expected 5 columns, got $($dt.Columns.Count)" }
        if ($dt.Rows.Count -ne @($rows).Count) { throw 'row count mismatch' }
      }
      'placeholder round-trip (module helpers)' = {
        $c = 'git commit -m "{{msg}}" && git push {{remote}}'
        if (@(placeholders $c).Count -ne 2) { throw 'expected 2 placeholders' }
        $out = expandPlaceholders $c @{ msg = 'hi'; remote = 'origin' }
        if ($out -ne 'git commit -m "hi" && git push origin') { throw "got: $out" }
      }
      'tag split' = { if (@(splitTagString 'git, daily  ops').Count -ne 3) { throw 'expected 3 tags' } }
      'defensive prop read' = {
        $o = [pscustomobject]@{ name = 'x' }
        if ((bmProp $o 'missing' 'd') -ne 'd') { throw 'default not returned' }
        if ((bmProp $o 'name') -ne 'x') { throw 'value not returned' }
      }
      'Terminal.Gui loads' = { ensureTerminalGui }
      'MenuItem + MenuBar + StatusItem' = {
        $mi = [Terminal.Gui.MenuItem]::new('_X', '', [Action]{}, $null, $null, ([Terminal.Gui.Key]0))
        $bi = [Terminal.Gui.MenuBarItem]::new('_File', [Terminal.Gui.MenuItem[]]@($mi), $null)
        $null = [Terminal.Gui.MenuBar]::new([Terminal.Gui.MenuBarItem[]]@($bi))
        $null = [Terminal.Gui.StatusItem]::new((guiKey 'F2'), '~F2~ Add', [Action]{}, $null)
      }
      'Ctrl+Q key resolves' = { if ([int](ctrlKey 'Q') -le 0) { throw 'bad Ctrl+Q value' } }
      'detail pane types' = {
        foreach ($p in 'ReadOnly', 'WordWrap', 'Text') { if (-not ([type]'Terminal.Gui.TextView').GetProperty($p)) { throw "TextView.$p missing" } }
        $null = [Terminal.Gui.FrameView]::new(' Details ', $null)
        if (-not [type]'Terminal.Gui.TableView+SelectedCellChangedEventArgs') { throw 'event args type missing' }
      }
    }
    Write-Host 'Show-BookmarkUI - self test' -ForegroundColor Cyan
    foreach ($name in $checks.Keys) {
      try { & $checks[$name]; Write-Host ("  [PASS] {0}" -f $name) -ForegroundColor Green }
      catch { $fail++; Write-Host ("  [FAIL] {0} -> {1}" -f $name, $_.Exception.Message) -ForegroundColor Red }
    }
    Write-Host ("Result: {0}" -f $(if ($fail) { "$fail FAILED" } else { 'ALL PASS' })) -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
    return ($fail -eq 0)
  }

  ensureTerminalGui

  # ---------------- UI state ----------------
  $script:uiTable      = $null
  $script:uiDetail     = $null
  $script:uiRows       = @()
  $script:uiDlgOk      = $false
  $script:uiRunning    = $false
  $script:uiPendingName = $null

  # ---------------- safety net + dialogs ----------------
  function safe ([scriptblock]$action) {
    try { & $action }
    catch {
      try { showErr 'Something went wrong' $_.Exception.Message }
      catch { Write-Verbose "suppressed secondary UI error: $($_.Exception.Message)" }
    }
  }
  function clampW ([int]$w) { $d = [Terminal.Gui.Application]::Driver; if ($null -ne $d) { [Math]::Min($w, [Math]::Max(30, $d.Cols - 4)) } else { $w } }
  function clampH ([int]$h) { $d = [Terminal.Gui.Application]::Driver; if ($null -ne $d) { [Math]::Min($h, [Math]::Max(6, $d.Rows - 4)) } else { $h } }

  function showMsg ($title, $msg) {
    $text  = [string]$msg
    $lines = $text -split "`r?`n"
    $maxw  = 0; foreach ($l in $lines) { if ($l.Length -gt $maxw) { $maxw = $l.Length } }
    $w = clampW ([Math]::Max(44, [Math]::Min(100, $maxw + 8)))
    $h = clampH ([Math]::Max(8,  [Math]::Min(26, @($lines).Count + 6)))
    $ok  = [Terminal.Gui.Button]::new('OK', $true)
    $dlg = [Terminal.Gui.Dialog]::new([string]$title, $w, $h, [Terminal.Gui.Button[]]@($ok))
    $tv = [Terminal.Gui.TextView]::new()
    $tv.X = 0; $tv.Y = 0; $tv.Width = [Terminal.Gui.Dim]::Fill(); $tv.Height = [Terminal.Gui.Dim]::Fill(1)
    $tv.ReadOnly = $true; $tv.WordWrap = $true; $tv.Text = [NStack.ustring]::Make($text)
    $dlg.Add($tv)
    $ok.add_Clicked([Action]{ [Terminal.Gui.Application]::RequestStop() }); $ok.SetFocus()
    [void][Terminal.Gui.Application]::Run($dlg)
  }
  function showErr ($title, $msg) { showMsg ("Error - {0}" -f $title) $msg }

  function showFields ([string]$title, $fields) {
    $count  = @($fields.Keys).Count
    $ok     = [Terminal.Gui.Button]::new('OK', $true)
    $cancel = [Terminal.Gui.Button]::new('Cancel', $false)
    $w = clampW 72; $h = clampH (6 + (2 * $count))
    $dlg = [Terminal.Gui.Dialog]::new($title, $w, $h, [Terminal.Gui.Button[]]@($ok, $cancel))
    $tfs = [ordered]@{}; $y = 0
    foreach ($k in $fields.Keys) {
      $lbl = [Terminal.Gui.Label]::new(("{0}:" -f $k), $true); $lbl.X = 1; $lbl.Y = $y
      $tf  = [Terminal.Gui.TextField]::new([string]$fields[$k]); $tf.X = 16; $tf.Y = $y; $tf.Width = [Terminal.Gui.Dim]::Fill(2)
      $dlg.Add($lbl, $tf); $tfs[$k] = $tf; $y += 2
    }
    $script:uiDlgOk = $false
    $ok.add_Clicked([Action]     { $script:uiDlgOk = $true;  [Terminal.Gui.Application]::RequestStop() })
    $cancel.add_Clicked([Action] { $script:uiDlgOk = $false; [Terminal.Gui.Application]::RequestStop() })
    $first = @($fields.Keys)[0]; if ($first) { $tfs[$first].SetFocus() }
    [void][Terminal.Gui.Application]::Run($dlg)
    if (-not $script:uiDlgOk) { return $null }
    $out = [ordered]@{}; foreach ($k in $fields.Keys) { $out[$k] = $tfs[$k].Text.ToString() }
    $out
  }

  # ---------------- selection + views ----------------
  function selectedBookmark {
    $i = $script:uiTable.SelectedRow
    if (@($script:uiRows).Count -gt 0 -and $i -ge 0 -and $i -lt @($script:uiRows).Count) { return $script:uiRows[$i] }
    $null
  }
  function requireSelection {
    $b = selectedBookmark
    if (-not $b) { showMsg 'No selection' 'Select a bookmark first (use the arrow keys).'; return $null }
    $b
  }
  function updateDetail {
    if (-not $script:uiDetail) { return }
    $b = selectedBookmark
    if (-not $b) {
      $txt = if (@($script:uiRows).Count -eq 0) { 'No bookmarks yet. Press F2 to add one.' } else { 'No bookmark selected.' }
    } else {
      $txt = @"
Command       {0}

Tags          {1}
Description   {2}

Uses {3}     Created {4}     Last used {5}
"@ -f [string](bmProp $b 'command'),
        (@(bmProp $b 'tags' @()) -join ', '),
        $(if (bmProp $b 'description') { [string](bmProp $b 'description') } else { '(none)' }),
        [int](bmProp $b 'useCount' 0),
        (fmtDate (bmProp $b 'created' $null)),
        (fmtDate (bmProp $b 'lastUsed' $null))
    }
    $script:uiDetail.Text = [NStack.ustring]::Make([string]$txt)
    $script:uiDetail.SetNeedsDisplay()
  }
  function refreshView {
    try { $script:uiRows = @(Get-Bookmark) }
    catch { $script:uiRows = @(); if ($script:uiRunning) { showErr 'Store' "Could not read bookmarks: $($_.Exception.Message)" } }
    $script:uiTable.Table = buildBookmarkTable $script:uiRows
    $n = @($script:uiRows).Count
    if ($script:uiTable.SelectedRow -ge $n) { $script:uiTable.SelectedRow = [Math]::Max(0, $n - 1) }
    $script:uiTable.SetNeedsDisplay()
    updateDetail
  }

  # ---------------- action handlers ----------------
  function onAdd {
    $r = showFields 'Add bookmark' ([ordered]@{ Name = ''; Command = ''; Tags = ''; Description = '' })
    if (-not $r) { return }
    if ([string]::IsNullOrWhiteSpace($r.Name) -or [string]::IsNullOrWhiteSpace($r.Command)) { showErr 'Add' 'Name and Command are both required.'; return }
    Save-Bookmark -Name $r.Name -Command $r.Command -Tag (splitTagString $r.Tags) -Description $r.Description -Force -Confirm:$false *> $null
    refreshView
  }
  function onEdit {
    $b = requireSelection; if (-not $b) { return }
    $r = showFields ("Edit  [{0}]" -f $b.name) ([ordered]@{ Command = [string](bmProp $b 'command'); Tags = (@(bmProp $b 'tags' @()) -join ', '); Description = [string](bmProp $b 'description') })
    if (-not $r) { return }
    if ([string]::IsNullOrWhiteSpace($r.Command)) { showErr 'Edit' 'Command cannot be empty.'; return }
    Set-Bookmark -Name $b.name -Command $r.Command -Tag (splitTagString $r.Tags) -Description $r.Description -Confirm:$false *> $null
    refreshView
  }
  function onRename {
    $b = requireSelection; if (-not $b) { return }
    $r = showFields ("Rename  [{0}]" -f $b.name) ([ordered]@{ 'New name' = $b.name })
    if (-not $r) { return }
    $new = $r.'New name'
    if ([string]::IsNullOrWhiteSpace($new)) { showErr 'Rename' 'New name cannot be empty.'; return }
    if ($new -eq $b.name) { return }
    Rename-Bookmark -Name $b.name -NewName $new -Force -Confirm:$false *> $null
    refreshView
  }
  function onRemove {
    $b = requireSelection; if (-not $b) { return }
    if ([Terminal.Gui.MessageBox]::Query('Remove bookmark', ("Delete '{0}'?" -f $b.name), 'Yes', 'No') -ne 0) { return }
    Remove-Bookmark -Name $b.name -Confirm:$false *> $null
    refreshView
  }
  function onCopy {
    $b = requireSelection; if (-not $b) { return }
    $cmd = [string](bmProp $b 'command')
    $ph = @(placeholders $cmd)
    if ($ph) {
      $f = [ordered]@{}; foreach ($p in $ph) { $f[$p] = '' }
      $r = showFields ("Fill placeholders  [{0}]" -f $b.name) $f
      if (-not $r) { return }
      $vals = @{}; foreach ($p in $ph) { $vals[$p] = $r[$p] }
      $cmd = expandPlaceholders $cmd $vals
    }
    if (Get-Command Set-Clipboard -ErrorAction Ignore) {
      try { Set-Clipboard -Value $cmd; showMsg 'Copied' ("Copied to clipboard:`n`n{0}" -f $cmd) }
      catch { showMsg 'Copy' ("Clipboard unavailable here. Command:`n`n{0}" -f $cmd) }
    } else { showMsg 'Copy' ("No clipboard provider here. Command:`n`n{0}" -f $cmd) }
  }
  function onDetails {
    $b = requireSelection; if (-not $b) { return }
    $msg = @"
Name          {0}

Command       {1}

Tags          {2}
Description   {3}

Uses          {4}
Created       {5}
Last used     {6}
"@ -f [string](bmProp $b 'name'),
      [string](bmProp $b 'command'),
      (@(bmProp $b 'tags' @()) -join ', '),
      $(if (bmProp $b 'description') { [string](bmProp $b 'description') } else { '(none)' }),
      [int](bmProp $b 'useCount' 0),
      (fmtDate (bmProp $b 'created' $null)),
      (fmtDate (bmProp $b 'lastUsed' $null))
    showMsg ("Bookmark  -  {0}" -f $b.name) $msg
  }
  function onRun {
    $b = selectedBookmark; if (-not $b) { return }
    $script:uiPendingName = $b.name
    [Terminal.Gui.Application]::RequestStop()
  }
  function onStorePath { showMsg 'Bookmark store' (Get-BookmarkStorePath) }
  function onKeys {
    showMsg 'Keyboard' @"
F2       Add bookmark
F3       Edit selected
F4       Rename selected
F5       Refresh
F6       Copy command to clipboard
F7       View details of selected
F8       Remove selected
Enter    Run selected (closes UI, runs in your shell)
F9       Open menu
Ctrl+Q   Quit
"@
  }
  function onAbout {
    showMsg 'About' @"
PowerShell Bookmark  -  terminal UI

A retro cockpit for the PowerShellBookmark module, built on
Terminal.Gui. Part of a reusable "module cockpit" pattern:
a classic text-mode window driving a module's cmdlets.

fivenumber.com
"@
  }
  function menuItem ($title, $help, $action) {
    [Terminal.Gui.MenuItem]::new($title, $help, [Action]$action, $null, $null, ([Terminal.Gui.Key]0))
  }

  # ---------------- build + run ----------------
  try { [Terminal.Gui.Application]::Init() }
  catch { throw "The bookmark UI needs an interactive console; it cannot run in a redirected or non-interactive host. ($($_.Exception.Message))" }

  try {
    $top = [Terminal.Gui.Application]::Top

    $fileMenu = [Terminal.Gui.MenuBarItem]::new('_File', [Terminal.Gui.MenuItem[]]@(
        (menuItem '_Store location...' '' { safe { onStorePath } }),
        $null,
        (menuItem '_Quit' '' { $script:uiPendingName = $null; [Terminal.Gui.Application]::RequestStop() })
      ), $null)
    $bmMenu = [Terminal.Gui.MenuBarItem]::new('_Bookmark', [Terminal.Gui.MenuItem[]]@(
        (menuItem '_Add...'                 'F2'    { safe { onAdd } }),
        (menuItem '_Edit...'                'F3'    { safe { onEdit } }),
        (menuItem '_Rename...'              'F4'    { safe { onRename } }),
        (menuItem 'Re_move'                 'F8'    { safe { onRemove } }),
        $null,
        (menuItem 'R_un (exit and execute)' 'Enter' { safe { onRun } }),
        (menuItem '_Copy command'           'F6'    { safe { onCopy } }),
        (menuItem 'View _details...'        'F7'    { safe { onDetails } })
      ), $null)
    $viewMenu = [Terminal.Gui.MenuBarItem]::new('_View', [Terminal.Gui.MenuItem[]]@(
        (menuItem '_Refresh' 'F5' { safe { refreshView } })
      ), $null)
    $helpMenu = [Terminal.Gui.MenuBarItem]::new('_Help', [Terminal.Gui.MenuItem[]]@(
        (menuItem '_Keys'  '' { safe { onKeys } }),
        (menuItem '_About' '' { safe { onAbout } })
      ), $null)
    $menu = [Terminal.Gui.MenuBar]::new([Terminal.Gui.MenuBarItem[]]@($fileMenu, $bmMenu, $viewMenu, $helpMenu))

    $win = [Terminal.Gui.Window]::new(' PowerShell Bookmark ')
    $win.X = 0; $win.Y = 1; $win.Width = [Terminal.Gui.Dim]::Fill(); $win.Height = [Terminal.Gui.Dim]::Fill(1)

    $detailH = 8
    $script:uiTable = [Terminal.Gui.TableView]::new()
    $script:uiTable.X = 0; $script:uiTable.Y = 0
    $script:uiTable.Width = [Terminal.Gui.Dim]::Fill(); $script:uiTable.Height = [Terminal.Gui.Dim]::Fill($detailH)
    $script:uiTable.FullRowSelect = $true
    $script:uiTable.Style.AlwaysShowHeaders = $true
    $script:uiTable.add_CellActivated([Action[Terminal.Gui.TableView+CellActivatedEventArgs]] { safe { onRun } })
    $script:uiTable.add_SelectedCellChanged([Action[Terminal.Gui.TableView+SelectedCellChangedEventArgs]] { safe { updateDetail } })
    $win.Add($script:uiTable)

    $detail = [Terminal.Gui.FrameView]::new(' Details ', $null)
    $detail.X = 0; $detail.Y = [Terminal.Gui.Pos]::Bottom($script:uiTable)
    $detail.Width = [Terminal.Gui.Dim]::Fill(); $detail.Height = [Terminal.Gui.Dim]::Fill()
    $script:uiDetail = [Terminal.Gui.TextView]::new()
    $script:uiDetail.X = 0; $script:uiDetail.Y = 0; $script:uiDetail.Width = [Terminal.Gui.Dim]::Fill(); $script:uiDetail.Height = [Terminal.Gui.Dim]::Fill()
    $script:uiDetail.ReadOnly = $true; $script:uiDetail.WordWrap = $true
    $detail.Add($script:uiDetail)
    $win.Add($detail)

    $status = [Terminal.Gui.StatusBar]::new([Terminal.Gui.StatusItem[]]@(
        [Terminal.Gui.StatusItem]::new((guiKey 'F2'), '~F2~ Add',     [Action]{ safe { onAdd } },       $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F3'), '~F3~ Edit',    [Action]{ safe { onEdit } },      $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F4'), '~F4~ Rename',  [Action]{ safe { onRename } },    $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F6'), '~F6~ Copy',    [Action]{ safe { onCopy } },      $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F7'), '~F7~ Details', [Action]{ safe { onDetails } },   $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F8'), '~F8~ Remove',  [Action]{ safe { onRemove } },    $null),
        [Terminal.Gui.StatusItem]::new((guiKey 'F5'), '~F5~ Refresh', [Action]{ safe { refreshView } }, $null),
        [Terminal.Gui.StatusItem]::new((ctrlKey 'Q'), '~^Q~ Quit',    [Action]{ $script:uiPendingName = $null; [Terminal.Gui.Application]::RequestStop() }, $null)
      ))

    refreshView
    $top.Add($menu, $win, $status)
    $script:uiRunning = $true
    [Terminal.Gui.Application]::Run()
  }
  finally {
    $script:uiRunning = $false
    try { [Terminal.Gui.Application]::Shutdown() } catch { Write-Verbose "Shutdown: $($_.Exception.Message)" }
  }

  if ($script:uiPendingName) {
    try { Invoke-Bookmark -Name $script:uiPendingName }
    catch { Write-Warning "Could not run '$($script:uiPendingName)': $($_.Exception.Message)" }
  }
}

Set-Alias -Name bmui -Value Show-BookmarkUI
