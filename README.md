# projeto-compilador-c-minus
Implementação de um compilador C- utilizando Flex, Bison e código intermediário TAC.

## Documentação do projeto

- [Requisitos do projeto](./docs/Projeto%20Compiladores%20Turma%202S2026.pdf)

O Tiny mencionado no PDF é usado como exemplo de arquivos Flex/Bison; o
compilador deste projeto analisa C− e, opcionalmente, gera TAC.
No TAC, nomes locais recebem prefixos para distinguir variáveis de escopos
diferentes.

## Compilação

No terminal do Windows, com MSYS2 instalado em `C:\msys64`, execute:

```powershell
.\build.bat
```

O executável gerado será `compilador.exe`. Se o MSYS2 estiver instalado em outro
caminho, defina `MSYS2_ROOT` antes de executar o script:

```powershell
$env:MSYS2_ROOT = 'D:\msys64'
.\build.bat
```

Para compilar e executar os testes léxicos no Windows:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test_lexer.ps1
```

Para executar uma bateria mais ampla, cobrindo léxico, sintaxe, análise
semântica, código intermediário, funções, vetores, operadores e estruturas de
controle:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test_compiler.ps1
```

Para executar os casos salvos relacionados aos apêndices — incluindo os
programas oficiais de MDC e ordenação:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test_appendices.ps1
```

## Código intermediário

Depois que a análise léxica, sintática e semântica termina sem erros, o
compilador imprime código de três endereços (TAC) após a AST e a tabela de
símbolos. O TAC inclui declarações, funções, temporários, chamadas e rótulos
para os comandos `if` e `while`; não são aplicadas otimizações.

Por exemplo, `a + b` é convertido em uma instrução como `t0 = a + b`. Se
qualquer análise detectar erros, o gerador não é executado.

Em outros sistemas, com Flex, Bison e GCC disponíveis no `PATH`, gere e compile
manualmente:

```sh
bison -d -o parser.tab.c parser.y
flex -o lex.yy.c input.l
gcc -std=c99 parser.tab.c lex.yy.c ast.c semantic.c symtab.c codegen.c -o compilador
```
