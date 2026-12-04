"""MaterialGrammar: Trealla Prolog embedded via Mojo, packaged for Python & Jupyter.

Quick start in Jupyter:
    %load_ext material_grammar   # or simply `import material_grammar`

    %%prolog
    :- use_module(library(tabling)).
    connected(bond_street, oxford_circus, central).
    ?- connected(bond_street, Station, Line).

Quick start in Python:
    import material_grammar as mg
    mg.consult("prolog/examples/london_underground.pl")
    mg.query("connected(bond_street, Station, Line)")
"""

from __future__ import annotations

from pathlib import Path
from typing import Any, Iterator

from .engine import (
    _UNSET,
    PrologEngine,
    PrologError,
    QueryResult,
    get_engine,
    reset,
)
from .magic import load_ipython_extension, register_magics, split_prolog_cell

__version__ = "0.1.0"

__all__ = [
    "PrologEngine",
    "PrologError",
    "QueryResult",
    "__version__",
    "consult",
    "consult_text",
    "eval",
    "get_engine",
    "load",
    "load_ipython_extension",
    "prove",
    "query",
    "query_all",
    "query_iter",
    "query_once",
    "register_magics",
    "reset",
    "split_prolog_cell",
    "use_module",
]


def consult(path: str | Path) -> None:
    """Consult a `.pl` file into the background Prolog engine."""
    get_engine().consult(path)


def consult_text(source: str, name: str = "inline") -> None:
    """Load Prolog clauses/directives from a string into the background engine."""
    get_engine().consult_text(source, name=name)


def load(source: str, name: str = "inline") -> None:
    """Alias for `consult_text(source, name=...)`."""
    get_engine().consult_text(source, name=name)


def use_module(library_name: str) -> None:
    """Import a Trealla standard library module into the background engine."""
    get_engine().use_module(library_name)


def eval(goal: str) -> bool:
    """Evaluate a one-shot boolean Prolog goal in the background engine."""
    return get_engine().eval(goal)


def prove(goal: str) -> bool:
    """Alias for `eval(goal)` (avoids shadowing Python's built-in `eval`)."""
    return get_engine().eval(goal)


def query_once(goal: str) -> dict[str, Any] | None:
    """Return the first solution dict for `goal`, or `None` if it fails."""
    return get_engine().query_once(goal)


def query_all(goal: str, *, input: Any = _UNSET) -> QueryResult:
    """Collect all solutions for `goal` in batch mode."""
    return get_engine().query_all(goal, input=input)


def query_iter(goal: str, *, input: Any = _UNSET) -> Iterator[dict[str, Any]]:
    """Lazily stream solutions for `goal` one backtracking step at a time."""
    return get_engine().query_iter(goal, input=input)


def query(
    goal: str, *, limit: int | None = None, input: Any = _UNSET
) -> QueryResult:
    """Run a Prolog query in the background engine and return a `QueryResult`."""
    return get_engine().query(goal, limit=limit, input=input)


# Automatically register `%prolog` / `%%prolog` magics when imported in Jupyter/IPython.
register_magics()
