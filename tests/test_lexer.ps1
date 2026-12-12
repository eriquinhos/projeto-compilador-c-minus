$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$buildScript = Join-Path $projectRoot "build.bat"
$compilerPath = Join-Path $projectRoot "compilador.exe"

& $buildScript
if ($LASTEXITCODE -ne 0) {
  throw "Build failed."
}

$originalConsoleEncoding = [Console]::OutputEncoding
$originalPipelineEncoding = $OutputEncoding
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Invoke-CompilerCase {
  param(
    [string]$Name,
    [string]$Source,
    [int]$ExpectedExitCode,
    [string]$ExpectedOutput
  )

  $previousErrorActionPreference = $ErrorActionPreference
  $ErrorActionPreference = "Continue"
  try {
    $output = $Source | & $compilerPath 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
  }
  finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }

  if ($exitCode -ne $ExpectedExitCode) {
    throw "$Name failed: expected exit code $ExpectedExitCode, got $exitCode.`n$output"
  }
  if ($ExpectedOutput -and $output -notmatch [regex]::Escape($ExpectedOutput)) {
    throw "$Name failed: expected output '$ExpectedOutput'.`n$output"
  }

  Write-Output "PASS: $Name"
}

try {
  $validProgram = @'
int soma(int a, int b) {
  return a + b;
}

void main(void) {
  /* comentario
     em varias linhas */
  int x;
  int dados[2];
  x = soma(1, 2);
  dados[0] = x * 2 / 1 - 4;
  if (x < 4) x = 4;
  else x = 5;
  if (x <= 5) x = 4;
  if (x > 0) x = 5;
  if (x >= 5) x = 6;
  if (x == 6) x = 7;
  if (x != 8) x = 8;
  while (x < 9) x = x + 1;
  output(dados[0]);
  return;
}
'@

  $invalidCharacter = @'
void main(void) {
  @
  return;
}
'@

  $overflowingNumber = @'
void main(void) {
  output(999999999999999999999999999999999);
}
'@

  $unclosedComment = @'
void main(void) {
  /* comentario sem fechamento
  return;
}
'@

  $identifierWithUnderscore = @'
void main(void) {
  int value_name;
  return;
}
'@

  Invoke-CompilerCase "valid program and token coverage" $validProgram 0 "Func: main"
  Invoke-CompilerCase "invalid character and line number" $invalidCharacter 1 "LINHA: 2"
  Invoke-CompilerCase "integer overflow" $overflowingNumber 1 "999999999999999999999999999999999"
  Invoke-CompilerCase "unclosed block comment" $unclosedComment 1 "LINHA: 2"
  Invoke-CompilerCase "identifier cannot contain underscores" $identifierWithUnderscore 1 "_ LINHA: 2"
}
finally {
  [Console]::OutputEncoding = $originalConsoleEncoding
  $OutputEncoding = $originalPipelineEncoding
}
