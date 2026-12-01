"""Comprehensive Mojo unit test suite for TreallaEngine & JSON Bridge."""

from std.testing import (
    TestSuite,
    assert_equal,
    assert_false,
    assert_raises,
    assert_true,
)
from trealla import TreallaEngine, escape_prolog_string, parse_envelope


def test_eval_boolean_and_isolation() raises:
    var eng1 = TreallaEngine()
    var eng2 = TreallaEngine()

    assert_true(eng1.eval("true."))
    assert_true(eng1.eval("X is 6 * 7, X =:= 42"))
    assert_false(eng1.eval("fail."))
    assert_false(eng1.eval("X is 6 * 7, X =:= 43"))

    # Two engines in the same process keep isolated dynamic databases
    assert_true(eng1.eval("assertz(local_fact(only_in_one))."))
    assert_true(eng1.eval("local_fact(only_in_one)."))
    assert_false(eng2.eval("catch(local_fact(_), _, fail)."))


def test_run_json_envelopes() raises:
    var eng = TreallaEngine()

    # 1. Success envelope
    var ok_raw = eng.run_json("X is 20 + 22", "X")
    assert_equal(ok_raw, '{"status":"ok","result":42}')
    var ok_env = parse_envelope(ok_raw)
    assert_true(ok_env.is_ok())
    assert_equal(ok_env.result_json, "42")

    # 2. Failure envelope
    var fail_raw = eng.run_json("member(z, [a, b, c])", "z")
    assert_equal(fail_raw, '{"status":"fail"}')
    var fail_env = parse_envelope(fail_raw)
    assert_true(fail_env.is_fail())

    # 3. ISO Exception envelope
    var err_raw = eng.run_json("X is 1 / 0", "X")
    var err_env = parse_envelope(err_raw)
    assert_true(err_env.is_error())
    assert_true("zero_divisor" in err_env.error_message)


def test_query_once_and_batch_query_all() raises:
    var eng = TreallaEngine()

    var first = eng.query_once("member(X, [10, 20, 30]), Y is X + 1")
    assert_true(Bool(first))
    assert_equal(first.value(), '{"X":10,"Y":11}')

    var none_res = eng.query_once("member(99, [10, 20, 30])")
    assert_false(Bool(none_res))

    # Batch findall/3 without trailing period, with trailing period, and with comments
    var batch1 = eng.query_all("member(X, [1, 2, 3])")
    assert_equal(batch1, '[{"X":1},{"X":2},{"X":3}]')

    var batch2 = eng.query_all("member(_Tmp, [2, 5]), Sq is _Tmp * _Tmp. % sq")
    assert_equal(batch2, '[{"Sq":4},{"Sq":25}]')

    # Empty result set produces empty JSON array
    var empty_batch = eng.query_all("member(X, [])")
    assert_equal(empty_batch, "[]")


def test_consult_tabling_and_dcg_ast() raises:
    var eng = TreallaEngine()
    eng.consult("prolog/examples/knowledge.pl")

    # Relational ancestor query
    var ancestors = eng.query_all("ancestor(alice, Descendant)")
    assert_equal(
        ancestors,
        '[{"Descendant":"bob"},{"Descendant":"clara"},{"Descendant":"dave"},{"Descendant":"eve"}]',
    )

    # SLG tabling terminates cleanly over cyclic graph a -> b -> c -> a, c -> d
    var reach = eng.query_all("reachable(a, Node)")
    assert_true('"Node":"d"' in reach)
    assert_true('"Node":"a"' in reach)

    # DCG parses "2+3*4" into compound AST serialized as JSON
    var ast = eng.query_all('parse_expr("2+3*4", AST)')
    assert_equal(
        ast,
        '[{"AST":{"functor":"add","args":[{"functor":"num","args":[2]},{"functor":"mul","args":[{"functor":"num","args":[3]},{"functor":"num","args":[4]}]}]}}]',
    )

    # Consulting nonexistent file raises Error
    with assert_raises():
        eng.consult("prolog/examples/does_not_exist.pl")


def test_clpz_constraint_solving() raises:
    var eng = TreallaEngine()
    eng.use_module("clpz")

    var solutions = eng.query_all(
        "X in 1..9, Y in 1..9, X #< Y, X + Y #= 10, X * Y #= 21, label([X, Y])"
    )
    assert_equal(solutions, '[{"X":3,"Y":7}]')

    # Classic 4-Queens via CLP(Z)
    eng.consult_text(
        """
        n_queens(N, Qs) :-
            length(Qs, N),
            Qs ins 1..N,
            safe_queens(Qs),
            label(Qs).

        safe_queens([]).
        safe_queens([Q|Qs]) :-
            safe_queens(Qs, Q, 1),
            safe_queens(Qs).

        safe_queens([], _, _).
        safe_queens([Q|Qs], Q0, D0) :-
            Q0 #\\= Q,
            abs(Q0 - Q) #\\= D0,
            D1 #= D0 + 1,
            safe_queens(Qs, Q0, D1).
        """,
        "queens",
    )
    var queens_4 = eng.query_all("n_queens(4, Qs)")
    assert_equal(queens_4, '[{"Qs":[2,4,1,3]},{"Qs":[3,1,4,2]}]')


def test_streaming_query_iter_and_early_break_cleanup() raises:
    var eng = TreallaEngine()

    # 1. Exhaustive lazy iteration
    var items = List[String]()
    for sol in eng.query_iter("append(Left, Right, [a, b])"):
        items.append(sol)
    assert_equal(len(items), 3)
    assert_equal(items[0], '{"Left":[],"Right":["a","b"]}')
    assert_equal(items[1], '{"Left":["a"],"Right":["b"]}')
    assert_equal(items[2], '{"Left":["a","b"],"Right":[]}')

    # 2. Zero-solution streaming query
    var empty_count = 0
    for _ in eng.query_iter("member(X, [])"):
        empty_count += 1
    assert_equal(empty_count, 0)

    # 3. Early break on huge/unbounded generator without evaluating remaining 9,999,997 states
    var taken = List[String]()
    for sol in eng.query_iter("between(1, 10000000, N)"):
        taken.append(sol)
        if len(taken) == 3:
            break
    assert_equal(len(taken), 3)
    assert_equal(taken[0], '{"N":1}')
    assert_equal(taken[1], '{"N":2}')
    assert_equal(taken[2], '{"N":3}')

    # Engine remains healthy immediately after early break
    assert_equal(eng.query_all("X is 99 + 1"), '[{"X":100}]')


def test_json_input_injection_safety_and_unicode() raises:
    var eng = TreallaEngine()

    # Hostile payload with quotes, parens, periods, Prolog comments, escapes, and UTF-8
    var payload = String(
        '{"speaker":"O\'Reilly); halt. % \\"\\\\","greeting":"こんにちは 🌍","scores":[10,25,30]}'
    )

    var res = eng.query_all_with_json(
        "json_get(Input, speaker, Speaker), json_get(Input, greeting, Greeting), json_get(Input, scores, Scores), member(S, Scores), S > 15",
        payload,
    )
    assert_true("O'Reilly); halt." in res)
    assert_true("こんにちは 🌍" in res)
    assert_true('"S":25' in res)
    assert_true('"S":30' in res)

    # Streaming mode with JSON input
    var count = 0
    for _ in eng.query_iter_with_json(
        "json_get(Input, scores, Scores), member(S, Scores)", payload
    ):
        count += 1
    assert_equal(count, 3)


def test_error_handling_and_deterministic_teardown() raises:
    var eng = TreallaEngine()
    assert_true(eng.live_allocated_bytes() > 0)

    # Division by zero
    with assert_raises(contains="zero_divisor"):
        _ = eng.query_all("X is 1 / 0")

    # Instantiation error
    with assert_raises(contains="instantiation_error"):
        _ = eng.query_all("X is _Unbound + 1")

    # Syntax error in goal string
    with assert_raises(contains="syntax_error"):
        _ = eng.query_all("foo((.")

    # Multi-term trailing garbage rejected
    with assert_raises(contains="syntax_error"):
        _ = eng.query_all("X = 1. Y = 2.")

    # Streaming query syntax/runtime error on open
    with assert_raises(contains="zero_divisor"):
        _ = eng.query_iter("X is 10 / 0")

    # Mid-stream runtime error on second branch via next_solution()
    var it = eng.query_iter("(X = 1 ; X is 1 / 0)")
    var first = it.next_solution()
    assert_true(Bool(first))
    assert_equal(first.value(), '{"X":1}')
    with assert_raises(contains="zero_divisor"):
        _ = it.next_solution()

    # Embedded NUL byte rejected before FFI boundary
    var nul_bytes: List[UInt8] = [UInt8(ord("a")), 0, UInt8(ord("b"))]
    var nul_str = String(unsafe_from_utf8=nul_bytes)
    with assert_raises(contains="NUL"):
        _ = escape_prolog_string(nul_str)

    eng.close()
    assert_equal(eng.live_allocated_bytes(), 0)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
