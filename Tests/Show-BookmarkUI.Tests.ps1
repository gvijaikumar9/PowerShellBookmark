<#
  Pester tests for the Show-BookmarkUI terminal UI. Run:  Invoke-Pester -Path .\Tests

  The full-screen app cannot run headless, so these cover: the exported surface,
  the pure data helpers (via InModuleScope - no Terminal.Gui needed), and the
  built-in self-test when Microsoft.PowerShell.ConsoleGuiTools is available.
#>

BeforeAll {
  Import-Module "$PSScriptRoot\..\module\PowerShellBookmark\PowerShellBookmark.psd1" -Force
}

Describe 'Show-BookmarkUI' {

  Context 'exported surface' {
    It 'exports the Show-BookmarkUI function' {
      (Get-Command Show-BookmarkUI -Module PowerShellBookmark -ErrorAction Ignore) | Should -Not -BeNullOrEmpty
    }
    It 'exports the bmui alias pointing at Show-BookmarkUI' {
      $a = Get-Alias bmui -ErrorAction Ignore
      $a | Should -Not -BeNullOrEmpty
      $a.ResolvedCommandName | Should -Be 'Show-BookmarkUI'
    }
    It 'has a -SelfTest switch parameter' {
      (Get-Command Show-BookmarkUI).Parameters.ContainsKey('SelfTest') | Should -BeTrue
    }
    It 'does not load Terminal.Gui merely by importing the module' {
      # Guarantee the optional dependency is not pulled in at import time.
      ('Terminal.Gui.Application' -as [type]) | Should -BeNullOrEmpty
    }
  }

  Context 'pure data helpers (no Terminal.Gui)' {
    It 'fmtDate formats an ISO date and maps null to "never"' {
      InModuleScope PowerShellBookmark { fmtDate '2026-01-02T03:04:05' } | Should -Be '2026-01-02 03:04'
      InModuleScope PowerShellBookmark { fmtDate $null } | Should -Be 'never'
    }
    It 'bmProp returns a value when present and the default when missing' {
      InModuleScope PowerShellBookmark {
        $o = [pscustomobject]@{ name = 'x' }
        (bmProp $o 'name'), (bmProp $o 'missing' 'd')
      } | Should -Be @('x', 'd')
    }
    It 'splitTagString splits on commas and whitespace, dropping blanks' {
      InModuleScope PowerShellBookmark { @(splitTagString 'git, daily   ops').Count } | Should -Be 3
      InModuleScope PowerShellBookmark { @(splitTagString '').Count } | Should -Be 0
    }
    It 'buildBookmarkTable produces a 5-column table with one row per bookmark' {
      InModuleScope PowerShellBookmark {
        $rows = @(
          [pscustomobject]@{ name = 'a'; command = 'cmd a'; tags = @('git'); useCount = 2; lastUsed = $null }
          [pscustomobject]@{ name = 'b'; command = 'cmd b'; tags = @();      useCount = 0; lastUsed = $null }
        )
        $dt = buildBookmarkTable $rows
        $dt.Columns.Count, $dt.Rows.Count, $dt.Rows[0]['Name'], $dt.Rows[0]['Uses']
      } | Should -Be @(5, 2, 'a', '2')
    }
    It 'buildBookmarkTable tolerates a bookmark missing fields (older schema)' {
      InModuleScope PowerShellBookmark {
        $dt = buildBookmarkTable @([pscustomobject]@{ name = 'partial' })
        $dt.Rows.Count, $dt.Rows[0]['Name'], $dt.Rows[0]['Last used']
      } | Should -Be @(1, 'partial', 'never')
    }
  }

  Context 'self-test' {
    It 'Show-BookmarkUI -SelfTest returns $true (requires ConsoleGuiTools)' {
      if (-not (Get-Module -ListAvailable Microsoft.PowerShell.ConsoleGuiTools)) {
        Set-ItResult -Skipped -Because 'Microsoft.PowerShell.ConsoleGuiTools is not installed'
        return
      }
      (Show-BookmarkUI -SelfTest) | Should -BeTrue
    }
  }
}
