%code requires {
  #include "ast.h"
}

%{
  #include <stdlib.h>
  #include <stdio.h>
  #include <string.h>
  #include "semantic.h"
  #include "symtab.h"

  int yylex(void);
  void lexer_reset(void);
  void yyerror(const char *s);
  extern int line_num;
  extern int lexical_error_count;
  extern char *yytext;

  typedef struct yy_buffer_state *YY_BUFFER_STATE;
  YY_BUFFER_STATE yy_scan_string(const char *text);
  void yy_delete_buffer(YY_BUFFER_STATE buffer);

  static char *readSource(void) {
    size_t capacity = 4096;
    size_t length = 0;
    int character;
    char *source = (char *)malloc(capacity);

    if (source == NULL) {
      fprintf(stderr, "ERRO: memória insuficiente\n");
      return NULL;
    }

    while ((character = getchar()) != EOF) {
      if (length + 1 >= capacity) {
        char *larger;
        capacity *= 2;
        larger = (char *)realloc(source, capacity);
        if (larger == NULL) {
          free(source);
          fprintf(stderr, "ERRO: memória insuficiente\n");
          return NULL;
        }
        source = larger;
      }
      source[length++] = (char)character;
    }
    if (ferror(stdin)) {
      free(source);
      perror("ERRO: leitura da entrada");
      return NULL;
    }
    source[length] = '\0';
    return source;
  }

%}

%code {
  static TreeNode *savedTree;  // raiz da árvore sintática

  static int checkLexicalErrors(const char *source) {
    YY_BUFFER_STATE buffer = yy_scan_string(source);
    int token;

    lexical_error_count = 0;
    lexer_reset();
    while ((token = yylex()) != 0)
      if (token == ID) free(yylval.sval);
    yy_delete_buffer(buffer);
    return lexical_error_count;
  }

  /* Cria o nó binário usado por operadores aritméticos e relacionais */
  static TreeNode *newOpNode(TreeNode *left, OpType op, TreeNode *right, int lineno) {
    TreeNode *t = newExpNode(OpK, lineno);
    t->child[0] = left;
    t->child[1] = right;
    t->attr.op = op;
    return t;
  }
}

%locations
%expect 1

%union {
  int ival;
  char *sval;
  TreeNode *node;
  OpType op;
  ExpType type;
}

%token INT VOID IF ELSE WHILE RETURN
%token LPAREN RPAREN LBRACE RBRACE LBRACKET RBRACKET
%token SEMICOLON COMMA
%token ASSIGN PLUS MINUS MULTIPLY DIVIDE
%token LT LE GT GE EQ NE
%token <ival> NUMBER
%token <sval> ID

%type <type> tipo_especificador
%type <op> relacional soma mult
%type <node> declaracao_lista declaracao var_declaracao fun_declaracao
%type <node> params param_lista param composto_decl local_declaracoes statement_lista
%type <node> statement expressao_decl selecao_decl iteracao_decl retorno_decl
%type <node> expressao var simples_expressao soma_expressao termo fator ativacao
%type <node> args arg_lista

%start programa

%%
programa:
  declaracao_lista { savedTree = $1; }
;

declaracao_lista:
  declaracao_lista declaracao { $$ = appendSibling($1, $2); }
  | declaracao
;

declaracao:
  var_declaracao
  | fun_declaracao
;

var_declaracao:
  tipo_especificador ID SEMICOLON {
    $$ = newDeclNode(VarK, @2.first_line);
    $$->type = $1;
    $$->attr.name = $2;
  }
  | tipo_especificador ID LBRACKET NUMBER RBRACKET SEMICOLON {
    $$ = newDeclNode(VarK, @2.first_line);
    $$->type = $1;
    $$->attr.name = $2;
    $$->isArray = 1;
    $$->arraySize = $4;
  }
;

tipo_especificador:
  INT { $$ = Integer; }
  | VOID { $$ = Void; }
;

fun_declaracao:
  tipo_especificador ID LPAREN params RPAREN composto_decl {
    $$ = newDeclNode(FunK, @2.first_line);
    $$->type = $1;
    $$->attr.name = $2;
    $$->child[0] = $4;
    $$->child[1] = $6;
  }
;

params:
  param_lista
  | VOID { $$ = NULL; }
 ;
 
 param_lista:
  param_lista COMMA param { $$ = appendSibling($1, $3); }
  | param
;

param:
  tipo_especificador ID {
    $$ = newDeclNode(ParamK, @2.first_line);
    $$->type = $1;
    $$->attr.name = $2;
  }
  | tipo_especificador ID LBRACKET RBRACKET {
    $$ = newDeclNode(ParamK, @2.first_line);
    $$->type = $1;
    $$->attr.name = $2;
    $$->isArray = 1;
  }
;

composto_decl:
  LBRACE local_declaracoes statement_lista RBRACE {
    $$ = newStmtNode(CompoundK, @1.first_line);
    $$->child[0] = $2;
    $$->child[1] = $3;
  }
;

local_declaracoes:
  local_declaracoes var_declaracao { $$ = appendSibling($1, $2); }
  | %empty { $$ = NULL; }
;

statement_lista:
  statement_lista statement { $$ = appendSibling($1, $2); }
  | %empty { $$ = NULL; }
;

statement:
  expressao_decl
  | composto_decl
  | selecao_decl
  | iteracao_decl
  | retorno_decl
;

expressao_decl:
  expressao SEMICOLON { $$ = $1; }
  | SEMICOLON { $$ = NULL; }
;

selecao_decl:
  IF LPAREN expressao RPAREN statement {
    $$ = newStmtNode(IfK, @1.first_line);
    $$->child[0] = $3;
    $$->child[1] = $5;
  }
  | IF LPAREN expressao RPAREN statement ELSE statement {
    $$ = newStmtNode(IfK, @1.first_line);
    $$->child[0] = $3;
    $$->child[1] = $5;
    $$->child[2] = $7;
  }
;
iteracao_decl:
  WHILE LPAREN expressao RPAREN statement {
    $$ = newStmtNode(WhileK, @1.first_line);
    $$->child[0] = $3;
    $$->child[1] = $5;
  }
;

retorno_decl:
  RETURN SEMICOLON { $$ = newStmtNode(ReturnK, @1.first_line); }
  | RETURN expressao SEMICOLON {
    $$ = newStmtNode(ReturnK, @1.first_line);
    $$->child[0] = $2;
  }
;

expressao:
  var ASSIGN expressao {
    $$ = newExpNode(AssignK, @2.first_line);
    $$->child[0] = $1;
    $$->child[1] = $3;
  }
  | simples_expressao
;

var:
  ID {
    $$ = newExpNode(IdK, @1.first_line);
    $$->attr.name = $1;
  }
  | ID LBRACKET expressao RBRACKET {
    $$ = newExpNode(IdK, @1.first_line);
    $$->attr.name = $1;
    $$->child[0] = $3;
  }
;

simples_expressao:
  soma_expressao relacional soma_expressao { $$ = newOpNode($1, $2, $3, @2.first_line); }
  | soma_expressao
;

relacional:
  LT { $$ = LtOp; }
  | LE { $$ = LeOp; }
  | GT { $$ = GtOp; }
  | GE { $$ = GeOp; }
  | EQ { $$ = EqOp; }
  | NE { $$ = NeOp; }
;

soma_expressao:
  soma_expressao soma termo { $$ = newOpNode($1, $2, $3, @2.first_line); }
  | termo
;

soma:
  PLUS { $$ = PlusOp; }
  | MINUS { $$ = MinusOp; }
;

termo:
  termo mult fator { $$ = newOpNode($1, $2, $3, @2.first_line); }
  | fator
;

mult:
  MULTIPLY { $$ = TimesOp; }
  | DIVIDE { $$ = OverOp; }
;

fator:
  LPAREN expressao RPAREN { $$ = $2; }
  | var
  | ativacao
  | NUMBER {
    $$ = newExpNode(ConstK, @1.first_line);
    $$->attr.val = $1;
  }
;

ativacao:
  ID LPAREN args RPAREN {
    $$ = newExpNode(CallK, @1.first_line);
    $$->attr.name = $1;
    $$->child[0] = $3;
  }
;

args:
  arg_lista
  | %empty { $$ = NULL; }
;

arg_lista:
  arg_lista COMMA expressao { $$ = appendSibling($1, $3); }
  | expressao
;

%%
#include "codegen.h"

void yyerror(const char *s) {
  fprintf(stderr, "ERRO SINTÁTICO: %s LINHA: %d (%s)\n",
          yychar == YYEOF ? "fim de arquivo" : yytext, line_num, s);
}

int main(void) {
  char *source = readSource();
  YY_BUFFER_STATE buffer;
  int resultado;

  if (source == NULL) return 1;
  if (checkLexicalErrors(source) != 0) {
    free(source);
    return 1;
  }

  lexer_reset();
  buffer = yy_scan_string(source);
  resultado = yyparse();
  yy_delete_buffer(buffer);
  free(source);

  if (resultado == 0) {
    int semanticErrors = semanticAnalyze(savedTree);
    int codegenResult;

    printf("Análise sintática concluída.\n\n");
    printSymTab(stdout);
    printf("\nÁrvore sintática:\n");
    printTree(stdout, savedTree);
    if (semanticErrors != 0) return 1;
    putchar('\n');
    codegenResult = generateIntermediateCode(stdout, savedTree);
    if (codegenResult != 0) return codegenResult;
    printf("\nCompilação concluída sem erros.\n");
    return 0;
  }

  return resultado;
}