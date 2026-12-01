:- use_module(library(dcgs)).
:- use_module(library(tabling)).

/* 1. Classic relational rules */
parent(alice, bob).
parent(alice, clara).
parent(bob, dave).
parent(clara, eve).

ancestor(X, Y) :- parent(X, Y).
ancestor(X, Y) :- parent(X, Z), ancestor(Z, Y).

/* 2. Cyclic graph reachability using SLG tabling (terminates on cycles!) */
:- table reachable/2.

edge(a, b).
edge(b, c).
edge(c, a).
edge(c, d).

reachable(X, Y) :- edge(X, Y).
reachable(X, Y) :- edge(X, Z), reachable(Z, Y).

/* 3. Definite Clause Grammar (DCG) producing an arithmetic AST */
expr(Tree) --> term_dcg(T), expr_rest(T, Tree).

expr_rest(Acc, Tree) --> "+", term_dcg(T), expr_rest(add(Acc, T), Tree).
expr_rest(Acc, Acc)  --> [].

term_dcg(Tree) --> factor_dcg(F), term_rest(F, Tree).

term_rest(Acc, Tree) --> "*", factor_dcg(F), term_rest(mul(Acc, F), Tree).
term_rest(Acc, Acc)  --> [].

factor_dcg(num(N)) --> digits_dcg([D | Ds]), { number_chars(N, [D | Ds]) }.
factor_dcg(Tree)   --> "(", expr(Tree), ")".

digits_dcg([D | Ds]) --> digit_dcg(D), digits_rest_dcg(Ds).
digits_rest_dcg([D | Ds]) --> digit_dcg(D), digits_rest_dcg(Ds).
digits_rest_dcg([]) --> [].

digit_dcg(D) --> [D], { char_code(D, C), C >= 0'0, C =< 0'9 }.

parse_expr(StringChars, AST) :-
    once(phrase(expr(AST), StringChars)).
