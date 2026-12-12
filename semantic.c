#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "semantic.h"
#include "symtab.h"

#define GLOBAL_SCOPE "global"

typedef struct {
  ExpType type;
  int isArray;
  int valid;
} ExprInfo;

typedef struct ScopeFrame ScopeFrame;

struct ScopeFrame {
  const char *name;
  ScopeFrame *parent;
};

static int errorCount;
static ScopeFrame *currentScope;
static TreeNode *currentFunction;
static unsigned long nextBlockScope;

static Symbol *lookupVisible(const char *name) {
  ScopeFrame *scope;

  for (scope = currentScope; scope != NULL; scope = scope->parent) {
    Symbol *symbol = st_lookupExact(name, scope->name);
    if (symbol != NULL) return symbol;
  }
  return st_lookupExact(name, GLOBAL_SCOPE);
}

static void reportError(const char *name, int lineno) {
  fprintf(stderr, "ERRO SEMÂNTICO: %s LINHA: %d\n",
          name == NULL ? "?" : name, lineno);
  errorCount++;
}

static ExprInfo expressionInfo(ExpType type, int isArray, int valid) {
  ExprInfo info;
  info.type = type;
  info.isArray = isArray;
  info.valid = valid;
  return info;
}

static int listLength(TreeNode *list) {
  int length = 0;
  for (; list != NULL; list = list->sibling) length++;
  return length;
}

static ExprInfo analyzeExpression(TreeNode *node);
static void analyzeStatement(TreeNode *node);

static ExprInfo analyzeIdentifier(TreeNode *node) {
  Symbol *symbol = lookupVisible(node->attr.name);
  if (symbol == NULL) {
    reportError(node->attr.name, node->lineno);
    return expressionInfo(Void, 0, 0);
  }
  st_recordLine(symbol, node->lineno);
  if (symbol->kind != VariableSymbol) {
    reportError(node->attr.name, node->lineno);
    return expressionInfo(Void, 0, 0);
  }

  if (node->child[0] != NULL) {
    ExprInfo index = analyzeExpression(node->child[0]);
    if (errorCount) return expressionInfo(Void, 0, 0);
    if (!symbol->isArray) {
      reportError(node->attr.name, node->lineno);
      return expressionInfo(Void, 0, 0);
    }
    if (index.valid && (index.type != Integer || index.isArray))
      reportError(node->attr.name, node->lineno);
    return expressionInfo(symbol->type, 0, index.valid);
  }
  return expressionInfo(symbol->type, symbol->isArray, 1);
}

static ExprInfo analyzeCall(TreeNode *node) {
  Symbol *function = lookupVisible(node->attr.name);
  TreeNode *argument;
  TreeNode *parameter;
  int expectedCount;

  if (function == NULL) {
    reportError(node->attr.name, node->lineno);
    return expressionInfo(Void, 0, 0);
  }
  st_recordLine(function, node->lineno);
  if (function->kind != FunctionSymbol) {
    reportError(node->attr.name, node->lineno);
    return expressionInfo(Void, 0, 0);
  }

  if (function->builtin) {
    expectedCount = strcmp(function->name, "output") == 0 ? 1 : 0;
    if (listLength(node->child[0]) != expectedCount) {
      reportError(node->attr.name, node->lineno);
      return expressionInfo(Void, 0, 0);
    }

    argument = node->child[0];
    while (argument != NULL) {
      ExprInfo actual = analyzeExpression(argument);
      if (errorCount) return expressionInfo(Void, 0, 0);
      if (actual.valid && (actual.type != Integer || actual.isArray)) {
        reportError(node->attr.name, node->lineno);
        return expressionInfo(Void, 0, 0);
      }
      argument = argument->sibling;
    }
  } else {
    parameter = function->declaration->child[0];
    argument = node->child[0];
    if (listLength(argument) != listLength(parameter)) {
      reportError(node->attr.name, node->lineno);
      return expressionInfo(Void, 0, 0);
    }

    while (argument != NULL) {
      ExprInfo actual = analyzeExpression(argument);
      if (errorCount) return expressionInfo(Void, 0, 0);
      if (actual.valid &&
          (actual.type != parameter->type ||
           actual.isArray != parameter->isArray)) {
        reportError(node->attr.name, node->lineno);
        return expressionInfo(Void, 0, 0);
      }
      parameter = parameter->sibling;
      argument = argument->sibling;
    }
  }

  return expressionInfo(function->type, 0, 1);
}

static ExprInfo analyzeExpressionNode(TreeNode *node) {
  ExprInfo left;
  ExprInfo right;

  if (node == NULL) return expressionInfo(Void, 0, 0);

  switch (node->kind.exp) {
    case ConstK:
      return expressionInfo(Integer, 0, 1);

    case IdK:
      return analyzeIdentifier(node);

    case CallK:
      return analyzeCall(node);

    case AssignK:
      left = analyzeExpression(node->child[0]);
      if (errorCount) return expressionInfo(Void, 0, 0);
      right = analyzeExpression(node->child[1]);
      if (errorCount) return expressionInfo(Void, 0, 0);
      if (!left.valid || !right.valid) return expressionInfo(Void, 0, 0);
      if (left.isArray || left.type != Integer ||
          right.isArray || right.type != Integer) {
        reportError(node->child[0]->attr.name, node->lineno);
        return expressionInfo(Void, 0, 0);
      }
      return expressionInfo(Integer, 0, 1);

    case OpK:
      left = analyzeExpression(node->child[0]);
      if (errorCount) return expressionInfo(Void, 0, 0);
      right = analyzeExpression(node->child[1]);
      if (errorCount) return expressionInfo(Void, 0, 0);
      if (!left.valid || !right.valid) return expressionInfo(Void, 0, 0);
      if (left.isArray || left.type != Integer ||
          right.isArray || right.type != Integer) {
        reportError("operador", node->lineno);
        return expressionInfo(Void, 0, 0);
      }
      return expressionInfo(Integer, 0, 1);
  }
  return expressionInfo(Void, 0, 0);
}

static ExprInfo analyzeExpression(TreeNode *node) {
  ExprInfo info = analyzeExpressionNode(node);
  if (node != NULL && info.valid) node->type = info.type;
  return info;
}

static void registerVariable(TreeNode *declaration, const char *scope,
                             SymbolKind kind) {
  if (declaration->type == Void) {
    reportError(declaration->attr.name, declaration->lineno);
    return;
  }
  if (declaration->kind.decl == VarK && declaration->isArray &&
      declaration->arraySize <= 0) {
    reportError(declaration->attr.name, declaration->lineno);
    return;
  }
  if (!st_insert(declaration->attr.name, scope, kind, declaration->type,
                 declaration->isArray, declaration->arraySize,
                 declaration->lineno, declaration)) {
    reportError(declaration->attr.name, declaration->lineno);
    return;
  }
}

static void analyzeLocalDeclarations(TreeNode *declaration) {
  for (; declaration != NULL && !errorCount; declaration = declaration->sibling)
    registerVariable(declaration, currentScope->name, VariableSymbol);
}

static void analyzeCompound(TreeNode *node, int functionBody) {
  ScopeFrame blockScope;
  char *scopeName = NULL;

  if (!functionBody) {
    size_t capacity = strlen(currentFunction->attr.name) + 32;
    scopeName = (char *)malloc(capacity);
    if (scopeName == NULL) {
      fprintf(stderr, "ERRO: memória insuficiente\n");
      exit(1);
    }
    snprintf(scopeName, capacity, "%s#%lu", currentFunction->attr.name,
             nextBlockScope++);
    blockScope.name = scopeName;
    blockScope.parent = currentScope;
    currentScope = &blockScope;
  }

  analyzeLocalDeclarations(node->child[0]);
  if (!errorCount) analyzeStatement(node->child[1]);

  if (!functionBody) {
    currentScope = blockScope.parent;
    free(scopeName);
  }
}

static void analyzeReturn(TreeNode *node) {
  ExprInfo value;

  if (node->child[0] == NULL) {
    if (currentFunction->type != Void)
      reportError(currentFunction->attr.name, node->lineno);
    return;
  }

  value = analyzeExpression(node->child[0]);
  if (errorCount) return;
  if (!value.valid) return;
  if (currentFunction->type == Void ||
      value.type != Integer || value.isArray)
    reportError(currentFunction->attr.name, node->lineno);
}

static void analyzeExpressionStatement(TreeNode *node) {
  ExprInfo value = analyzeExpression(node);

  if (errorCount || !value.valid) return;
  if (value.isArray)
    reportError(node->attr.name, node->lineno);
}

static void analyzeStatement(TreeNode *node) {
  for (; node != NULL && !errorCount; node = node->sibling) {
    ExprInfo condition;

    if (node->nodekind == ExpK) {
      analyzeExpressionStatement(node);
      continue;
    }
    if (node->nodekind != StmtK) continue;

    switch (node->kind.stmt) {
      case CompoundK:
        analyzeCompound(node, 0);
        break;

      case IfK:
        condition = analyzeExpression(node->child[0]);
        if (errorCount) return;
        if (condition.valid &&
            (condition.type != Integer || condition.isArray))
          reportError("if", node->lineno);
        if (errorCount) return;
        analyzeStatement(node->child[1]);
        if (errorCount) return;
        analyzeStatement(node->child[2]);
        break;

      case WhileK:
        condition = analyzeExpression(node->child[0]);
        if (errorCount) return;
        if (condition.valid &&
            (condition.type != Integer || condition.isArray))
          reportError("while", node->lineno);
        if (errorCount) return;
        analyzeStatement(node->child[1]);
        break;

      case ReturnK:
        analyzeReturn(node);
        break;
    }
  }
}

static int statementAlwaysReturns(TreeNode *node);

static int statementListAlwaysReturns(TreeNode *node) {
  for (; node != NULL; node = node->sibling)
    if (statementAlwaysReturns(node)) return 1;
  return 0;
}

static int statementAlwaysReturns(TreeNode *node) {
  if (node == NULL || node->nodekind != StmtK) return 0;

  switch (node->kind.stmt) {
    case ReturnK:
      return 1;

    case CompoundK:
      return statementListAlwaysReturns(node->child[1]);

    case IfK:
      return node->child[2] != NULL &&
             statementListAlwaysReturns(node->child[1]) &&
             statementListAlwaysReturns(node->child[2]);

    case WhileK:
      return 0;
  }
  return 0;
}

static void analyzeFunction(TreeNode *function) {
  TreeNode *parameter;
  Symbol *symbol = st_lookupExact(function->attr.name, GLOBAL_SCOPE);
  ScopeFrame functionScope;

  if (symbol != NULL && symbol->declaration != function) {
    reportError(function->attr.name, function->lineno);
    return;
  }
  if (symbol == NULL &&
      !st_insert(function->attr.name, GLOBAL_SCOPE, FunctionSymbol,
                 function->type, 0, 0, function->lineno, function)) {
    reportError(function->attr.name, function->lineno);
    return;
  }

  currentFunction = function;
  functionScope.name = function->attr.name;
  functionScope.parent = NULL;
  currentScope = &functionScope;
  nextBlockScope = 0;
  for (parameter = function->child[0]; parameter != NULL;
       parameter = parameter->sibling) {
    registerVariable(parameter, currentScope->name, VariableSymbol);
    if (errorCount) {
      currentScope = NULL;
      return;
    }
  }

  if (function->child[1] != NULL &&
      function->child[1]->kind.stmt == CompoundK)
    analyzeCompound(function->child[1], 1);
  else
    analyzeStatement(function->child[1]);
  if (!errorCount && function->type != Void &&
      !statementListAlwaysReturns(function->child[1]))
    reportError(function->attr.name, function->lineno);
  currentScope = NULL;
}

static void checkMain(TreeNode *program) {
  Symbol *mainSymbol = st_lookupExact("main", GLOBAL_SCOPE);
  TreeNode *last = program;

  while (last != NULL && last->sibling != NULL) last = last->sibling;
  if (mainSymbol == NULL || mainSymbol->kind != FunctionSymbol) {
    reportError("main", mainSymbol == NULL ? 0 : mainSymbol->lineno);
    return;
  }

  if (mainSymbol->type != Void ||
      mainSymbol->declaration->child[0] != NULL) {
    reportError("main", mainSymbol->lineno);
    return;
  }
  if (last != mainSymbol->declaration)
    reportError("main", mainSymbol->lineno);
}

int semanticAnalyze(TreeNode *syntaxTree) {
  TreeNode *declaration;

  errorCount = 0;
  currentScope = NULL;
  currentFunction = NULL;
  st_init();

  for (declaration = syntaxTree; declaration != NULL;
       declaration = declaration->sibling) {
    if (declaration->kind.decl == FunK &&
        strcmp(declaration->attr.name, "main") == 0) {
      if (!st_insert("main", GLOBAL_SCOPE, FunctionSymbol,
                     declaration->type, 0, 0, declaration->lineno,
                     declaration))
        reportError("main", declaration->lineno);
      break;
    }
  }

  for (declaration = syntaxTree; declaration != NULL && !errorCount;
       declaration = declaration->sibling) {
    if (declaration->kind.decl == VarK)
      registerVariable(declaration, GLOBAL_SCOPE, VariableSymbol);
    else if (declaration->kind.decl == FunK)
      analyzeFunction(declaration);
  }

  if (!errorCount) checkMain(syntaxTree);
  return errorCount;
}
