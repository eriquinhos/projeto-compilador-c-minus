#include <limits.h>
#include <stdarg.h>
#include <string.h>
#include "codegen.h"

typedef enum {
  NameOperand,
  IntegerOperand,
  TemporaryOperand,
  VoidOperand
} OperandKind;

typedef struct {
  OperandKind kind;
  const char *name;
  int value;
} Operand;

typedef struct CodegenScope {
  int id;
  TreeNode *parameters;
  TreeNode *declarations;
  struct CodegenScope *parent;
} CodegenScope;

typedef struct {
  FILE *output;
  int nextTemporary;
  int nextLabel;
  int nextScope;
  int failed;
  int failureLine;
  const char *failureReason;
  CodegenScope *scope;
} Codegen;

static void fail(Codegen *codegen, const char *reason, int lineno) {
  if (!codegen->failed) {
    codegen->failureReason = reason;
    codegen->failureLine = lineno;
  }
  codegen->failed = 1;
}

static void emit(Codegen *codegen, const char *format, ...) {
  va_list arguments;

  if (codegen->failed) return;
  va_start(arguments, format);
  if (vfprintf(codegen->output, format, arguments) < 0)
    fail(codegen, "falha ao escrever a saída", 0);
  va_end(arguments);
}

static void emitIdentifierName(Codegen *codegen, const char *name);

static Operand makeOperand(OperandKind kind, const char *name, int value) {
  Operand operand;

  operand.kind = kind;
  operand.name = name;
  operand.value = value;
  return operand;
}

static Operand voidOperand(void) {
  return makeOperand(VoidOperand, NULL, 0);
}

static void emitOperand(Codegen *codegen, Operand operand) {
  switch (operand.kind) {
    case NameOperand:
      emitIdentifierName(codegen, operand.name);
      break;
    case IntegerOperand:
      emit(codegen, "%d", operand.value);
      break;
    case TemporaryOperand:
      emit(codegen, "t%d", operand.value);
      break;
    case VoidOperand:
      fail(codegen, "expressão sem valor usada como operando", 0);
      break;
  }
}

static const char *typeName(ExpType type) {
  return type == Integer ? "int" : "void";
}

static int newTemporary(Codegen *codegen, int lineno) {
  if (codegen->nextTemporary == INT_MAX) {
    fail(codegen, "limite de temporários excedido", lineno);
    return 0;
  }
  return codegen->nextTemporary++;
}

static int newLabel(Codegen *codegen, int lineno) {
  if (codegen->nextLabel == INT_MAX) {
    fail(codegen, "limite de rótulos excedido", lineno);
    return 0;
  }
  return codegen->nextLabel++;
}

static size_t countSiblings(TreeNode *node) {
  size_t count = 0;

  for (; node != NULL; node = node->sibling) count++;
  return count;
}

static int scopeContainsName(TreeNode *declaration, const char *name) {
  for (; declaration != NULL; declaration = declaration->sibling)
    if (declaration->attr.name != NULL &&
        strcmp(declaration->attr.name, name) == 0)
      return 1;
  return 0;
}

static void emitIdentifierName(Codegen *codegen, const char *name) {
  CodegenScope *scope;

  for (scope = codegen->scope; scope != NULL; scope = scope->parent) {
    if (scopeContainsName(scope->parameters, name) ||
        scopeContainsName(scope->declarations, name)) {
      if (scope->id == 0)
        emit(codegen, "local_%s", name);
      else
        emit(codegen, "block%d_%s", scope->id, name);
      return;
    }
  }
  emit(codegen, "%s", name);
}

static Operand generateExpression(Codegen *codegen, TreeNode *node);
static void generateStatement(Codegen *codegen, TreeNode *node);

static Operand generateIdentifier(Codegen *codegen, TreeNode *node) {
  Operand index;
  Operand result;

  if (node->attr.name == NULL) {
    fail(codegen, "identificador sem nome", node->lineno);
    return voidOperand();
  }
  if (node->child[0] == NULL)
    return makeOperand(NameOperand, node->attr.name, 0);

  index = generateExpression(codegen, node->child[0]);
  if (codegen->failed) return voidOperand();

  result = makeOperand(TemporaryOperand, NULL,
                       newTemporary(codegen, node->lineno));
  emit(codegen, "  ");
  emitOperand(codegen, result);
  emit(codegen, " = ");
  emitIdentifierName(codegen, node->attr.name);
  emit(codegen, "[");
  emitOperand(codegen, index);
  emit(codegen, "]\n");
  return result;
}

static const char *operatorName(OpType op) {
  switch (op) {
    case PlusOp: return "+";
    case MinusOp: return "-";
    case TimesOp: return "*";
    case OverOp: return "/";
    case LtOp: return "<";
    case LeOp: return "<=";
    case GtOp: return ">";
    case GeOp: return ">=";
    case EqOp: return "==";
    case NeOp: return "!=";
  }
  return NULL;
}

static Operand generateCall(Codegen *codegen, TreeNode *node) {
  TreeNode *argument;
  Operand value;
  Operand result;
  size_t argumentCount;

  if (node->attr.name == NULL) {
    fail(codegen, "chamada sem nome de função", node->lineno);
    return voidOperand();
  }

  argumentCount = countSiblings(node->child[0]);
  argument = node->child[0];
  while (argument != NULL && !codegen->failed) {
    value = generateExpression(codegen, argument);
    if (codegen->failed) return voidOperand();
    emit(codegen, "  param ");
    emitOperand(codegen, value);
    emit(codegen, "\n");
    argument = argument->sibling;
  }
  if (codegen->failed) return voidOperand();

  if (node->type == Void) {
    emit(codegen, "  call %s, %lu\n", node->attr.name,
         (unsigned long)argumentCount);
    return voidOperand();
  }

  result = makeOperand(TemporaryOperand, NULL,
                       newTemporary(codegen, node->lineno));
  emit(codegen, "  ");
  emitOperand(codegen, result);
  emit(codegen, " = call %s, %lu\n", node->attr.name,
       (unsigned long)argumentCount);
  return result;
}

static Operand generateExpression(Codegen *codegen, TreeNode *node) {
  Operand left;
  Operand right;
  Operand result;
  const char *op;

  if (node == NULL) {
    fail(codegen, "expressão ausente", 0);
    return voidOperand();
  }

  switch (node->kind.exp) {
    case ConstK:
      return makeOperand(IntegerOperand, NULL, node->attr.val);

    case IdK:
      return generateIdentifier(codegen, node);

    case CallK:
      return generateCall(codegen, node);

    case AssignK: {
      TreeNode *variable = node->child[0];
      Operand index;
      int isArrayElement;

      if (variable == NULL || variable->kind.exp != IdK ||
          variable->attr.name == NULL) {
        fail(codegen, "lado esquerdo de atribuição inválido", node->lineno);
        return voidOperand();
      }

      isArrayElement = variable->child[0] != NULL;
      if (isArrayElement) {
        index = generateExpression(codegen, variable->child[0]);
        if (codegen->failed) return voidOperand();
      }

      right = generateExpression(codegen, node->child[1]);
      if (codegen->failed) return voidOperand();

      emit(codegen, "  ");
      emitIdentifierName(codegen, variable->attr.name);
      if (isArrayElement) {
        emit(codegen, "[");
        emitOperand(codegen, index);
        emit(codegen, "]");
      }
      emit(codegen, " = ");
      emitOperand(codegen, right);
      emit(codegen, "\n");
      return right;
    }

    case OpK:
      left = generateExpression(codegen, node->child[0]);
      if (codegen->failed) return voidOperand();
      right = generateExpression(codegen, node->child[1]);
      if (codegen->failed) return voidOperand();
      op = operatorName(node->attr.op);
      if (op == NULL) {
        fail(codegen, "operador não suportado", node->lineno);
        return voidOperand();
      }
      result = makeOperand(TemporaryOperand, NULL,
                           newTemporary(codegen, node->lineno));
      emit(codegen, "  ");
      emitOperand(codegen, result);
      emit(codegen, " = ");
      emitOperand(codegen, left);
      emit(codegen, " %s ", op);
      emitOperand(codegen, right);
      emit(codegen, "\n");
      return result;
  }

  fail(codegen, "nó de expressão não suportado", node->lineno);
  return voidOperand();
}

static void emitVariable(Codegen *codegen, TreeNode *variable,
                         const char *storage, int local) {
  if (variable->attr.name == NULL) {
    fail(codegen, "declaração de variável sem nome", variable->lineno);
    return;
  }

  emit(codegen, "%s %s ", storage, typeName(variable->type));
  if (local)
    emitIdentifierName(codegen, variable->attr.name);
  else
    emit(codegen, "%s", variable->attr.name);
  if (variable->isArray && variable->kind.decl == VarK)
    emit(codegen, "[%d]", variable->arraySize);
  else if (variable->isArray)
    emit(codegen, "[]");
  emit(codegen, "\n");
}

static void generateCompound(Codegen *codegen, TreeNode *node,
                             int functionBody) {
  TreeNode *declaration;
  CodegenScope blockScope;

  if (functionBody) {
    codegen->scope->declarations = node->child[0];
  } else {
    blockScope.parent = codegen->scope;
    if (codegen->nextScope == INT_MAX)
      fail(codegen, "limite de escopos excedido", node->lineno);
    else
      blockScope.id = codegen->nextScope++;
    blockScope.parameters = NULL;
    blockScope.declarations = node->child[0];
    if (!codegen->failed) codegen->scope = &blockScope;
  }

  for (declaration = node->child[0];
       declaration != NULL && !codegen->failed;
       declaration = declaration->sibling) {
    if (declaration->nodekind != DeclK ||
        declaration->kind.decl != VarK) {
      fail(codegen, "declaração local inválida", declaration->lineno);
      break;
    }
    emitVariable(codegen, declaration, "  var", 1);
  }
  if (!codegen->failed) generateStatement(codegen, node->child[1]);
  if (!functionBody) codegen->scope = blockScope.parent;
}

static void generateIf(Codegen *codegen, TreeNode *node) {
  Operand condition = generateExpression(codegen, node->child[0]);
  int elseLabel;
  int endLabel;

  if (codegen->failed) return;
  if (node->child[2] == NULL) {
    endLabel = newLabel(codegen, node->lineno);
    emit(codegen, "  ifFalse ");
    emitOperand(codegen, condition);
    emit(codegen, " goto L%d\n", endLabel);
    generateStatement(codegen, node->child[1]);
    emit(codegen, "L%d:\n", endLabel);
    return;
  }

  elseLabel = newLabel(codegen, node->lineno);
  endLabel = newLabel(codegen, node->lineno);
  emit(codegen, "  ifFalse ");
  emitOperand(codegen, condition);
  emit(codegen, " goto L%d\n", elseLabel);
  generateStatement(codegen, node->child[1]);
  emit(codegen, "  goto L%d\n", endLabel);
  emit(codegen, "L%d:\n", elseLabel);
  generateStatement(codegen, node->child[2]);
  emit(codegen, "L%d:\n", endLabel);
}

static void generateWhile(Codegen *codegen, TreeNode *node) {
  int startLabel = newLabel(codegen, node->lineno);
  int endLabel = newLabel(codegen, node->lineno);
  Operand condition;

  emit(codegen, "L%d:\n", startLabel);
  condition = generateExpression(codegen, node->child[0]);
  if (codegen->failed) return;
  emit(codegen, "  ifFalse ");
  emitOperand(codegen, condition);
  emit(codegen, " goto L%d\n", endLabel);
  generateStatement(codegen, node->child[1]);
  emit(codegen, "  goto L%d\n", startLabel);
  emit(codegen, "L%d:\n", endLabel);
}

static void generateStatement(Codegen *codegen, TreeNode *node) {
  for (; node != NULL && !codegen->failed; node = node->sibling) {
    Operand value;

    if (node->nodekind == ExpK) {
      generateExpression(codegen, node);
      continue;
    }
    if (node->nodekind != StmtK) {
      fail(codegen, "nó de comando inválido", node->lineno);
      return;
    }

    switch (node->kind.stmt) {
      case CompoundK:
        generateCompound(codegen, node, 0);
        break;

      case IfK:
        generateIf(codegen, node);
        break;

      case WhileK:
        generateWhile(codegen, node);
        break;

      case ReturnK:
        if (node->child[0] == NULL) {
          emit(codegen, "  return\n");
          break;
        }
        value = generateExpression(codegen, node->child[0]);
        if (!codegen->failed) {
          emit(codegen, "  return ");
          emitOperand(codegen, value);
          emit(codegen, "\n");
        }
        break;
    }
  }
}

static void generateFunction(Codegen *codegen, TreeNode *function) {
  TreeNode *parameter;
  CodegenScope functionScope;

  if (function->attr.name == NULL) {
    fail(codegen, "função sem nome", function->lineno);
    return;
  }

  emit(codegen, "function %s %s:\n", typeName(function->type),
       function->attr.name);
  functionScope.id = 0;
  functionScope.parameters = function->child[0];
  functionScope.declarations = NULL;
  functionScope.parent = NULL;
  codegen->scope = &functionScope;
  codegen->nextScope = 1;
  for (parameter = function->child[0];
       parameter != NULL && !codegen->failed;
       parameter = parameter->sibling)
    emitVariable(codegen, parameter, "  param", 1);

  if (!codegen->failed && function->child[1] != NULL &&
      function->child[1]->kind.stmt == CompoundK)
    generateCompound(codegen, function->child[1], 1);
  else if (!codegen->failed)
    generateStatement(codegen, function->child[1]);
  emit(codegen, "end function\n\n");
  codegen->scope = NULL;
}

int generateIntermediateCode(FILE *output, TreeNode *syntaxTree) {
  Codegen codegen;
  TreeNode *declaration;

  memset(&codegen, 0, sizeof(codegen));
  codegen.output = output;
  if (output == NULL || syntaxTree == NULL) {
    fprintf(stderr, "ERRO: não foi possível gerar código intermediário.\n");
    return 1;
  }

  emit(&codegen, "TAC: código intermediário de três endereços\n");
  for (declaration = syntaxTree;
       declaration != NULL && !codegen.failed;
       declaration = declaration->sibling) {
    if (declaration->nodekind == DeclK &&
        declaration->kind.decl == VarK)
      emitVariable(&codegen, declaration, "global", 0);
  }
  if (!codegen.failed) emit(&codegen, "\n");

  for (declaration = syntaxTree;
       declaration != NULL && !codegen.failed;
       declaration = declaration->sibling) {
    if (declaration->nodekind == DeclK &&
        declaration->kind.decl == FunK)
      generateFunction(&codegen, declaration);
  }

  if (!codegen.failed && fflush(output) == EOF)
    fail(&codegen, "falha ao escrever a saída", 0);
  if (codegen.failed) {
    if (codegen.failureLine > 0)
      fprintf(stderr, "ERRO: geração de código intermediário falhou na linha %d: %s.\n",
              codegen.failureLine, codegen.failureReason);
    else
      fprintf(stderr, "ERRO: geração de código intermediário falhou: %s.\n",
              codegen.failureReason);
    return 1;
  }
  return 0;
}
