$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$compilerPath = Join-Path $projectRoot "compilador.exe"
$buildScript = Join-Path $projectRoot "build.bat"
$dataPath = Join-Path $projectRoot "data"

& $buildScript
if ($LASTEXITCODE -ne 0) {
  throw "Build failed."
}

function Invoke-CompilerFileCase {
  param(
    [string]$Name,
    [string]$Path,
    [int]$ExpectedExitCode,
    [string[]]$ExpectedOutput,
    [string[]]$ForbiddenOutput = @(),
    [switch]$RequireFullOutput,
    [string[]]$ExpectedOutputPatterns = @()
  )

  $previousErrorActionPreference = $ErrorActionPreference
  $previousConsoleEncoding = [Console]::OutputEncoding
  $previousPipelineEncoding = $OutputEncoding
  $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
  $ErrorActionPreference = "Continue"
  try {
    [Console]::OutputEncoding = $utf8NoBom
    $OutputEncoding = $utf8NoBom
    $output = Get-Content -Raw -LiteralPath $Path |
      & $compilerPath 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
  }
  finally {
    [Console]::OutputEncoding = $previousConsoleEncoding
    $OutputEncoding = $previousPipelineEncoding
    $ErrorActionPreference = $previousErrorActionPreference
  }

  $successMessage = "Compila" + [char]0x00e7 + [char]0x00e3 +
    "o conclu" + [char]0x00ed + "da sem erros."
  if ($exitCode -ne $ExpectedExitCode) {
    throw "$Name failed: expected exit code $ExpectedExitCode, got $exitCode.`n$output"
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
  foreach ($forbidden in $ForbiddenOutput) {
    if ($output -cmatch $forbidden) {
      throw "$Name failed: output must not contain '$forbidden'.`n$output"
    }
  }
  foreach ($pattern in $ExpectedOutputPatterns) {
    if ($output -notmatch $pattern) {
      throw "$Name failed: output does not match '$pattern'.`n$output"
    }
  }

  if ($RequireFullOutput) {
    $tableIndex = $output.IndexOf("Tabela de")
    $treeIndex = $output.IndexOf("Func: main")
    $tacIndex = $output.IndexOf("TAC:")
    if ($tableIndex -lt 0 -or $treeIndex -le $tableIndex -or
        $tacIndex -le $treeIndex) {
      throw "$Name failed: expected symbol table, syntax tree, then TAC.`n$output"
    }
  }

  Write-Output "PASS: $Name"
}

$syntaxErrors = Join-Path $dataPath "casos_sintaticos"
Get-ChildItem -LiteralPath $syntaxErrors -Filter "erro_*.txt" |
  ForEach-Object {
    Invoke-CompilerFileCase $_.Name $_.FullName 1 @("ERRO SINT") `
      @("ERRO L", "ERRO SEM", "TAC:")
  }

$semanticErrors = Join-Path $dataPath "casos_semanticos"
Get-ChildItem -LiteralPath $semanticErrors -Filter "erro_*.txt" |
  ForEach-Object {
    Invoke-CompilerFileCase $_.Name $_.FullName 1 @("ERRO SEM") `
      @("ERRO L", "ERRO SINT", "TAC:")
  }

$syntaxValid = Join-Path $syntaxErrors "valido_sintaxe.txt"
$completeGrammar = Join-Path $syntaxErrors "valido_gramatica_completa.txt"
$semanticValid = Join-Path $semanticErrors "valido_semantica.txt"
$conditionalReturns = Join-Path $semanticErrors "valido_retorno_if_else.txt"
$lexicalValid = Join-Path $dataPath "teste_lexico_valido.txt"
$lexicalErrors = Join-Path $dataPath "teste.txt"
$gcd = Join-Path $dataPath "mdc.txt"
$selectionSort = Join-Path $dataPath "sort.txt"

Invoke-CompilerFileCase "lexical errors report all invalid lexemes" `
  $lexicalErrors 1 @(
    "@ LINHA: 2", "_ LINHA: 3", "2147483648 LINHA: 6", "/* LINHA: 10"
  ) @("ERRO SINT", "ERRO SEM", "TAC:")
Invoke-CompilerFileCase "valid lexical sample" $lexicalValid 0 `
  @("Func: main", "TAC:") @("ERRO") -RequireFullOutput
Invoke-CompilerFileCase "valid syntax sample" $syntaxValid 0 `
  @("Func: main", "TAC:") @("ERRO") -RequireFullOutput `
  -ExpectedOutputPatterns @(
    '(?s)Func: soma \(int\).*?Op: \+.*?Id: a.*?Op: \*.*?Id: b.*?Const: 2',
    '(?s)Func: main \(void\).*?If\s+Op: <\s+Id: valor\s+Const: 10\s+If\s+Op: !=\s+Id: valor\s+Const: 0'
  )
Invoke-CompilerFileCase "all grammar alternatives" $completeGrammar 0 `
  @("Func: calculo", "Func: atualiza", "Func: semParametros",
    "Func: main", "TAC:") @("ERRO") -RequireFullOutput
Invoke-CompilerFileCase "valid semantic sample" $semanticValid 0 `
  @("Func: main", "TAC:") @("ERRO") -RequireFullOutput
Invoke-CompilerFileCase "non-void conditional returns" $conditionalReturns 0 `
  @("function int escolhe:", "TAC:") @("ERRO") -RequireFullOutput
Invoke-CompilerFileCase "official GCD example" $gcd 0 `
  @("function int gcd:", "TAC:") @("ERRO") -RequireFullOutput
Invoke-CompilerFileCase "official selection-sort example" $selectionSort 0 `
  @("function int minloc:", "function void sort:", "TAC:") `
  @("ERRO") -RequireFullOutput
