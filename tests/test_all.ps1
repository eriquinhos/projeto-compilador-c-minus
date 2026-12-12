$ErrorActionPreference = "Stop"

$scripts = @(
  "test_lexer.ps1",
  "test_compiler.ps1",
  "test_appendices.ps1"
)

foreach ($scriptName in $scripts) {
  $scriptPath = Join-Path $PSScriptRoot $scriptName
  Write-Output "`n=== $scriptName ==="
  & $scriptPath
  if (-not $?) {
    throw "$scriptName failed."
  }
}

Write-Output "`nAll test suites passed."
