"""High-level ergonomic Mojo wrapper for Trealla Prolog (`TreallaEngine`)."""

from .envelope import Envelope, escape_prolog_string, parse_envelope
from .ffi import TreallaFFI, default_bridge_path


struct TreallaEngine(Movable):
    """Embedded Trealla Prolog engine backed by C FFI and a String/JSON bridge.

    Manages the `OwnedDLHandle` and opaque `prolog*` instance, automatically
    consulting `prolog/bridge.pl` on initialization and releasing all native
    engine resources deterministically in `__deinit__`.
    """

    var _ffi: TreallaFFI
    var _pl: Int

    def __init__(
        out self, lib_path: String = "", bridge_path: String = ""
    ) raises:
        var ffi = TreallaFFI(lib_path)
        var pl = ffi.create_engine()
        if pl == 0:
            raise Error("Failed to initialize Trealla Prolog engine (pl_create)")

        var resolved_bridge = (
            bridge_path if bridge_path else default_bridge_path()
        )
        if not ffi.consult_file(pl, resolved_bridge):
            ffi.destroy_engine(pl)
            raise Error(
                t"Failed to consult Prolog JSON bridge at '{resolved_bridge}'"
            )

        self._ffi = ffi^
        self._pl = pl

    def __init__(out self, *, deinit move: Self):
        self._ffi = move._ffi^
        self._pl = move._pl

    def __deinit__(deinit self):
        if self._pl != 0:
            self._ffi.destroy_engine(self._pl)

    def close(mut self):
        """Explicitly destroy the underlying Prolog engine (idempotent)."""
        if self._pl != 0:
            self._ffi.destroy_engine(self._pl)
            self._pl = 0

    def _ensure_open(self) raises:
        if self._pl == 0:
            raise Error("TreallaEngine has already been closed")

    def consult(mut self, path: StringSlice) raises:
        """Load a Prolog `.pl` source file into the `user` module."""
        self._ensure_open()
        if not self._ffi.consult_file(self._pl, path):
            raise Error(t"Failed to consult Prolog file: '{path}'")

    def consult_text(
        mut self, source: StringSlice, source_name: StringSlice = "inline"
    ) raises:
        """Load Prolog clauses/directives directly from an in-memory string."""
        self._ensure_open()
        if not self._ffi.consult_text(self._pl, source, source_name):
            raise Error(
                t"Failed to consult inline Prolog source: '{source_name}'"
            )

    def use_module(mut self, library_name: StringSlice) raises:
        """Import a built-in Trealla standard library module (e.g. `clpz`, `tabling`)."""
        self._ensure_open()
        var directive = String(t":- use_module(library({library_name})).\n")
        if not self._ffi.consult_text(self._pl, directive, library_name):
            raise Error(t"Failed to load library({library_name})")

    def eval(mut self, goal: StringSlice) -> Bool:
        """Run a one-shot boolean goal via `pl_eval` without polluting stdout."""
        if self._pl == 0:
            return False
        return self._ffi.eval_bool(self._pl, goal)

    def run_json(
        mut self, goal: StringSlice, template: StringSlice = "true"
    ) raises -> String:
        """Execute `bridge:run_json(Goal, Template)` and return the raw JSON envelope.

        Returns one of:
        - `{"status":"ok","result":<JSON value>}`
        - `{"status":"fail"}`
        - `{"status":"error","error":"<error message>"}`
        """
        self._ensure_open()
        var wrapped = String(t"bridge:run_json(({goal}), ({template})).")
        var cap = self._ffi.eval_capture(self._pl, wrapped)
        if cap.output:
            return cap.output
        if cap.status < 0:
            return String(
                '{"status":"error","error":"syntax_error(invalid_goal)"}'
            )
        return String('{"status":"fail"}')

    def run_envelope(
        mut self, goal: StringSlice, template: StringSlice = "true"
    ) raises -> Envelope:
        """Execute `run_json` and parse the resulting standardized `Envelope`."""
        return parse_envelope(self.run_json(goal, template))

    def query_once(mut self, goal: StringSlice) raises -> Optional[String]:
        """Run `goal` once and return its variable bindings as a JSON object string, or `None` on failure."""
        self._ensure_open()
        var escaped = escape_prolog_string(goal)
        var call_str = String(t"bridge:bridge_run_once({escaped}).")
        var cap = self._ffi.eval_capture(self._pl, call_str)
        var env = parse_envelope(cap.output)
        if env.is_error():
            raise Error(t"Prolog error: {env.error_message}")
        if env.is_fail():
            return None
        return env.result_json

    def query_all(mut self, goal: StringSlice) raises -> String:
        """Batch Mode: run a `findall/3` wrapped goal via `pl_eval` and return a JSON array of all solutions."""
        self._ensure_open()
        var escaped = escape_prolog_string(goal)
        var call_str = String(t"bridge:bridge_query_all({escaped}).")
        var cap = self._ffi.eval_capture(self._pl, call_str)
        var env = parse_envelope(cap.output)
        if env.is_error():
            raise Error(t"Prolog error: {env.error_message}")
        return env.result_json

    def query_all_with_json(
        mut self, goal: StringSlice, json_input: StringSlice
    ) raises -> String:
        """Batch Mode with safe JSON input bound to Prolog variable `Input` via `json_chars/2`."""
        self._ensure_open()
        var escaped_goal = escape_prolog_string(goal)
        var escaped_json = escape_prolog_string(json_input)
        var call_str = String(
            t"bridge:bridge_query_all_with_json({escaped_goal}, {escaped_json})."
        )
        var cap = self._ffi.eval_capture(self._pl, call_str)
        var env = parse_envelope(cap.output)
        if env.is_error():
            raise Error(t"Prolog error: {env.error_message}")
        return env.result_json

    def query_iter(
        mut self, goal: StringSlice
    ) raises -> QueryIter[origin_of(self)]:
        """Streaming Mode: open a stateful `pl_query` and lazily yield one JSON solution per `pl_redo`."""
        self._ensure_open()
        var escaped = escape_prolog_string(goal)
        var call_str = String(t"bridge:bridge_query_stream({escaped}).")
        return QueryIter(Pointer(to=self), call_str)

    def query_iter_with_json(
        mut self, goal: StringSlice, json_input: StringSlice
    ) raises -> QueryIter[origin_of(self)]:
        """Streaming Mode with safe JSON input bound to Prolog variable `Input`."""
        self._ensure_open()
        var escaped_goal = escape_prolog_string(goal)
        var escaped_json = escape_prolog_string(json_input)
        var call_str = String(
            t"bridge:bridge_query_stream_with_json({escaped_goal}, {escaped_json})."
        )
        return QueryIter(Pointer(to=self), call_str)

    def live_allocated_bytes(self) -> Int:
        """Return Trealla runtime live allocated byte count."""
        return self._ffi.live_allocated_bytes()

    def _stream_open_bridge(
        mut self, bridge_call: String
    ) raises -> Tuple[Int, Optional[String]]:
        var subq = 0
        var cap = self._ffi.query_open(self._pl, bridge_call, subq)
        if cap.status <= 0 or not cap.output:
            self._ffi.query_close(subq)
            if cap.status < 0:
                raise Error("Prolog query failed to start")
            return (0, None)

        var env = parse_envelope(cap.output)
        if env.is_error():
            self._ffi.query_close(subq)
            raise Error(t"Prolog error: {env.error_message}")
        if env.is_fail():
            self._ffi.query_close(subq)
            return (0, None)
        return (subq, env.result_json)

    def stream_open(
        mut self, goal: StringSlice
    ) raises -> Tuple[Int, Optional[String]]:
        """Open a low-level streaming cursor and return `(subq_handle, first_json)`."""
        self._ensure_open()
        var escaped = escape_prolog_string(goal)
        var call_str = String(t"bridge:bridge_query_stream({escaped}).")
        return self._stream_open_bridge(call_str)

    def stream_open_with_json(
        mut self, goal: StringSlice, json_input: StringSlice
    ) raises -> Tuple[Int, Optional[String]]:
        """Open a low-level streaming cursor with JSON bound to `Input`."""
        self._ensure_open()
        var escaped_goal = escape_prolog_string(goal)
        var escaped_json = escape_prolog_string(json_input)
        var call_str = String(
            t"bridge:bridge_query_stream_with_json({escaped_goal}, {escaped_json})."
        )
        return self._stream_open_bridge(call_str)

    def stream_next(
        mut self, subq_handle: Int
    ) raises -> Tuple[Int, Optional[String]]:
        """Advance a low-level streaming cursor, returning `(next_handle, next_json)`."""
        self._ensure_open()
        if subq_handle == 0:
            return (0, None)

        var subq = subq_handle
        var cap = self._ffi.query_next(self._pl, subq)
        if cap.status <= 0 or not cap.output:
            if cap.status < 0:
                raise Error("Prolog error during backtracking redo")
            return (0, None)

        var env = parse_envelope(cap.output)
        if env.is_error():
            self._ffi.query_close(subq)
            raise Error(t"Prolog error: {env.error_message}")
        if env.is_fail():
            self._ffi.query_close(subq)
            return (0, None)
        return (subq, env.result_json)

    def stream_close(mut self, subq_handle: Int):
        """Close a low-level streaming cursor early (idempotent)."""
        if self._pl != 0 and subq_handle != 0:
            var subq = subq_handle
            self._ffi.query_close(subq)


struct QueryIter[origin: MutOrigin](IterableOwned, Iterator, Movable):
    """Stateful lazy backtracking iterator over a Trealla `pl_sub_query*`.

    Automatically calls `pl_done` via `trealla_query_close` if dropped early
    before exhausting all solutions, and avoids double-closing once `pl_redo`
    exhausts the query.
    """

    comptime Element = String
    comptime IteratorOwnedType = Self

    var _engine: Pointer[TreallaEngine, Self.origin]
    var _subq: Int
    var _pending: Optional[String]
    var _last_error: Optional[String]
    var _done: Bool

    def __init__(
        out self,
        engine: Pointer[TreallaEngine, Self.origin],
        bridge_call: String,
    ) raises:
        var subq = 0
        var cap = engine[]._ffi.query_open(engine[]._pl, bridge_call, subq)

        if cap.status <= 0 or not cap.output:
            engine[]._ffi.query_close(subq)
            self._engine = engine
            self._subq = 0
            self._pending = None
            self._last_error = None
            self._done = True
            if cap.status < 0:
                raise Error("Prolog query failed to start")
            return

        var env = parse_envelope(cap.output)
        if env.is_error():
            engine[]._ffi.query_close(subq)
            raise Error(t"Prolog error: {env.error_message}")
        if env.is_fail():
            engine[]._ffi.query_close(subq)
            self._engine = engine
            self._subq = 0
            self._pending = None
            self._last_error = None
            self._done = True
            return

        self._engine = engine
        self._subq = subq
        self._pending = env.result_json
        self._last_error = None
        self._done = False

    def __init__(out self, *, deinit move: Self):
        self._engine = move._engine
        self._subq = move._subq
        self._pending = move._pending^
        self._last_error = move._last_error^
        self._done = move._done

    def __deinit__(deinit self):
        var subq = self._subq
        if subq != 0:
            self._engine[]._ffi.query_close(subq)

    def close(mut self):
        """Explicitly close the underlying `pl_sub_query*` early."""
        if self._subq != 0:
            self._engine[]._ffi.query_close(self._subq)
            self._subq = 0
        self._pending = None
        self._done = True

    def last_error(self) -> Optional[String]:
        """Return any mid-stream Prolog exception encountered during `for` iteration."""
        return self._last_error

    def next_solution(mut self) raises -> Optional[String]:
        """Pull the next JSON solution, raising `Error` if a mid-stream Prolog exception occurs."""
        if self._done:
            return None

        if self._pending:
            var first = self._pending.value()
            self._pending = None
            if self._subq == 0:
                self._done = True
            return first

        if self._subq == 0:
            self._done = True
            return None

        var cap = self._engine[]._ffi.query_next(
            self._engine[]._pl, self._subq
        )
        if cap.status <= 0 or not cap.output:
            self._done = True
            if cap.status < 0:
                raise Error("Prolog error during backtracking redo")
            return None

        var env = parse_envelope(cap.output)
        if env.is_error():
            self.close()
            self._last_error = env.error_message
            raise Error(t"Prolog error: {env.error_message}")
        if env.is_fail():
            self.close()
            return None

        return env.result_json

    def __iter__(var self) -> Self.IteratorOwnedType:
        return self^

    def __next__(mut self) raises StopIteration -> String:
        try:
            var item = self.next_solution()
            if item:
                return item.value()
        except err:
            self._last_error = String(err)
            self.close()
        raise StopIteration()
