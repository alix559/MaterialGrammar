/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   London Underground — Simply Logical, Chapter 1.0
   https://book.simply-logical.space/src/text/1_part_i/1.0.html
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

:- use_module(library(tabling)).

/* 11 direct-connection facts: connected(From, To, Line) */
connected(bond_street, oxford_circus, central).
connected(oxford_circus, tottenham_court_road, central).
connected(bond_street, green_park, jubilee).
connected(green_park, charing_cross, jubilee).
connected(green_park, piccadilly_circus, piccadilly).
connected(piccadilly_circus, leicester_square, piccadilly).
connected(green_park, oxford_circus, victoria).
connected(oxford_circus, piccadilly_circus, bakerloo).
connected(piccadilly_circus, charing_cross, bakerloo).
connected(tottenham_court_road, leicester_square, northern).
connected(leicester_square, charing_cross, northern).

/* nearby/2: same line, at most one station in between */
nearby(X, Y) :- connected(X, Y, _L).
nearby(X, Y) :- connected(X, Z, L), connected(Z, Y, L).

/* Exercise 1.1 — not_too_far/2:
   same OR different line, at most one station in between */
not_too_far(X, Y) :- connected(X, Y, _L).
not_too_far(X, Y) :- connected(X, Z, _L1), connected(Z, Y, _L2).

/* Bonus (Chapter 1.0 Tip): bidirectional connections WITHOUT infinite loops!
   Standard Prolog loops forever on `connected(Y,X,L) :- connected(X,Y,L)`,
   but Trealla's SLG tabling (`:- table ...`) memoizes answers and terminates! */
:- table bi_connected/3.

bi_connected(X, Y, L) :- connected(X, Y, L).
bi_connected(Y, X, L) :- bi_connected(X, Y, L).
