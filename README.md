# projeto-compilador-c-minus
Implementação de um compilador C- utilizando Flex, Bison &amp; Tiny

## Documentação do projeto

- [Requisitos do projeto](./docs/Projeto%20Compiladores%20Turma%202S2026.pdf)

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

Em outros sistemas, com Flex, Bison e GCC disponíveis no `PATH`, gere e compile
manualmente:

```sh
bison -d -o parser.tab.c parser.y
flex -o lex.yy.c input.l
gcc -std=c99 parser.tab.c lex.yy.c ast.c semantic.c symtab.c -o compilador
```
