#requires -Version 7.0
<#
.SYNOPSIS
  Dev launcher for the bookmark terminal UI, straight from the source tree.

.DESCRIPTION
  The real implementation ships inside the module as the Show-BookmarkUI cmdlet
  (alias bmui) - see module\PowerShellBookmark\PowerShellBookmark.UI.ps1. This
  thin launcher just imports the source module and calls it, so you can run the UI
  without installing the module first.

.PARAMETER SelfTest
  Passed through to Show-BookmarkUI -SelfTest (headless checks, no full-screen app).

.EXAMPLE
  pwsh -File .\Show-BookmarkUI.ps1
.EXAMPLE
  pwsh -File .\Show-BookmarkUI.ps1 -SelfTest
#>
[CmdletBinding()]
param([switch]$SelfTest)

Import-Module (Join-Path $PSScriptRoot 'module\PowerShellBookmark\PowerShellBookmark.psd1') -Force
Show-BookmarkUI @PSBoundParameters
