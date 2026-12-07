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
    [string[]]$ExpectedOutput,
    [string[]]$ExpectedOutputSequence = @()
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

  $successMessage = "Compila" + [char]0x00e7 + [char]0x00e3 +
    "o conclu" + [char]0x00ed + "da sem erros."
  if ($exitCode -ne $ExpectedExitCode) {
    throw "$Name failed: expected exit code $ExpectedExitCode, got $exitCode.`n$output"
  }
  if ($ExpectedExitCode -ne 0 -and $output -match "TAC:") {
    throw "$Name failed: generated intermediate code for an invalid program.`n$output"
  }
  if ($ExpectedExitCode -eq 0) {
    $successIndex = $output.IndexOf($successMessage)
    $tacIndex = $output.IndexOf("TAC:")
    if ($successIndex -le $tacIndex) {
      throw "$Name failed: expected the success message after the TAC.`n$output"
    }
  }
  elseif ($output.Contains($successMessage)) {
    throw "$Name failed: printed the success message for an invalid program.`n$output"
  }
  foreach ($expected in $ExpectedOutput) {
    if ($output -notmatch [regex]::Escape($expected)) {
      throw "$Name failed: expected output '$expected'.`n$output"
    }
  }

  $lastIndex = -1
  foreach ($expected in $ExpectedOutputSequence) {
    $index = $output.IndexOf($expected)
    if ($index -lt 0 -or $index -le $lastIndex) {
      throw "$Name failed: output is missing or out of order at '$expected'.`n$output"
    }
    $lastIndex = $index
  }

  Write-Output "PASS: $Name"
}

try {
  $validProgram = @'
int globalvalues[2];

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
  globalvalues[1] = i;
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
  output(globalvalues[1]);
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

  $identifierWithDigit = @'
void main(void) {
  int value1;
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

  $integerCallStatement = @'
int identity(void) {
  return 1;
}

void main(void) {
  identity();
  return;
}
'@

  $localShadowsGlobal = @'
int value;

void main(void) {
  int value;
  value = 1;
  output(value);
  return;
}
'@

  $nestedBlockScopes = @'
int value;

void main(void) {
  int value;
  {
    int value;
    value = 2;
  }
  value = 1;
  return;
}
'@

  $blockVariableEscapesScope = @'
void main(void) {
  {
    int local;
    local = 1;
  }
  local = 2;
  return;
}
'@

  $functionUsedBeforeDeclaration = @'
int caller(void) {
  return callee();
}

int callee(void) {
  return 1;
}

void main(void) {
  return;
}
'@

  $variableUsedBeforeDeclaration = @'
int reader(void) {
  return later;
}

int later;

void main(void) {
  return;
}
'@

  $integerMain = @'
int main(void) {
  return 0;
}
'@

  $declarationAfterMain = @'
void main(void) {
  return;
}

int after;
'@

  $gcdProgram = Get-Content -Raw (Join-Path $projectRoot "data\mdc.txt")
  $sortProgram = Get-Content -Raw (Join-Path $projectRoot "data\sort.txt")

  Invoke-CompilerCase -Name "valid program: functions, arrays, operators, control flow and builtins" `
    -Source $validProgram -ExpectedExitCode 0 `
    -ExpectedOutput @(
      "Func: main",
      "Tabela de",
      "input",
      "output",
      "TAC:",
      "global int globalvalues[2]",
      "function int soma:",
      "param int local_a",
      "var int local_valores[2]",
      "t0 = local_a + local_b",
      "return t0",
      "call soma, 2",
      "local_valores[0] = t",
      "call primeiro, 1",
      "call output, 1",
      "ifFalse",
      "goto L",
      "call input, 0"
    ) -ExpectedOutputSequence @("Tabela de", "Func: main", "TAC:")
  Invoke-CompilerCase -Name "valid maximum integer" `
    -Source "void main(void) { output(2147483647); return; }" `
    -ExpectedExitCode 0 -ExpectedOutput @("Func: main", "2147483647", "TAC:")
  Invoke-CompilerCase -Name "integer-returning function call as statement" `
    -Source $integerCallStatement -ExpectedExitCode 0 `
    -ExpectedOutput @("TAC:", "call identity, 0")
  Invoke-CompilerCase -Name "local variable shadows global" `
    -Source $localShadowsGlobal -ExpectedExitCode 0 `
    -ExpectedOutput @("global int value", "var int local_value",
                      "local_value = 1")
  Invoke-CompilerCase -Name "nested compound has its own scope" `
    -Source $nestedBlockScopes -ExpectedExitCode 0 `
    -ExpectedOutput @(
      "TAC:",
      "function void main:",
      "var int local_value",
      "var int block1_value",
      "block1_value = 2",
      "local_value = 1"
    )
  Invoke-CompilerCase -Name "block variable is not visible outside its scope" `
    -Source $blockVariableEscapesScope -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "local")
  Invoke-CompilerCase -Name "PDF GCD example including recursion" `
    -Source $gcdProgram -ExpectedExitCode 0 `
    -ExpectedOutput @("function int gcd:", "call gcd, 2", "TAC:")
  Invoke-CompilerCase -Name "PDF selection-sort example with array parameters" `
    -Source $sortProgram -ExpectedExitCode 0 `
    -ExpectedOutput @("global int vet[10]", "function int minloc:",
                      "function void sort:", "param int local_a[]", "call minloc, 3")
  Invoke-CompilerCase -Name "invalid character reports line" `
    -Source $invalidCharacter -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO L", "@ LINHA: 2")
  Invoke-CompilerCase -Name "integer overflow" `
    -Source $overflowingNumber -ExpectedExitCode 1 `
    -ExpectedOutput @("999999999999999999999999999999999", "LINHA: 2")
  Invoke-CompilerCase -Name "unclosed block comment" `
    -Source $unclosedComment -ExpectedExitCode 1 `
    -ExpectedOutput @("/* LINHA: 2", "fechado")
  Invoke-CompilerCase -Name "syntax error" `
    -Source $invalidSyntax -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SINT")
  Invoke-CompilerCase -Name "identifier cannot contain digits" `
    -Source $identifierWithDigit -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SINT", "LINHA: 2")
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
  Invoke-CompilerCase -Name "function must be declared before use" `
    -Source $functionUsedBeforeDeclaration -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "callee")
  Invoke-CompilerCase -Name "global variable must be declared before use" `
    -Source $variableUsedBeforeDeclaration -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "later")
  Invoke-CompilerCase -Name "main must return void" `
    -Source $integerMain -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "main")
  Invoke-CompilerCase -Name "main must be the final declaration" `
    -Source $declarationAfterMain -ExpectedExitCode 1 `
    -ExpectedOutput @("ERRO SEM", "main")
}
finally {
  [Console]::OutputEncoding = $originalConsoleEncoding
  $OutputEncoding = $originalPipelineEncoding
}
