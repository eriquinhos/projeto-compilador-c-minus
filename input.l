%option noyywrap nounput noinput

%{
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "parser.tab.h"

int line_num = 1;
int lexical_error_count = 0;

static int column_num = 1;
static int comment_start_line;

static void trackLocation(void) {
  int i;

  yylloc.first_line = line_num;
  yylloc.first_column = column_num;
  for (i = 0; i < yyleng; i++) {
    yylloc.last_line = line_num;
    yylloc.last_column = column_num;
    if (yytext[i] == '\r') {
      line_num++;
      column_num = 1;
      if (i + 1 < yyleng && yytext[i + 1] == '\n') i++;
    } else if (yytext[i] == '\n') {
      line_num++;
      column_num = 1;
    } else {
      column_num++;
    }
  }
}

#define YY_USER_ACTION trackLocation();

static char *copyLexeme(void) {
  char *copy = (char *)malloc((size_t)yyleng + 1);
  if (copy != NULL) {
    memcpy(copy, yytext, (size_t)yyleng);
    copy[yyleng] = '\0';
  }
  return copy;
}

static void reportLexicalError(const char *message) {
  fprintf(stderr, "ERRO LÉXICO: %s na linha %d\n", message, yylloc.first_line);
  lexical_error_count++;
}

void lexer_reset(void) {
  line_num = 1;
  column_num = 1;
}
%}

DIGIT       [0-9]
NUMBER      {DIGIT}+
IDENTIFIER  [A-Za-z_][A-Za-z0-9_]*

%x COMMENT

%%

"int"           { return INT; }
"void"          { return VOID; }
"if"            { return IF; }
"else"          { return ELSE; }
"while"         { return WHILE; }
"return"        { return RETURN; }

"=="            { return EQ; }
"!="            { return NE; }
"<="            { return LE; }
">="            { return GE; }
"="             { return ASSIGN; }
"<"             { return LT; }
">"             { return GT; }
"+"             { return PLUS; }
"-"             { return MINUS; }
"*"             { return MULTIPLY; }
"/"             { return DIVIDE; }
"("             { return LPAREN; }
")"             { return RPAREN; }
"{"             { return LBRACE; }
"}"             { return RBRACE; }
"["             { return LBRACKET; }
"]"             { return RBRACKET; }
";"             { return SEMICOLON; }
","             { return COMMA; }

"/*"            { comment_start_line = yylloc.first_line; BEGIN(COMMENT); }
<COMMENT>"*/"   { BEGIN(INITIAL); }
<COMMENT>\r\n   { }
<COMMENT>\r|\n  { }
<COMMENT>[^*\r\n]+ { }
<COMMENT>"*"    { }
<COMMENT><<EOF>> {
                  BEGIN(INITIAL);
                  fprintf(stderr, "ERRO LÉXICO: comentário não fechado na linha %d\n",
                          comment_start_line);
                  lexical_error_count++;
                  return YYUNDEF;
                }

{NUMBER}        {
                  char *end;
                  long value;
                  errno = 0;
                  value = strtol(yytext, &end, 10);
                  if (errno == ERANGE || value > INT_MAX || *end != '\0') {
                    reportLexicalError("número inteiro fora do intervalo");
                    return YYUNDEF;
                  }
                  yylval.ival = (int)value;
                  return NUMBER;
                }

{IDENTIFIER}    {
                  yylval.sval = copyLexeme();
                  if (yylval.sval == NULL) {
                    reportLexicalError("memória insuficiente para identificador");
                    return YYUNDEF;
                  }
                  return ID;
                }

[ \t\f\v]+      { }
\r\n|\r|\n      { }

.               {
                  char message[128];
                  snprintf(message, sizeof(message), "caractere inválido \"%s\"", yytext);
                  reportLexicalError(message);
                  return YYUNDEF;
                }

%%
