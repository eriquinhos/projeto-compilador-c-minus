#ifndef _SYMTAB_H_
#define _SYMTAB_H_

#include <stdio.h>
#include "ast.h"

typedef enum {
  VariableSymbol,
  FunctionSymbol
} SymbolKind;

typedef struct Symbol {
  char *name;
  char *scope;
  SymbolKind kind;
  ExpType type;
  int isArray;
  int arraySize;
  int lineno;
  int builtin;
  TreeNode *declaration;
  int *lines;
  int lineCount;
  struct Symbol *next;
} Symbol;

void st_init(void);
int st_insert(const char *name, const char *scope, SymbolKind kind,
              ExpType type, int isArray, int arraySize, int lineno,
              TreeNode *declaration);
Symbol *st_lookup(const char *name, const char *scope);
Symbol *st_lookupExact(const char *name, const char *scope);
void st_recordLine(Symbol *symbol, int lineno);
void printSymTab(FILE *file);

#endif
