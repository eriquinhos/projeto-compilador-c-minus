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
    [string[]]$ExpectedOutput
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
  if ($ExpectedExitCode -ne 0 -and $output -match "TAC:") {
    throw "$Name failed: generated intermediate code for an invalid program.`n$output"
  }
  foreach ($expected in $ExpectedOutput) {
    if ($output -notmatch [regex]::Escape($expected)) {
      throw "$Name failed: expected output '$expected'.`n$output"
    }
  }

  Write-Output "PASS: $Name"
}

try {
  $validProgram = @'
int global_values[2];

int soma(int a, int b) {
  return a + b;
}

int primeiro(int valores[]) {
  return valores[0];
}

void main(void) {
  int i;
  int valores[2];
  i = soma(1, 2);
  valores[0] = i * 2 / 1 - 4 + 3;
  global_values[1] = i;
  if (i < 4) i = i + 1;
  else i = i - 1;
  if (i <= 5) i = i;
  if (i > 0) i = i;
  if (i >= 0) i = i;
  if (i == 4) i = i;
  if (i != 5) i = i;
  while (i < 5) {
    i = i + 1;
  }
  output(primeiro(valores));
  output(global_values[1]);
  i = input();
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
  /* comment without an ending
  return;
}
'@

  $invalidSyntax = @'
void main(void) {
  int value
  value = 1;
  return;
}
'@

  $undeclaredVariable = @'
void main(void) {
  missing = 1;
  return;
}
'@

  $duplicateVariable = @'
void main(void) {
  int value;
  int value;
  return;
}
'@

  $voidVariable = @'
void value;
void main(void) {
  return;
}
'@

  $wrongArgumentCount = @'
int identity(int value) {
  return value;
}

void main(void) {
  output(identity());
  return;
}
'@

  $wrongAssignmentType = @'
void main(void) {
  int value;
  value = output(1);
  return;
}
'@

  $invalidArrayIndex = @'
void main(void) {
  int values[2];
  output(values[values]);
  return;
}
'@

  $invalidConditionType = @'
void noValue(void) {
  return;
}

void main(void) {
  if (noValue()) ;
  return;
}
'@

  $invalidReturnType = @'
int value(void) {
  return;
}

void main(void) {
  return;
}
'@

  $missingMain = @'
void helper(void) {
  return;
}
'@

  Invoke-CompilerCase -Name "valid program: functions, arrays, operators, control flow and builtins" `
    -Source $validProgram -ExpectedExitCode 0 `
    -ExpectedOutput @(
      "Func: main",
      "Tabela de",
      "input",
      "output",
      "TAC:",
      "global int global_values[2]",
      "function int soma:",
      "param int a",
      "var int valores[2]",
      "t0 = a + b",
      "return t0",
      "call soma, 2",
      "valores[0] = t",
      "call primeiro, 1",
      "call output, 1",
      "ifFalse",
      "goto L",
      "call input, 0"
    )
  Invoke-CompilerCase -Name "valid maximum integer" `
    -Source "void main(void) { output(2147483647); return; }" `
    -ExpectedExitCode 0 -ExpectedOutput @("Func: main", "2147483647", "TAC:")
  Invoke-CompilerCase -Name "invalid character reports line" `
    -Source $invalidCharacter -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO L", "linha 2")
  Invoke-CompilerCase -Name "integer overflow" `
    -Source $overflowingNumber -ExpectedExitCode 1 `
    -ExpectedOutput @("intervalo")
  Invoke-CompilerCase -Name "unclosed block comment" `
    -Source $unclosedComment -ExpectedExitCode 1 `
    -ExpectedOutput @("fechado", "linha 2")
  Invoke-CompilerCase -Name "syntax error" `
    -Source $invalidSyntax -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SINT")
  Invoke-CompilerCase -Name "undeclared variable" `
    -Source $undeclaredVariable -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "missing")
  Invoke-CompilerCase -Name "duplicate local variable" `
    -Source $duplicateVariable -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "value")
  Invoke-CompilerCase -Name "void variable" `
    -Source $voidVariable -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "value")
  Invoke-CompilerCase -Name "function argument count mismatch" `
    -Source $wrongArgumentCount -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "identity")
  Invoke-CompilerCase -Name "assignment type mismatch" `
    -Source $wrongAssignmentType -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "value")
  Invoke-CompilerCase -Name "array index type mismatch" `
    -Source $invalidArrayIndex -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "values")
  Invoke-CompilerCase -Name "condition must be integer" `
    -Source $invalidConditionType -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "if")
  Invoke-CompilerCase -Name "return type mismatch" `
    -Source $invalidReturnType -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "value")
  Invoke-CompilerCase -Name "program requires main" `
    -Source $missingMain -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "main")
}
finally {
  [Console]::OutputEncoding = $originalConsoleEncoding
  $OutputEncoding = $originalPipelineEncoding
}
