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
    It 'removes a bookmark' {
      Save-Bookmark -Name a -Command 'x'
      Remove-Bookmark a -Confirm:$false
      @(Get-Bookmark).Count | Should -Be 0
    }
    It 'requires a command source' {
      { Save-Bookmark -Name a } | Should -Throw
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
