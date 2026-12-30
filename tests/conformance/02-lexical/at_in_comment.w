// rules: lex.token.at lex.src.charset
// kind: check
// flags: --lib
// '@' in comments and literals is text: @ @1 @if
S :: "@ @1 @if"
C :: '@'
