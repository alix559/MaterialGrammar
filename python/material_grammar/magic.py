"""IPython / Jupyter magic commands (`%%prolog` and `%prolog`) backed by Mojo Trealla."""

from __future__ import annotations

import html
import shlex
from dataclasses import dataclass, field
from typing import Any

from .engine import _UNSET, PrologEngine, QueryResult, get_engine, reset

_GRAPHIC_CHARS = frozenset("#$&*+-./:<=>?@^~\\")


def _strip_leading_ws_and_comments(text: str) -> str:
    """Skip leading whitespace, `% ...` line comments, and `/* ... */` block comments."""
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch.isspace():
            i += 1
        elif ch == "%":
            nl = text.find("\n", i)
            if nl == -1:
                return ""
            i = nl + 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end == -1:
                return ""
            i = end + 2
        else:
            break
    return text[i:]


def split_prolog_cell(source: str) -> list[tuple[str, str]]:
    """Split a Prolog cell into ordered `("clauses", text)` and `("query", goal)` segments.

    Respects `%` line comments, `/* ... */` block comments, quoted atoms/strings,
    character-code literals (`0'x`), floats (`3.14`), and graphic operators (`=..`).
    Any top-level term starting with `?-` is emitted as a `"query"` segment; all
    other clauses and `:-` directives are grouped into `"clauses"` segments.
    """
    terms: list[str] = []
    n = len(source)
    i = 0
    term_start = 0

    while i < n:
        ch = source[i]

        # Line comment: % ... \n
        if ch == "%":
            nl = source.find("\n", i)
            i = n if nl == -1 else nl + 1
            continue

        # Block comment: /* ... */
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            end = source.find("*/", i + 2)
            i = n if end == -1 else end + 2
            continue

        # Character-code literal: 0'x or 0'\x
        if (
            ch == "0"
            and i + 2 < n
            and source[i + 1] == "'"
            and (i == 0 or not (source[i - 1].isalnum() or source[i - 1] == "_"))
        ):
            if source[i + 2] == "\\" and i + 3 < n:
                i += 4
            else:
                i += 3
            continue

        # Quoted atom ('...'), double-quoted string ("..."), or backtick (`...`)
        if ch in ("'", '"', "`"):
            quote = ch
            i += 1
            while i < n:
                c = source[i]
                if c == "\\":
                    i += 2
                    continue
                if c == quote:
                    if i + 1 < n and source[i + 1] == quote:
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue

        # Potential full-stop terminator `.`
        if ch == ".":
            prev_ch = source[i - 1] if i > 0 else ""
            next_ch = source[i + 1] if i + 1 < n else ""
            is_end_delim = next_ch == "" or next_ch.isspace() or next_ch == "%"
            is_after_graphic = prev_ch in _GRAPHIC_CHARS
            if is_end_delim and not is_after_graphic:
                terms.append(source[term_start : i + 1])
                i += 1
                term_start = i
                continue

        i += 1

    tail = source[term_start:]
    if _strip_leading_ws_and_comments(tail):
        terms.append(tail)

    segments: list[tuple[str, str]] = []
    clause_buf: list[str] = []

    def flush_clauses() -> None:
        if clause_buf:
            combined = "".join(clause_buf).strip()
            if combined:
                segments.append(("clauses", combined))
            clause_buf.clear()

    for term in terms:
        stripped = _strip_leading_ws_and_comments(term)
        if not stripped:
            continue
        if stripped.startswith("?-"):
            flush_clauses()
            goal = stripped[2:].strip()
            if goal.endswith("."):
                goal = goal[:-1].strip()
            if goal:
                segments.append(("query", goal))
        else:
            clause_buf.append(term)

    flush_clauses()
    return segments


@dataclass
class _MagicOptions:
    reset: bool = False
    files: list[str] = field(default_factory=list)
    query_mode: bool = False
    limit: int | None = None
    out_var: str | None = None
    input_expr: str | None = None
    quiet: bool = False
    remainder: str = ""


def _scan_one_token(text: str, pos: int) -> tuple[str | None, int]:
    """Read one shell-style token starting at `pos`, returning `(token, next_pos)`."""
    n = len(text)
    while pos < n and text[pos].isspace():
        pos += 1
    if pos >= n:
        return None, pos

    buf: list[str] = []
    quote: str | None = None
    while pos < n:
        ch = text[pos]
        if quote is not None:
            if ch == "\\" and quote == '"' and pos + 1 < n:
                buf.append(text[pos + 1])
                pos += 2
            elif ch == quote:
                quote = None
                pos += 1
            else:
                buf.append(ch)
                pos += 1
        else:
            if ch.isspace():
                break
            if ch in ("'", '"'):
                quote = ch
                pos += 1
            elif ch == "\\" and pos + 1 < n:
                buf.append(text[pos + 1])
                pos += 2
            else:
                buf.append(ch)
                pos += 1
    return "".join(buf), pos


def _parse_magic_options(line: str) -> _MagicOptions:
    """Parse leading CLI-style options while keeping trailing Prolog goals verbatim."""
    opts = _MagicOptions()
    pos = 0
    n = len(line)

    while pos < n:
        save_pos = pos
        tok, next_pos = _scan_one_token(line, pos)
        if tok is None:
            break
        if tok == "--":
            pos = next_pos
            break
        if not tok.startswith("-") or tok == "-":
            pos = save_pos
            break

        if tok in ("-r", "--reset"):
            opts.reset = True
            pos = next_pos
        elif tok in ("-q", "--query"):
            opts.query_mode = True
            pos = next_pos
        elif tok == "--quiet":
            opts.quiet = True
            pos = next_pos
        elif tok in ("-f", "--file", "--consult"):
            val, next_pos = _scan_one_token(line, next_pos)
            if val is None:
                raise ValueError(f"Option {tok} requires a file path.")
            opts.files.append(val)
            pos = next_pos
        elif tok in ("-n", "--limit"):
            val, next_pos = _scan_one_token(line, next_pos)
            if val is None:
                raise ValueError(f"Option {tok} requires an integer limit.")
            opts.limit = int(val)
            pos = next_pos
        elif tok in ("-o", "--out"):
            val, next_pos = _scan_one_token(line, next_pos)
            if val is None:
                raise ValueError(f"Option {tok} requires a Python variable name.")
            opts.out_var = val
            pos = next_pos
        elif tok in ("-i", "--input"):
            val, next_pos = _scan_one_token(line, next_pos)
            if val is None:
                raise ValueError(f"Option {tok} requires a Python expression.")
            opts.input_expr = val
            pos = next_pos
        elif tok.startswith("--file=") or tok.startswith("--consult="):
            opts.files.append(tok.split("=", 1)[1])
            pos = next_pos
        elif tok.startswith("--limit="):
            opts.limit = int(tok.split("=", 1)[1])
            pos = next_pos
        elif tok.startswith("--out="):
            opts.out_var = tok.split("=", 1)[1]
            pos = next_pos
        elif tok.startswith("--input="):
            opts.input_expr = tok.split("=", 1)[1]
            pos = next_pos
        else:
            # Unknown `-...` token: treat as start of Prolog goal (e.g. `-1 =:= ...`)
            pos = save_pos
            break

    opts.remainder = line[pos:].strip()
    return opts


class _StatusMessage:
    """Subtle Jupyter-friendly status confirmation when a cell loads clauses."""

    def __init__(self, message: str) -> None:
        self.message = message

    def __repr__(self) -> str:
        return self.message

    def _repr_html_(self) -> str:
        return (
            f"<div style='font-family:monospace;font-size:12px;opacity:0.7;'>"
            f"{html.escape(self.message)}</div>"
        )


def _execute_magic(
    line: str,
    cell: str | None,
    *,
    user_ns: dict[str, Any] | None = None,
    display_fn: Any = None,
    cell_counter: int = 0,
) -> Any:
    opts = _parse_magic_options(line)
    engine: PrologEngine = reset() if opts.reset else get_engine()

    loaded_files: list[str] = []
    for file_path in opts.files:
        engine.consult(file_path)
        loaded_files.append(file_path)

    py_input: Any = _UNSET
    if opts.input_expr is not None:
        ns = user_ns if user_ns is not None else {}
        py_input = eval(opts.input_expr, ns)

    results: list[QueryResult] = []
    loaded_clauses = False

    if cell is None:
        # Line magic: `%prolog [flags] [goal]`
        if opts.remainder:
            res = engine.query(opts.remainder, limit=opts.limit, input=py_input)
            results.append(res)
    else:
        # Cell magic: `%%prolog [flags]`
        body = cell.strip()
        if opts.query_mode:
            goal = body or opts.remainder
            if goal:
                results.append(
                    engine.query(goal, limit=opts.limit, input=py_input)
                )
        else:
            segments = split_prolog_cell(cell)
            for idx, (kind, payload) in enumerate(segments):
                if kind == "clauses":
                    engine.consult_text(
                        payload, name=f"jupyter_cell_{cell_counter}_{idx}"
                    )
                    loaded_clauses = True
                elif kind == "query":
                    results.append(
                        engine.query(payload, limit=opts.limit, input=py_input)
                    )
            if opts.remainder:
                results.append(
                    engine.query(opts.remainder, limit=opts.limit, input=py_input)
                )

    if opts.out_var is not None and user_ns is not None:
        if len(results) == 1:
            user_ns[opts.out_var] = results[0]
        elif len(results) > 1:
            user_ns[opts.out_var] = results

    if len(results) == 1:
        return results[0]

    if len(results) > 1:
        if display_fn is not None:
            for res in results:
                display_fn(res)
            return None
        return results

    if opts.quiet:
        return None

    parts: list[str] = []
    if opts.reset:
        parts.append("Reset Prolog engine")
    if loaded_files:
        files_str = ", ".join(shlex.quote(p) for p in loaded_files)
        parts.append(f"Consulted {files_str}")
    if loaded_clauses:
        parts.append("Loaded Prolog clauses")
    if parts:
        return _StatusMessage(" · ".join(parts) + ".")
    return None


try:
    from IPython.core.magic import Magics, line_cell_magic, magics_class
    from IPython.display import display as _ipython_display

    @magics_class
    class PrologMagics(Magics):
        """IPython line & cell magics (`%prolog` / `%%prolog`) using the background engine."""

        def __init__(self, shell: Any = None) -> None:
            super().__init__(shell=shell)
            self._cell_counter = 0

        @line_cell_magic
        def prolog(self, line: str, cell: str | None = None) -> Any:
            """Execute Prolog clauses and/or queries in the background Trealla engine.

            Examples:
                Consult a file:
                    %prolog -f prolog/examples/london_underground.pl

                Run a quick query:
                    %prolog connected(bond_street, Station, Line)

                Define rules & run queries in one cell:
                    %%prolog --reset
                    parent(tom, bob).
                    parent(bob, ann).
                    grandparent(X, Z) :- parent(X, Y), parent(Y, Z).
                    ?- grandparent(tom, Who).

                Bind query results to a Python variable:
                    %prolog -o routes connected(bond_street, Station, Line)

                Limit solutions lazily (safe for infinite generators):
                    %prolog -n 5 between(1, inf, X)
            """
            self._cell_counter += 1
            user_ns = self.shell.user_ns if self.shell is not None else None
            return _execute_magic(
                line,
                cell,
                user_ns=user_ns,
                display_fn=_ipython_display,
                cell_counter=self._cell_counter,
            )

except ImportError:
    PrologMagics = None  # type: ignore[assignment,misc]


def register_magics(ipython: Any = None) -> bool:
    """Register `%prolog` and `%%prolog` magics in the active IPython/Jupyter shell."""
    if PrologMagics is None:
        return False

    if ipython is None:
        try:
            from IPython import get_ipython

            ipython = get_ipython()
        except ImportError:
            return False

    if ipython is None:
        return False

    # Avoid duplicate registration while keeping `%load_ext` idempotent.
    if getattr(ipython, "_material_grammar_registered", False):
        return True

    ipython.register_magics(PrologMagics(ipython))
    setattr(ipython, "_material_grammar_registered", True)
    return True


def load_ipython_extension(ipython: Any) -> None:
    """Entry point for `%load_ext material_grammar` in IPython / Jupyter."""
    register_magics(ipython)
