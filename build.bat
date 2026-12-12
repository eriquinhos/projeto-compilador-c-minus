@echo off
setlocal
cd /d "%~dp0"

if not defined MSYS2_ROOT set "MSYS2_ROOT=C:\msys64"
set "PATH=%MSYS2_ROOT%\usr\bin;%MSYS2_ROOT%\ucrt64\bin;%PATH%"

for %%T in (bison flex gcc) do (
  where %%T >nul 2>nul
  if errorlevel 1 (
    echo ERRO: %%T nao encontrado. Verifique a instalacao do MSYS2 ou a variavel MSYS2_ROOT.
    exit /b 1
  )
)

bison -d -o parser.tab.c parser.y
if errorlevel 1 exit /b 1

flex -o lex.yy.c input.l
if errorlevel 1 exit /b 1

gcc -std=c99 parser.tab.c lex.yy.c ast.c semantic.c symtab.c codegen.c -o compilador.exe
if errorlevel 1 exit /b 1

echo Compilacao concluida: compilador.exe
