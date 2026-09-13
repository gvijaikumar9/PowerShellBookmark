<#
  Pester tests for PowerShellBookmark. Run:  Invoke-Pester -Path .\Tests
  Each test uses a throwaway JSON store via the POWERSHELLBOOKMARK_PATH env var.
#>

BeforeAll {
  Import-Module "$PSScriptRoot\..\module\PowerShellBookmark\PowerShellBookmark.psd1" -Force
}

Describe 'PowerShellBookmark' {

  BeforeEach {
    $env:POWERSHELLBOOKMARK_PATH = Join-Path ([System.IO.Path]::GetTempPath()) ("pbm_" + [guid]::NewGuid().ToString('N') + ".json")
  }
  AfterEach {
    if ($env:POWERSHELLBOOKMARK_PATH -and (Test-Path $env:POWERSHELLBOOKMARK_PATH)) { Remove-Item $env:POWERSHELLBOOKMARK_PATH -Force }
    $env:POWERSHELLBOOKMARK_PATH = $null
  }

  Context 'Save/Get/Remove' {
    It 'saves and reads back a bookmark' {
      Save-Bookmark -Name push -Command 'git push origin main' -Tag git
      $b = Get-Bookmark push
      $b.command | Should -Be 'git push origin main'
      $b.tags | Should -Contain 'git'
    }
    It 'throws on a duplicate name without -Force' {
      Save-Bookmark -Name a -Command 'x'
      { Save-Bookmark -Name a -Command 'y' } | Should -Throw
    }
    It 'overwrites with -Force' {
      Save-Bookmark -Name a -Command 'x'
      Save-Bookmark -Name a -Command 'y' -Force
      (Get-Bookmark a).command | Should -Be 'y'
    }
    It 'filters by tag' {
      Save-Bookmark -Name a -Command 'x' -Tag git
      Save-Bookmark -Name b -Command 'y' -Tag spfx
      @(Get-Bookmark -Tag git).Count | Should -Be 1
      (Get-Bookmark -Tag git).name | Should -Be 'a'
    }
    It 'preserves a multiline command through save / read / run' {
      $multi = "Get-Process |`n  Where-Object CPU -gt 10 |`n  Select-Object Name"
      Save-Bookmark -Name proc -Command $multi
      (Get-Bookmark proc).command | Should -Be $multi
      Invoke-Bookmark proc -Print | Should -Be $multi
    }
    It 'searches command text with -Search' {
      Save-Bookmark -Name a -Command 'docker run --rm alpine'
      Save-Bookmark -Name b -Command 'git status'
      @(Get-Bookmark -Search 'docker').Count | Should -Be 1
      (Get-Bookmark -Search '--rm').name | Should -Be 'a'
    }
    It 'removes a bookmark' {
      Save-Bookmark -Name a -Command 'x'
      Remove-Bookmark a -Confirm:$false
      @(Get-Bookmark).Count | Should -Be 0
    }
    It 'does nothing (warns) when no command source is given' {
      Save-Bookmark -Name a -WarningAction SilentlyContinue
      @(Get-Bookmark).Count | Should -Be 0
    }
    It 'saves with no tag as an empty list (not [null])' {
      Save-Bookmark -Name a -Command 'x'
      @((Get-Bookmark a).tags).Count | Should -Be 0
    }
  }

  Context 'Set-Bookmark / Rename-Bookmark' {
    It 'edits the command but keeps usage stats' {
      Save-Bookmark -Name p -Command 'old'
      Invoke-Bookmark p -Print | Out-Null            # useCount -> 1
      Set-Bookmark p -Command 'new'
      $b = Get-Bookmark p
      $b.command | Should -Be 'new'
      [int]$b.useCount | Should -Be 1                # stat preserved
    }
    It 'edits tags' {
      Save-Bookmark -Name p -Command 'x' -Tag a
      Set-Bookmark p -Tag b, c
      (Get-Bookmark p).tags | Should -Be @('b', 'c')
    }
    It 'renames a bookmark and keeps its command' {
      Save-Bookmark -Name old -Command 'git status'
      Rename-Bookmark old new
      Get-Bookmark old | Should -BeNullOrEmpty
      (Get-Bookmark new).command | Should -Be 'git status'
    }
    It 'refuses to rename over an existing name without -Force' {
      Save-Bookmark -Name a -Command '1'
      Save-Bookmark -Name b -Command '2'
      { Rename-Bookmark a b } | Should -Throw
    }
  }

  Context 'store (bulk edit)' {
    It 'Get-BookmarkStorePath returns the active store path' {
      Get-BookmarkStorePath | Should -Be $env:POWERSHELLBOOKMARK_PATH
    }
    It 'Test-BookmarkStore reports valid JSON' {
      Save-Bookmark -Name a -Command 'x'
      Test-BookmarkStore | Should -BeTrue
    }
    It 'Test-BookmarkStore flags invalid JSON' {
      Set-Content -Path $env:POWERSHELLBOOKMARK_PATH -Value '{ this is not json' -Encoding UTF8
      Test-BookmarkStore -WarningAction SilentlyContinue | Should -BeFalse
    }
    It 'picks up a hand-edited (bulk) change on the next read' {
      Save-Bookmark -Name a -Command 'x' -Tag old
      # simulate a bulk edit of the JSON file directly
      $data = Get-Content -Raw $env:POWERSHELLBOOKMARK_PATH | ConvertFrom-Json
      $data[0].name = 'renamed'; $data[0].tags = @('new')
      @($data) | ConvertTo-Json -Depth 6 | Set-Content -Path $env:POWERSHELLBOOKMARK_PATH -Encoding UTF8
      (Get-Bookmark renamed).tags | Should -Be @('new')
      Get-Bookmark a | Should -BeNullOrEmpty
    }
  }

  Context 'Invoke-Bookmark' {
    It 'returns the command with -Print and does not run it' {
      Save-Bookmark -Name p -Command 'Write-Output hello'
      Invoke-Bookmark p -Print | Should -Be 'Write-Output hello'
    }
    It 'increments useCount and sets lastUsed after invoke' {
      Save-Bookmark -Name p -Command 'Write-Output hi'
      Invoke-Bookmark p -Print | Out-Null
      $b = Get-Bookmark p
      [int]$b.useCount | Should -Be 1
      $b.lastUsed | Should -Not -BeNullOrEmpty
    }
    It 'copies instead of running with -Copy (and still counts as a use)' {
      Save-Bookmark -Name p -Command 'Write-Output should-not-run'
      { Invoke-Bookmark p -Copy -WarningAction SilentlyContinue } | Should -Not -Throw
      [int](Get-Bookmark p).useCount | Should -Be 1
    }
    It 'sorts by frecency (most used first)' {
      Save-Bookmark -Name low  -Command 'a'
      Save-Bookmark -Name high -Command 'b'
      Invoke-Bookmark high -Print | Out-Null
      Invoke-Bookmark high -Print | Out-Null
      (Get-Bookmark)[0].name | Should -Be 'high'
    }
  }

  Context 'placeholders (module-internal)' {
    It 'detects {{name}} placeholders and ignores plain { } braces' {
      InModuleScope PowerShellBookmark {
        @(placeholders 'git checkout {{branch}} ; Get-Process | % { $_.Name }') | Should -Be @('branch')
      }
    }
    It 'expands placeholders by value' {
      InModuleScope PowerShellBookmark {
        expandPlaceholders -Command 'git checkout {{branch}}' -Values @{ branch = 'feature-x' } |
          Should -Be 'git checkout feature-x'
      }
    }
  }
}
