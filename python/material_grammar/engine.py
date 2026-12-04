"""High-level Python interface to Mojo's `TreallaEngine`."""

from __future__ import annotations

import atexit
import html
import json
import os
import sys
import threading
from pathlib import Path
from typing import Any, Iterator

_UNSET = object()


class PrologError(RuntimeError):
    """Raised when Trealla Prolog reports a syntax or runtime error."""


def _format_cell_value(value: Any) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return value
    if isinstance(value, dict) and set(value.keys()) == {"functor", "args"}:
        args = ", ".join(_format_cell_value(a) for a in value["args"])
        return f"{value['functor']}({args})"
    return json.dumps(value, ensure_ascii=False)


class QueryResult(list):
    """List of solution dicts returned by a Prolog query with rich Jupyter rendering.

    Behaves as a standard Python `list[dict[str, Any]]` (compatible with indexing,
    iteration, `len()`, `pandas.DataFrame(result)`, etc.) while rendering cleanly
    as an HTML table inside Jupyter notebooks.
    """

    def __init__(
        self,
        solutions: list[dict[str, Any]],
        *,
        goal: str = "",
        truncated: bool = False,
    ) -> None:
        super().__init__(solutions)
        self.goal = goal
        self.truncated = truncated

    @property
    def succeeded(self) -> bool:
        return len(self) > 0

    @property
    def columns(self) -> list[str]:
        seen: dict[str, None] = {}
        for row in self:
            if isinstance(row, dict):
                for key in row:
                    seen.setdefault(key, None)
        return list(seen.keys())

    def __repr__(self) -> str:
        if not self:
            return "false"
        cols = self.columns
        if not cols:
            if len(self) == 1:
                return "true"
            suffix = "+" if self.truncated else ""
            return f"true ({len(self)}{suffix} solutions)"
        body = super().__repr__()
        if self.truncated:
            return f"{body} (truncated)"
        return body

    def _repr_html_(self) -> str:
        goal_html = (
            f"<div style='font-family:monospace;font-size:12px;opacity:0.75;"
            f"margin-bottom:6px;'>?- {html.escape(self.goal)}.</div>"
            if self.goal
            else ""
        )

        if not self:
            return (
                f"<div style='margin:6px 0;'>{goal_html}"
                f"<span style='font-family:monospace;font-weight:600;"
                f"color:#d9534f;'>false</span></div>"
            )

        cols = self.columns
        if not cols:
            extra = ""
            if len(self) > 1 or self.truncated:
                plus = "+" if self.truncated else ""
                extra = f" <span style='opacity:0.7;font-weight:400;'>({len(self)}{plus} solutions)</span>"
            return (
                f"<div style='margin:6px 0;'>{goal_html}"
                f"<span style='font-family:monospace;font-weight:600;"
                f"color:#2e8b57;'>true</span>{extra}</div>"
            )

        headers = "".join(
            f"<th style='text-align:left;padding:6px 10px;"
            f"border-bottom:2px solid rgba(128,128,128,0.35);"
            f"font-family:monospace;'>{html.escape(c)}</th>"
            for c in cols
        )

        rows_html: list[str] = []
        for idx, row in enumerate(self):
            bg = "rgba(128,128,128,0.06)" if idx % 2 == 1 else "transparent"
            cells = "".join(
                f"<td style='padding:5px 10px;"
                f"border-bottom:1px solid rgba(128,128,128,0.18);"
                f"font-family:monospace;'>"
                f"{html.escape(_format_cell_value(row.get(c, '')))}"
                f"</td>"
                for c in cols
            )
            rows_html.append(f"<tr style='background:{bg};'>{cells}</tr>")

        count_label = f"{len(self)} solution{'s' if len(self) != 1 else ''}"
        if self.truncated:
            count_label += " (truncated at limit)"

        return (
            f"<div style='margin:6px 0;'>{goal_html}"
            f"<table style='border-collapse:collapse;font-size:13px;'>"
            f"<thead><tr>{headers}</tr></thead>"
            f"<tbody>{''.join(rows_html)}</tbody>"
            f"</table>"
            f"<div style='font-size:11px;opacity:0.65;margin-top:4px;'>"
            f"{html.escape(count_label)}</div></div>"
        )


def _shared_lib_filename() -> str:
    return "libtrealla.dylib" if sys.platform == "darwin" else "libtrealla.so"


def _resolve_native_paths(
    lib_path: str | Path | None = None,
    bridge_path: str | Path | None = None,
) -> tuple[str, str]:
    pkg_dir = Path(__file__).resolve().parent
    native_dir = pkg_dir / "_native"
    repo_root = pkg_dir.parent.parent
    lib_name = _shared_lib_filename()

    if lib_path is not None and str(lib_path):
        resolved_lib = str(Path(lib_path))
    elif os.environ.get("TREALLA_LIB_PATH"):
        resolved_lib = os.environ["TREALLA_LIB_PATH"]
    elif (native_dir / lib_name).is_file():
        resolved_lib = str(native_dir / lib_name)
    elif (repo_root / "build" / lib_name).is_file():
        resolved_lib = str(repo_root / "build" / lib_name)
    else:
        resolved_lib = ""

    if bridge_path is not None and str(bridge_path):
        resolved_bridge = str(Path(bridge_path))
    elif os.environ.get("TREALLA_BRIDGE_PATH"):
        resolved_bridge = os.environ["TREALLA_BRIDGE_PATH"]
    elif (native_dir / "bridge.pl").is_file():
        resolved_bridge = str(native_dir / "bridge.pl")
    elif (repo_root / "prolog" / "bridge.pl").is_file():
        resolved_bridge = str(repo_root / "prolog" / "bridge.pl")
    else:
        resolved_bridge = ""

    return resolved_lib, resolved_bridge


def _normalize_goal(goal: str) -> str:
    text = goal.strip()
    if text.startswith("?-"):
        text = text[2:].strip()
    if text.endswith("."):
        text = text[:-1].strip()
    return text


def _load_extension():
    try:
        from . import _trealla  # type: ignore[attr-defined]

        return _trealla
    except ImportError as exc:
        raise ImportError(
            "Could not import the compiled Mojo extension `material_grammar._trealla`. "
            "Build and install the package with `pip install -e .` (or `pixi run build-py`)."
        ) from exc


class PrologEngine:
    """Ergonomic Python wrapper over Mojo's `TreallaEngine`."""

    def __init__(
        self,
        lib_path: str | Path | None = None,
        bridge_path: str | Path | None = None,
    ) -> None:
        ext = _load_extension()
        resolved_lib, resolved_bridge = _resolve_native_paths(lib_path, bridge_path)
        self._lock = threading.RLock()
        self._closed = False
        try:
            self._engine = ext.TreallaEngine(resolved_lib, resolved_bridge)
        except Exception as exc:
            raise PrologError(str(exc)) from exc

    def __enter__(self) -> PrologEngine:
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        self.close()

    def close(self) -> None:
        with self._lock:
            if not self._closed:
                self._engine.close()
                self._closed = True

    def consult(self, path: str | Path) -> None:
        """Load a `.pl` file into the engine's `user` module."""
        file_path = str(Path(path).expanduser().resolve())
        with self._lock:
            try:
                self._engine.consult(file_path)
            except Exception as exc:
                raise PrologError(str(exc)) from exc

    def consult_text(self, source: str, name: str = "inline") -> None:
        """Load Prolog clauses and directives directly from a string."""
        with self._lock:
            try:
                self._engine.consult_text(source, name)
            except Exception as exc:
                raise PrologError(str(exc)) from exc

    def use_module(self, library_name: str) -> None:
        """Import a built-in Trealla standard library module (e.g. `tabling`, `clpz`)."""
        with self._lock:
            try:
                self._engine.use_module(library_name)
            except Exception as exc:
                raise PrologError(str(exc)) from exc

    def eval(self, goal: str) -> bool:
        """Evaluate a one-shot boolean Prolog goal (returns True if at least one solution exists)."""
        clean = _normalize_goal(goal)
        if not clean:
            return False
        with self._lock:
            try:
                return bool(self._engine.eval(f"once(({clean}))."))
            except Exception as exc:
                raise PrologError(str(exc)) from exc

    def run_json(self, goal: str, template: str = "true") -> dict[str, Any]:
        """Run `bridge:run_json(Goal, Template)` and return the decoded JSON envelope."""
        clean = _normalize_goal(goal)
        with self._lock:
            try:
                raw = self._engine.run_json(clean, template)
            except Exception as exc:
                raise PrologError(str(exc)) from exc
        return json.loads(raw)

    def query_once(self, goal: str) -> dict[str, Any] | None:
        """Run `goal` once and return the first variable-binding dict, or `None` on failure."""
        clean = _normalize_goal(goal)
        with self._lock:
            try:
                raw = self._engine.query_once(clean)
            except Exception as exc:
                raise PrologError(str(exc)) from exc
        if raw is None:
            return None
        return json.loads(raw)

    def query_all(
        self, goal: str, *, input: Any = _UNSET
    ) -> QueryResult:
        """Collect all solutions via batch `findall/3` and return a `QueryResult`."""
        clean = _normalize_goal(goal)
        with self._lock:
            try:
                if input is _UNSET:
                    raw = self._engine.query_all(clean)
                else:
                    payload = (
                        input if isinstance(input, str) else json.dumps(input)
                    )
                    raw = self._engine.query_all_with_json(clean, payload)
            except Exception as exc:
                raise PrologError(str(exc)) from exc
        solutions = json.loads(raw)
        return QueryResult(solutions, goal=clean, truncated=False)

    def query_iter(
        self, goal: str, *, input: Any = _UNSET
    ) -> Iterator[dict[str, Any]]:
        """Lazily stream solutions one backtracking step at a time."""
        clean = _normalize_goal(goal)
        engine = self._engine
        with self._lock:
            try:
                if input is _UNSET:
                    subq, item = engine.stream_open(clean)
                else:
                    payload = (
                        input if isinstance(input, str) else json.dumps(input)
                    )
                    subq, item = engine.stream_open_with_json(clean, payload)
            except Exception as exc:
                raise PrologError(str(exc)) from exc

        try:
            while item is not None:
                yield json.loads(item)
                if subq == 0:
                    break
                with self._lock:
                    try:
                        subq, item = engine.stream_next(subq)
                    except Exception as exc:
                        subq = 0
                        raise PrologError(str(exc)) from exc
        finally:
            if subq != 0:
                with self._lock:
                    engine.stream_close(subq)

    def query(
        self,
        goal: str,
        *,
        limit: int | None = None,
        input: Any = _UNSET,
    ) -> QueryResult:
        """Run a Prolog query and return a `QueryResult`.

        When `limit` is omitted (or `<= 0`), collects all solutions in batch mode.
        When `limit` is a positive integer, lazily streams at most `limit` solutions
        so infinite or large search spaces terminate immediately.
        """
        clean = _normalize_goal(goal)
        if limit is None or limit <= 0:
            return self.query_all(clean, input=input)

        solutions: list[dict[str, Any]] = []
        truncated = False
        it = self.query_iter(clean, input=input)
        try:
            for sol in it:
                if len(solutions) >= limit:
                    truncated = True
                    break
                solutions.append(sol)
        finally:
            it.close()  # type: ignore[attr-defined]
        return QueryResult(solutions, goal=clean, truncated=truncated)

    def live_allocated_bytes(self) -> int:
        with self._lock:
            return int(self._engine.live_allocated_bytes())


# ---------------------------------------------------------------------------
# Background Default Engine (singleton managed automatically for users)
# ---------------------------------------------------------------------------

_DEFAULT_LOCK = threading.RLock()
_DEFAULT_ENGINE: PrologEngine | None = None


def get_engine() -> PrologEngine:
    """Return the background default `PrologEngine`, initializing it lazily."""
    global _DEFAULT_ENGINE
    with _DEFAULT_LOCK:
        if _DEFAULT_ENGINE is None or _DEFAULT_ENGINE._closed:
            _DEFAULT_ENGINE = PrologEngine()
        return _DEFAULT_ENGINE


def reset() -> PrologEngine:
    """Destroy the background engine (if active) and start a clean one."""
    global _DEFAULT_ENGINE
    with _DEFAULT_LOCK:
        if _DEFAULT_ENGINE is not None:
            _DEFAULT_ENGINE.close()
            _DEFAULT_ENGINE = None
        _DEFAULT_ENGINE = PrologEngine()
        return _DEFAULT_ENGINE


def _shutdown_default_engine() -> None:
    global _DEFAULT_ENGINE
    if _DEFAULT_ENGINE is not None:
        try:
            _DEFAULT_ENGINE.close()
        except Exception:
            pass
        _DEFAULT_ENGINE = None


atexit.register(_shutdown_default_engine)
