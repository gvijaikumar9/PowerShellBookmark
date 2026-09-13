# PowerShellBookmark - save, recall, and run your favourite commands.
# Bookmarks are stored as JSON so they are editable, portable, and syncable.
$ErrorActionPreference = 'Stop'

# ---------------- store (private helpers, non-dashed to stay out of the cmdlet namespace) ----------------

function storePath {
  if ($env:POWERSHELLBOOKMARK_PATH) { return $env:POWERSHELLBOOKMARK_PATH }
  Join-Path (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'PowerShellBookmark') 'bookmarks.json'
}

function readStore {
  $path = storePath
  if (-not (Test-Path $path)) { return @() }
  try {
    $raw = Get-Content -Raw -Path $path
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    @($raw | ConvertFrom-Json)
  } catch {
    Write-Warning "Could not read bookmark store '$path': $($_.Exception.Message)"
    @()
  }
}

function writeStore {
  param([Parameter(Mandatory)]$Bookmarks)
  $path = storePath
  $dir = Split-Path -Parent $path
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  , @($Bookmarks) | ConvertTo-Json -Depth 6 | Set-Content -Path $path -Encoding UTF8
}

function makeBookmark {
  param($Name, $Command, $Tag, $Description)
  [pscustomobject]@{
    name        = $Name
    command     = $Command
    tags        = @($Tag)
    description  = $Description
    created     = (Get-Date).ToString('o')
    lastUsed    = $null
    useCount    = 0
  }
}

function frecencySort {
  param($Bookmarks)
  @($Bookmarks) | Sort-Object `
    @{ Expression = { [int]$_.useCount }; Descending = $true }, `
    @{ Expression = { if ($_.lastUsed) { [datetime]$_.lastUsed } else { [datetime]::MinValue } }; Descending = $true }, `
    name
}

# Placeholders use a DOUBLE-brace syntax {{name}} so they don't clash with PowerShell's own { } (script blocks, hashtables).
function placeholders {
  param([string]$Command)
  [regex]::Matches($Command, '\{\{\s*([^}]+?)\s*\}\}') | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -Unique
}

function expandPlaceholders {
  param([string]$Command, [hashtable]$Values)
  $out = $Command
  foreach ($k in $Values.Keys) {
    $out = [regex]::Replace($out, '\{\{\s*' + [regex]::Escape($k) + '\s*\}\}', [string]$Values[$k])
  }
  $out
}

# Interactive picker: Out-ConsoleGridView -> fzf -> numbered menu, whichever is available.
function pickBookmark {
  param($Bookmarks)
  $items = @($Bookmarks)
  if (-not $items) { return $null }
  if (Get-Command Out-ConsoleGridView -ErrorAction Ignore) {
    $chosen = $items |
      Select-Object name, command, @{ n = 'tags'; e = { $_.tags -join ',' } }, useCount |
      Out-ConsoleGridView -Title 'Bookmarks' -OutputMode Single
    if ($chosen) { return $items | Where-Object name -eq $chosen.name | Select-Object -First 1 }
    return $null
  }
  if (Get-Command fzf -ErrorAction Ignore) {
    $line = $items | ForEach-Object { '{0}`t{1}' -f $_.name, $_.command } | fzf --with-nth=1,2 --delimiter="`t"
    if ($line) { $n = ($line -split "`t")[0]; return $items | Where-Object name -eq $n | Select-Object -First 1 }
    return $null
  }
  # fallback: numbered menu
  for ($i = 0; $i -lt $items.Count; $i++) {
    Write-Host ('[{0}] {1,-18} {2}' -f ($i + 1), $items[$i].name, $items[$i].command)
  }
  $sel = Read-Host 'Select a number (Enter to cancel)'
  $n = 0
  if ([int]::TryParse($sel, [ref]$n) -and $n -ge 1 -and $n -le $items.Count) { return $items[$n - 1] }
  $null
}

# ---------------- public cmdlets ----------------

function Save-Bookmark {
  <#
  .SYNOPSIS Save a command as a named bookmark (favourite).
  .EXAMPLE Save-Bookmark push 'git push origin main' -Tag git
  .EXAMPLE git push origin main   # then:
           Save-Bookmark -Last -Name push
  #>
  [CmdletBinding(SupportsShouldProcess)]
  param(
    [Parameter(Position = 0)][string]$Name,
    [Parameter(Position = 1)][string]$Command,
    [string[]]$Tag,
    [string]$Description,
    [switch]$Last,
    [switch]$FromHistory,
    [switch]$Force
  )
  if ($Last) {
    $Command = (Get-History | Select-Object -Last 1).CommandLine
    if (-not $Command) { throw 'No previous command in history to bookmark.' }
  }
  elseif ($FromHistory) {
    $recent = Get-History | Select-Object -ExpandProperty CommandLine -Unique
    if (-not $recent) { throw 'No command history available.' }
    for ($i = 0; $i -lt @($recent).Count; $i++) { Write-Host ('[{0}] {1}' -f ($i + 1), @($recent)[$i]) }
    $pick = Read-Host 'Pick a command to bookmark (number)'
    $n = 0
    if (-not ([int]::TryParse($pick, [ref]$n) -and $n -ge 1 -and $n -le @($recent).Count)) { return }
    $Command = @($recent)[$n - 1]
  }
  if (-not $Command) { throw 'Provide a -Command, or use -Last / -FromHistory.' }
  if (-not $Name) { $Name = Read-Host 'Name for this bookmark' }
  if (-not $Name) { throw 'A name is required.' }

  $store = @(readStore)
  if (($store | Where-Object name -eq $Name) -and -not $Force) {
    throw "A bookmark named '$Name' already exists. Use -Force to overwrite."
  }
  if ($PSCmdlet.ShouldProcess($Name, 'Save bookmark')) {
    $store = @($store | Where-Object name -ne $Name) + (makeBookmark -Name $Name -Command $Command -Tag $Tag -Description $Description)
    writeStore $store
    Write-Host "Saved bookmark '$Name'." -ForegroundColor Green
  }
}

function Get-Bookmark {
  <#
  .SYNOPSIS List or search bookmarks (sorted by frecency - most used and most recent first).
  .EXAMPLE Get-Bookmark
  .EXAMPLE Get-Bookmark -Tag git
  #>
  [CmdletBinding()]
  param([Parameter(Position = 0)][string]$Name, [string[]]$Tag)
  $store = readStore
  if ($Name) { $store = $store | Where-Object { $_.name -like $Name } }
  if ($Tag) { $store = $store | Where-Object { $t = $_.tags; @($Tag | Where-Object { $t -contains $_ }).Count -gt 0 } }
  frecencySort $store | ForEach-Object { if ($_) { $_.PSObject.TypeNames.Insert(0, 'PowerShellBookmark.Bookmark') }; $_ }
}

function Invoke-Bookmark {
  <#
  .SYNOPSIS Run a bookmark by name, or pick one interactively. Fills any {{placeholders}} first.
  .EXAMPLE Invoke-Bookmark push
  .EXAMPLE bm            # opens the picker
  .EXAMPLE Invoke-Bookmark checkout -Print   # just return the resolved command, do not run
  #>
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '', Justification = 'Running the user''s own saved command is the purpose of this cmdlet.')]
  [CmdletBinding()]
  param([Parameter(Position = 0)][string]$Name, [switch]$Print)
  $store = @(readStore)
  if (-not $store) { Write-Warning 'No bookmarks yet. Save one with Save-Bookmark.'; return }

  $bm = $null
  if ($Name) {
    $bm = $store | Where-Object name -eq $Name | Select-Object -First 1
    if (-not $bm) {
      $hits = @($store | Where-Object { $_.name -like "*$Name*" -or $_.command -like "*$Name*" })
      if ($hits.Count -eq 1) { $bm = $hits[0] } elseif ($hits.Count -gt 1) { $bm = pickBookmark $hits }
    }
  }
  if (-not $bm) { $bm = pickBookmark (frecencySort $store) }
  if (-not $bm) { return }

  $cmd = $bm.command
  $ph = placeholders $cmd
  if ($ph) {
    $vals = @{}
    foreach ($p in $ph) { $vals[$p] = Read-Host $p }
    $cmd = expandPlaceholders -Command $cmd -Values $vals
  }

  $bm.useCount = [int]$bm.useCount + 1
  $bm.lastUsed = (Get-Date).ToString('o')
  writeStore $store

  if ($Print) { return $cmd }
  Write-Host "> $cmd" -ForegroundColor Cyan
  Invoke-Expression $cmd
}

function Remove-Bookmark {
  <#
  .SYNOPSIS Delete a bookmark by name.
  .EXAMPLE Remove-Bookmark push
  #>
  [CmdletBinding(SupportsShouldProcess)]
  param([Parameter(Mandatory, Position = 0)][string]$Name)
  $store = @(readStore)
  if (-not ($store | Where-Object name -eq $Name)) { Write-Warning "No bookmark named '$Name'."; return }
  if ($PSCmdlet.ShouldProcess($Name, 'Remove bookmark')) {
    writeStore (@($store | Where-Object name -ne $Name))
    Write-Host "Removed '$Name'." -ForegroundColor Yellow
  }
}

function Enable-BookmarkKeys {
  <#
  .SYNOPSIS Wire PSReadLine keys: a picker key, and a "save the current line" key.
  .DESCRIPTION Add "Import-Module PowerShellBookmark; Enable-BookmarkKeys" to your $PROFILE.
  .EXAMPLE Enable-BookmarkKeys
  .EXAMPLE Enable-BookmarkKeys -PickerKey 'Ctrl+j' -SaveKey 'Alt+b'
  #>
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Binds more than one key.')]
  [CmdletBinding()]
  param([string]$PickerKey = 'Ctrl+b', [string]$SaveKey = 'Alt+s')
  if (-not (Get-Module PSReadLine)) { Write-Warning 'PSReadLine is not loaded; bookmark keys are unavailable.'; return }

  Set-PSReadLineKeyHandler -Chord $PickerKey -BriefDescription 'BookmarkPicker' -LongDescription 'Insert a saved bookmark onto the line' -ScriptBlock {
    $bm = pickBookmark (frecencySort (readStore))
    if ($bm) {
      [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
      [Microsoft.PowerShell.PSConsoleReadLine]::Insert($bm.command)
    }
  }
  Set-PSReadLineKeyHandler -Chord $SaveKey -BriefDescription 'BookmarkSaveLine' -LongDescription 'Save the current line as a bookmark' -ScriptBlock {
    $line = $null; $cursor = $null
    [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
    if ($line) {
      $name = Read-Host "`nName for bookmark"
      if ($name) { Save-Bookmark -Name $name -Command $line -Force }
      [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    }
  }
  Write-Host "Bookmark keys enabled: $PickerKey = picker, $SaveKey = save current line." -ForegroundColor Green
}

Set-Alias -Name bm  -Value Invoke-Bookmark
Set-Alias -Name bms -Value Save-Bookmark
Set-Alias -Name bml -Value Get-Bookmark

Export-ModuleMember -Function Save-Bookmark, Get-Bookmark, Invoke-Bookmark, Remove-Bookmark, Enable-BookmarkKeys -Alias bm, bms, bml
