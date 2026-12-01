/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   Mojo <-> Trealla Prolog JSON Bridge Harness (prolog/bridge.pl)
   Provides safe goal execution via catch/3 and standardized JSON envelopes
   using Trealla's built-in library(json).
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

:- module(bridge, [
    run_json/2,
    json_chars/2,
    json_decode/2,
    json_get/3,
    json_string_chars/2,
    term_to_json/2,
    bridge_run_once/1,
    bridge_query_all/1,
    bridge_query_all_with_json/2,
    bridge_query_stream/1,
    bridge_query_stream_with_json/2
]).

:- use_module(library(dcgs)).
:- use_module(library(json), [json_chars//1 as dcg_json_chars]).
:- use_module(library(lists)).

/* Deterministic predicate wrapper around library(json)'s json_chars//1 DCG */
json_chars(JsonTerm, Chars) :-
    once(phrase(dcg_json_chars(JsonTerm), Chars)).

/* Milestone 2 core entrypoint: execute Goal safely and emit JSON envelope */
run_json(Goal, Template) :-
    catch(
        (   user:call(Goal)
        ->  term_to_json(Template, JsonVal),
            emit_ok_envelope(JsonVal)
        ;   emit_fail_envelope
        ),
        Err,
        emit_error_envelope(Err)
    ).

/* Single-solution goal string execution with automatic variable extraction */
bridge_run_once(GoalChars) :-
    catch(
        (   parse_goal_chars(GoalChars, Goal, Vars),
            (   user:call(Goal)
            ->  vars_to_json(Vars, SolJson),
                emit_ok_envelope(SolJson)
            ;   emit_fail_envelope
            )
        ),
        Err,
        emit_error_envelope(Err)
    ).

/* Batch execution via findall/3 -> {"status":"ok","result":[...]} */
bridge_query_all(GoalChars) :-
    catch(
        (   parse_goal_chars(GoalChars, Goal, Vars),
            findall(SolJson, (user:call(Goal), vars_to_json(Vars, SolJson)), Solutions),
            emit_ok_envelope(list(Solutions))
        ),
        Err,
        emit_error_envelope(Err)
    ).

/* Batch execution with safe JSON payload bound to variable 'Input' */
bridge_query_all_with_json(GoalChars, InputJsonChars) :-
    catch(
        (   decode_input_or_throw(InputJsonChars, InputVal),
            parse_goal_chars(GoalChars, Goal, Vars0),
            bind_input_var(Vars0, InputVal, Vars),
            findall(SolJson, (user:call(Goal), vars_to_json(Vars, SolJson)), Solutions),
            emit_ok_envelope(list(Solutions))
        ),
        Err,
        emit_error_envelope(Err)
    ).

/* Stateful streaming execution: emits one JSON envelope per backtracking step */
bridge_query_stream(GoalChars) :-
    catch(
        (   parse_goal_chars(GoalChars, Goal, Vars),
            user:call(Goal),
            vars_to_json(Vars, SolJson),
            emit_ok_envelope(SolJson)
        ),
        Err,
        (   emit_error_envelope(Err),
            !
        )
    ).

/* Stateful streaming execution with safe JSON payload bound to variable 'Input' */
bridge_query_stream_with_json(GoalChars, InputJsonChars) :-
    catch(
        (   decode_input_or_throw(InputJsonChars, InputVal),
            parse_goal_chars(GoalChars, Goal, Vars0),
            bind_input_var(Vars0, InputVal, Vars),
            user:call(Goal),
            vars_to_json(Vars, SolJson),
            emit_ok_envelope(SolJson)
        ),
        Err,
        (   emit_error_envelope(Err),
            !
        )
    ).

/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   Goal Parsing (in module 'user' so user operators like CLP(Z) are visible)
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

parse_goal_chars(GoalChars, Goal, FilteredVars) :-
    append(GoalChars, "\n.", Normalized),
    user:read_term_from_chars_(Goal, [variable_names(Vars)], Normalized, Rest),
    (   Goal == end_of_file
    ->  throw(error(syntax_error(empty_goal), parse_goal_chars/3))
    ;   true
    ),
    check_no_extra_terms(Rest),
    filter_public_vars(Vars, FilteredVars).

check_no_extra_terms([]) :- !.
check_no_extra_terms(['.']) :- !.
check_no_extra_terms(Rest) :-
    (   append(UserRest, ['.'], Rest)
    ->  true
    ;   UserRest = Rest
    ),
    user:read_term_from_chars(UserRest, Next, []),
    (   Next == end_of_file
    ->  true
    ;   throw(error(syntax_error(unexpected_trailing_tokens), parse_goal_chars/3))
    ).

filter_public_vars([], []).
filter_public_vars([Name=Var | Rest], Out) :-
    atom_chars(Name, Cs),
    (   Cs = ['_' | _]
    ->  filter_public_vars(Rest, Out)
    ;   Out = [Name=Var | OutRest],
        filter_public_vars(Rest, OutRest)
    ).

bind_input_var([], _, []).
bind_input_var([Name=Var | Rest], InputVal, Out) :-
    (   Name == 'Input'
    ->  Var = InputVal,
        bind_input_var(Rest, InputVal, Out)
    ;   Out = [Name=Var | OutRest],
        bind_input_var(Rest, InputVal, OutRest)
    ).

/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   JSON Decoding & Lookup Helpers (Mojo -> Prolog)
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

decode_input_or_throw(InputJsonChars, Decoded) :-
    (   json_decode(InputJsonChars, Decoded0)
    ->  Decoded = Decoded0
    ;   throw(error(syntax_error(invalid_json), json_decode/2))
    ).

json_decode(JsonChars, Decoded) :-
    json_chars(Raw, JsonChars),
    raw_json_to_prolog(Raw, Decoded).

raw_json_to_prolog(null, null).
raw_json_to_prolog(boolean(B), boolean(B)).
raw_json_to_prolog(number(N), N).
raw_json_to_prolog(string(Cs), string(Cs)).
raw_json_to_prolog(list(Items), PrologItems) :-
    map_raw_json_list(Items, PrologItems).
raw_json_to_prolog(pairs(Pairs), pairs(DecodedPairs)) :-
    map_raw_json_pairs(Pairs, DecodedPairs).

map_raw_json_list([], []).
map_raw_json_list([X | Xs], [Y | Ys]) :-
    raw_json_to_prolog(X, Y),
    map_raw_json_list(Xs, Ys).

map_raw_json_pairs([], []).
map_raw_json_pairs([string(K)-V | Rest], [string(K)-DV | DRest]) :-
    raw_json_to_prolog(V, DV),
    map_raw_json_pairs(Rest, DRest).

/* Ergonomic lookup on decoded JSON objects (accepts atom or char-list keys) */
json_get(pairs(Pairs), Key, Value) :-
    normalize_key_chars(Key, KeyChars),
    member(string(KeyChars)-Value, Pairs).

json_string_chars(string(Cs), Cs).

normalize_key_chars(Key, KeyChars) :-
    (   var(Key)
    ->  Key = KeyChars
    ;   Key == []
    ->  KeyChars = []
    ;   atom(Key)
    ->  atom_chars(Key, KeyChars)
    ;   Key = string(Cs)
    ->  KeyChars = Cs
    ;   KeyChars = Key
    ).

/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   Prolog Term -> library(json) Serialization
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

vars_to_json(Vars, pairs(Pairs)) :-
    vars_to_pairs(Vars, Pairs).

vars_to_pairs([], []).
vars_to_pairs([Name=Val | Rest], [string(NameChars)-JsonVal | PairsRest]) :-
    atom_chars(Name, NameChars),
    term_to_json(Val, JsonVal),
    vars_to_pairs(Rest, PairsRest).

term_to_json(Term, Json) :-
    (   var(Term)
    ->  Json = null
    ;   Term == null
    ->  Json = null
    ;   Term == '@null'
    ->  Json = null
    ;   Term == []
    ->  Json = list([])
    ;   Term == {}
    ->  Json = pairs([])
    ;   number(Term)
    ->  Json = number(Term)
    ;   atom(Term)
    ->  atom_chars(Term, Cs),
        Json = string(Cs)
    ;   Term = @(Special), atom(Special)
    ->  special_to_json(Special, Json)
    ;   Term = boolean(B), (B == true ; B == false)
    ->  Json = boolean(B)
    ;   Term = number(N), number(N)
    ->  Json = number(N)
    ;   Term = string(S)
    ->  string_arg_to_json(S, Json)
    ;   Term = list(Items), is_proper_list(Items)
    ->  terms_to_json_list(Items, JsonItems),
        Json = list(JsonItems)
    ;   Term = pairs(Pairs), is_proper_list(Pairs)
    ->  pairs_to_json(Pairs, JsonPairs),
        Json = pairs(JsonPairs)
    ;   Term = {Body}
    ->  curly_body_to_pairs(Body, JsonPairs),
        Json = pairs(JsonPairs)
    ;   is_proper_list(Term)
    ->  terms_to_json_list(Term, JsonItems),
        Json = list(JsonItems)
    ;   Term =.. [Functor | Args],
        atom_chars(Functor, FCs),
        terms_to_json_list(Args, JsonArgs),
        Json = pairs([string("functor")-string(FCs), string("args")-list(JsonArgs)])
    ).

special_to_json(true, boolean(true)) :- !.
special_to_json(false, boolean(false)) :- !.
special_to_json(null, null) :- !.
special_to_json(Other, string(Cs)) :-
    atom_chars(Other, Cs).

string_arg_to_json(S, Json) :-
    (   var(S)
    ->  Json = null
    ;   S == []
    ->  Json = string("")
    ;   atom(S)
    ->  atom_chars(S, Cs),
        Json = string(Cs)
    ;   Json = string(S)
    ).

terms_to_json_list([], []).
terms_to_json_list([X | Xs], [JX | JXs]) :-
    term_to_json(X, JX),
    terms_to_json_list(Xs, JXs).

pairs_to_json([], []).
pairs_to_json([Pair | Rest], [string(KeyCs)-JsonVal | JsonRest]) :-
    pair_key_val(Pair, KeyCs, Val),
    term_to_json(Val, JsonVal),
    pairs_to_json(Rest, JsonRest).

pair_key_val(string(K)-V, KeyCs, V) :- !,
    normalize_key_chars(K, KeyCs).
pair_key_val(K-V, KeyCs, V) :- !,
    normalize_key_chars(K, KeyCs).
pair_key_val(K:V, KeyCs, V) :- !,
    normalize_key_chars(K, KeyCs).

curly_body_to_pairs((A, B), AllPairs) :- !,
    curly_body_to_pairs(A, Left),
    curly_body_to_pairs(B, Right),
    append(Left, Right, AllPairs).
curly_body_to_pairs(Pair, [string(KeyCs)-JsonVal]) :-
    pair_key_val(Pair, KeyCs, Val),
    term_to_json(Val, JsonVal).

is_proper_list(L) :-
    '$skip_max_list'(_, _, L, Tail),
    Tail == [].

/* - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
   Standardized Envelope Emitters
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - */

emit_ok_envelope(JsonVal) :-
    emit_json(pairs([string("status")-string("ok"), string("result")-JsonVal])).

emit_fail_envelope :-
    emit_json(pairs([string("status")-string("fail")])).

emit_error_envelope(Err) :-
    write_term_to_chars(Err, [quoted(true), numbervars(true)], ErrChars),
    emit_json(pairs([string("status")-string("error"), string("error")-string(ErrChars)])).

emit_json(JsonTerm) :-
    json_chars(JsonTerm, OutChars),
    format("~s", [OutChars]).
