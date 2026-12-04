"""Tests for the Mojo-backed `material_grammar` Python package and Jupyter magics."""

from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path

import material_grammar as mg
from material_grammar.magic import _execute_magic, split_prolog_cell

REPO_ROOT = Path(__file__).resolve().parent.parent
LONDON_PL = REPO_ROOT / "prolog" / "examples" / "london_underground.pl"


class TestPrologSplitter(unittest.TestCase):
    def test_clauses_and_queries_mixed(self) -> None:
        cell = """
        /* Block comment mentioning ?- fake_query(X). */
        % Line comment with ?- another_fake(Y).
        price(apple, 3.14).
        unpack(T, L) :- T =.. L.

        ?- price(apple, P).
        ?- unpack(foo(a, b),
                  Parts).
        """
        segs = split_prolog_cell(cell)
        self.assertEqual(len(segs), 3)
        self.assertEqual(segs[0][0], "clauses")
        self.assertIn("price(apple, 3.14).", segs[0][1])
        self.assertIn("T =.. L.", segs[0][1])
        self.assertEqual(segs[1], ("query", "price(apple, P)"))
        self.assertEqual(segs[2][0], "query")
        self.assertIn("unpack(foo(a, b),", segs[2][1])

    def test_quoted_dot_and_char_literal(self) -> None:
        cell = """
        msg('hello. world.').
        code(0'.).
        ?- msg(M).
        """
        segs = split_prolog_cell(cell)
        self.assertEqual([k for k, _ in segs], ["clauses", "query"])
        self.assertEqual(segs[1][1], "msg(M)")


class TestBackgroundEngineAndLondonUnderground(unittest.TestCase):
    def setUp(self) -> None:
        mg.reset()

    def test_london_underground_file(self) -> None:
        mg.consult(LONDON_PL)

        direct = mg.query("connected(bond_street, Station, Line)")
        self.assertTrue(direct.succeeded)
        self.assertEqual(
            list(direct),
            [
                {"Station": "oxford_circus", "Line": "central"},
                {"Station": "green_park", "Line": "jubilee"},
            ],
        )
        self.assertIn("<table", direct._repr_html_())
        self.assertIn("oxford_circus", direct._repr_html_())

        self.assertTrue(mg.eval("nearby(bond_street, tottenham_court_road)"))
        self.assertTrue(mg.eval("not_too_far(bond_street, piccadilly_circus)"))
        self.assertFalse(mg.eval("bi_connected(bond_street, charing_cross, _L)"))

        # SLG tabling terminates cleanly
        central = mg.query("bi_connected(X, Y, central)")
        self.assertEqual(len(central), 4)

    def test_lazy_streaming_limit_and_truncation(self) -> None:
        mg.consult_text("nat(0). nat(N) :- nat(M), N is M + 1.", name="nats")
        res = mg.query("nat(X)", limit=5)
        self.assertEqual([r["X"] for r in res], [0, 1, 2, 3, 4])
        self.assertTrue(res.truncated)
        self.assertIn("truncated", res._repr_html_())

    def test_json_input_binding(self) -> None:
        mg.consult(LONDON_PL)
        res = mg.query(
            "bridge:json_get(Input, start, Raw), "
            "bridge:json_string_chars(Raw, Cs), atom_chars(S, Cs), "
            "connected(S, Dest, Line)",
            input={"start": "bond_street"},
        )
        self.assertEqual(len(res), 2)
        self.assertEqual(res[0]["S"], "bond_street")

    def test_ground_query_html_repr(self) -> None:
        mg.consult(LONDON_PL)
        ok = mg.query("nearby(bond_street, oxford_circus)")
        self.assertTrue(ok.succeeded)
        self.assertEqual(repr(ok), "true")
        self.assertIn("true", ok._repr_html_())

        # bond_street -> green_park (jubilee) -> piccadilly_circus (piccadilly) changes lines
        bad = mg.query("nearby(bond_street, piccadilly_circus)")
        self.assertFalse(bad.succeeded)
        self.assertEqual(repr(bad), "false")
        self.assertIn("false", bad._repr_html_())

    def test_prolog_error_is_recoverable(self) -> None:
        with self.assertRaises(mg.PrologError):
            mg.query("X is 1 / 0")
        # Engine remains healthy after an error
        self.assertEqual(mg.query_once("X is 2 + 2"), {"X": 4})

    def test_works_from_arbitrary_cwd(self) -> None:
        prev = os.getcwd()
        try:
            with tempfile.TemporaryDirectory() as tmpdir:
                os.chdir(tmpdir)
                with mg.PrologEngine() as eng:
                    eng.consult(LONDON_PL)
                    self.assertEqual(
                        len(eng.query("connected(bond_street, S, L)")), 2
                    )
        finally:
            os.chdir(prev)


class TestJupyterMagicExecution(unittest.TestCase):
    def setUp(self) -> None:
        mg.reset()

    def test_cell_magic_paste_london_underground_and_query(self) -> None:
        source = LONDON_PL.read_text(encoding="utf-8")
        status = _execute_magic("--reset", source, cell_counter=1)
        self.assertIn("Loaded Prolog clauses", repr(status))

        res = _execute_magic("", "?- connected(bond_street, Station, Line).", cell_counter=2)
        self.assertIsInstance(res, mg.QueryResult)
        self.assertEqual(len(res), 2)

    def test_line_magic_file_out_var_limit_and_minus_operator(self) -> None:
        ns: dict = {"cfg": {"station": "green_park"}}
        _execute_magic(f"-r -f {LONDON_PL}", None, user_ns=ns)

        res = _execute_magic(
            "-n 2 -o routes connected(green_park, Dest, Line)",
            None,
            user_ns=ns,
        )
        self.assertIs(ns["routes"], res)
        self.assertEqual(len(res), 2)
        self.assertTrue(res.truncated)

        # Arithmetic with `-` must not confuse flag parsing
        arith = _execute_magic("X is 10 - 3", None, user_ns=ns)
        self.assertEqual(list(arith), [{"X": 7}])

        # Python dict passed via `-i`
        from_py = _execute_magic(
            "-i cfg bridge:json_get(Input, station, Raw), "
            "bridge:json_string_chars(Raw, Cs), atom_chars(S, Cs), "
            "connected(S, Dest, Line)",
            None,
            user_ns=ns,
        )
        self.assertEqual(len(from_py), 3)

    def test_multi_query_cell_displays_each_result(self) -> None:
        displayed: list = []
        _execute_magic(
            "-r",
            """
            parent(tom, bob).
            parent(bob, ann).
            grandparent(X, Z) :- parent(X, Y), parent(Y, Z).
            ?- parent(tom, C).
            ?- grandparent(tom, G).
            """,
            display_fn=displayed.append,
            cell_counter=1,
        )
        self.assertEqual(len(displayed), 2)
        self.assertEqual(list(displayed[0]), [{"C": "bob"}])
        self.assertEqual(list(displayed[1]), [{"G": "ann"}])


if __name__ == "__main__":
    unittest.main()
