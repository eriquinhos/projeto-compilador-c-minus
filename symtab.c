#include <stdlib.h>
#include <string.h>
#include "symtab.h"

#define SIZE 211
#define SHIFT 4
#define GLOBAL_SCOPE "global"

static Symbol *hashTable[SIZE];

static int hash(const char *name, const char *scope) {
  unsigned int value = 0;
  const unsigned char *text;

  for (text = (const unsigned char *)scope; *text != '\0'; text++)
    value = ((value << SHIFT) + *text) % SIZE;
  value = ((value << SHIFT) + 255) % SIZE;
  for (text = (const unsigned char *)name; *text != '\0'; text++)
    value = ((value << SHIFT) + *text) % SIZE;
  return (int)value;
}

static void freeTable(void) {
  int i;

  for (i = 0; i < SIZE; i++) {
    Symbol *symbol = hashTable[i];
    while (symbol != NULL) {
      Symbol *next = symbol->next;
      free(symbol->name);
      free(symbol->scope);
      free(symbol->lines);
      free(symbol);
      symbol = next;
    }
    hashTable[i] = NULL;
  }
}

void st_init(void) {
  freeTable();
  st_insert("input", GLOBAL_SCOPE, FunctionSymbol, Integer, 0, 0, 0, NULL);
  st_lookupExact("input", GLOBAL_SCOPE)->builtin = 1;
  st_insert("output", GLOBAL_SCOPE, FunctionSymbol, Void, 0, 0, 0, NULL);
  st_lookupExact("output", GLOBAL_SCOPE)->builtin = 1;
}

Symbol *st_lookupExact(const char *name, const char *scope) {
  Symbol *symbol;

  if (name == NULL || scope == NULL) return NULL;
  symbol = hashTable[hash(name, scope)];
  while (symbol != NULL) {
    if (strcmp(symbol->name, name) == 0 &&
        strcmp(symbol->scope, scope) == 0)
      return symbol;
    symbol = symbol->next;
  }
  return NULL;
}

Symbol *st_lookup(const char *name, const char *scope) {
  Symbol *symbol;

  if (scope != NULL) {
    symbol = st_lookupExact(name, scope);
    if (symbol != NULL || strcmp(scope, GLOBAL_SCOPE) == 0)
      return symbol;
  }
  return st_lookupExact(name, GLOBAL_SCOPE);
}

int st_insert(const char *name, const char *scope, SymbolKind kind,
              ExpType type, int isArray, int arraySize, int lineno,
              TreeNode *declaration) {
  int bucket;
  Symbol *symbol;

  if (st_lookupExact(name, scope) != NULL) return 0;

  symbol = (Symbol *)calloc(1, sizeof(Symbol));
  if (symbol == NULL) {
    fprintf(stderr, "ERRO: memória insuficiente\n");
    exit(1);
  }
  symbol->name = copyString(name);
  symbol->scope = copyString(scope);
  symbol->kind = kind;
  symbol->type = type;
  symbol->isArray = isArray;
  symbol->arraySize = arraySize;
  symbol->lineno = lineno;
  symbol->declaration = declaration;
  bucket = hash(name, scope);
  symbol->next = hashTable[bucket];
  hashTable[bucket] = symbol;
  st_recordLine(symbol, lineno);
  return 1;
}

void st_recordLine(Symbol *symbol, int lineno) {
  int i;
  int *lines;

  if (symbol == NULL || lineno <= 0) return;
  for (i = 0; i < symbol->lineCount; i++)
    if (symbol->lines[i] == lineno) return;

  lines = (int *)realloc(symbol->lines,
                         sizeof(int) * (symbol->lineCount + 1));
  if (lines == NULL) {
    fprintf(stderr, "ERRO: memória insuficiente\n");
    exit(1);
  }
  symbol->lines = lines;
  symbol->lines[symbol->lineCount++] = lineno;
}

void printSymTab(FILE *file) {
  int i;

  fprintf(file, "Tabela de símbolos\n");
  fprintf(file, "%-16s %-10s %-8s %-16s %s\n",
          "Nome", "Categoria", "Tipo", "Escopo", "Linhas");
  for (i = 0; i < SIZE; i++) {
    Symbol *symbol;
    for (symbol = hashTable[i]; symbol != NULL; symbol = symbol->next) {
      int line;
      const char *scopeEnd = strchr(symbol->scope, '#');
      int scopeLength = scopeEnd == NULL
                            ? (int)strlen(symbol->scope)
                            : (int)(scopeEnd - symbol->scope);
      fprintf(file, "%-16s %-10s %-8s %-16.*s ",
              symbol->name,
              symbol->kind == FunctionSymbol ? "função" : "variável",
              symbol->type == Integer ? "int" : "void",
              scopeLength,
              symbol->scope);
      if (symbol->builtin)
        fprintf(file, "predefinida");
      else
        for (line = 0; line < symbol->lineCount; line++)
          fprintf(file, "%s%d", line == 0 ? "" : ",", symbol->lines[line]);
      fputc('\n', file);
    }
  }
}
