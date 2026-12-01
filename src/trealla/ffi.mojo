"""Low-level C FFI bindings to `libtrealla` and the thin C output-capture shim."""

from std.ffi import OwnedDLHandle
from std.os import getenv
from std.pathlib import Path
from std.sys import CompilationTarget


def default_library_path() raises -> String:
    """Locate `libtrealla.{so,dylib}` in standard build/environment locations."""
    var env_path = getenv("TREALLA_LIB_PATH", "")
    if env_path:
        return env_path

    var lib_name: String
    comptime if CompilationTarget.is_macos():
        lib_name = "libtrealla.dylib"
    else:
        lib_name = "libtrealla.so"

    var local_build = String(t"build/{lib_name}")
    if Path(local_build).exists():
        return local_build

    var parent_build = String(t"../build/{lib_name}")
    if Path(parent_build).exists():
        return parent_build

    var conda_prefix = getenv("CONDA_PREFIX", "")
    if conda_prefix:
        var conda_lib = String(t"{conda_prefix}/lib/{lib_name}")
        if Path(conda_lib).exists():
            return conda_lib

    return local_build


def default_bridge_path() -> String:
    """Locate `prolog/bridge.pl` in standard workspace locations."""
    var env_path = getenv("TREALLA_BRIDGE_PATH", "")
    if env_path:
        return env_path

    if Path("prolog/bridge.pl").exists():
        return "prolog/bridge.pl"

    if Path("../prolog/bridge.pl").exists():
        return "../prolog/bridge.pl"

    return "prolog/bridge.pl"


@fieldwise_init
struct CaptureResult(Movable):
    var output: String
    var status: Int32


struct TreallaFFI(Movable):
    """Thin wrapper over `OwnedDLHandle` exposing the ~8 C shim operations."""

    var _lib: OwnedDLHandle

    def __init__(out self, lib_path: String = "") raises:
        var resolved = lib_path if lib_path else default_library_path()
        self._lib = OwnedDLHandle(resolved)

    def create_engine(self) -> Int:
        return self._lib.call["trealla_create", Int]()

    def destroy_engine(self, pl: Int):
        self._lib.call["trealla_destroy"](pl)

    def consult_file(self, pl: Int, path: StringSlice) -> Bool:
        var path_c = String(path)
        var rc = self._lib.call["trealla_consult", Int32](
            pl, path_c.as_c_string_span().ptr()
        )
        return rc != 0

    def consult_text(
        self, pl: Int, source: StringSlice, source_name: StringSlice
    ) -> Bool:
        var src_c = String(source)
        var name_c = String(source_name)
        return self._lib.call["pl_consult_text", Bool](
            pl,
            src_c.as_c_string_span().ptr(),
            src_c.byte_length(),
            name_c.as_c_string_span().ptr(),
        )

    def eval_bool(self, pl: Int, goal: StringSlice) -> Bool:
        var goal_c = String(goal)
        var rc = self._lib.call["trealla_eval_bool", Int32](
            pl, goal_c.as_c_string_span().ptr()
        )
        return rc != 0

    def _take_c_buffer(self, buf_addr: Int, byte_len: Int) -> String:
        if buf_addr == 0:
            return String("")
        if byte_len <= 0:
            self._lib.call["trealla_free"](buf_addr)
            return String("")

        var bytes = List[UInt8](capacity=byte_len)
        bytes.resize(byte_len, 0)
        self._lib.call["trealla_memcpy"](
            bytes.unsafe_ptr(), buf_addr, byte_len
        )
        self._lib.call["trealla_free"](buf_addr)
        return String(unsafe_from_utf8=bytes)

    def eval_capture(self, pl: Int, goal: String) -> CaptureResult:
        var goal_copy = goal
        var out_len = List[Int](capacity=1)
        out_len.append(0)
        var out_status = List[Int32](capacity=1)
        out_status.append(0)

        var buf_addr = self._lib.call["trealla_eval_capture", Int](
            pl,
            goal_copy.as_c_string_span().ptr(),
            out_len.unsafe_ptr(),
            out_status.unsafe_ptr(),
        )
        var text = self._take_c_buffer(buf_addr, out_len[0])
        return CaptureResult(output=text^, status=out_status[0])

    def query_open(
        self, pl: Int, goal: String, mut subq_out: Int
    ) -> CaptureResult:
        var goal_copy = goal
        var subq_slot = List[Int](capacity=1)
        subq_slot.append(0)
        var out_len = List[Int](capacity=1)
        out_len.append(0)
        var out_status = List[Int32](capacity=1)
        out_status.append(0)

        var buf_addr = self._lib.call["trealla_query_open", Int](
            pl,
            goal_copy.as_c_string_span().ptr(),
            subq_slot.unsafe_ptr(),
            out_len.unsafe_ptr(),
            out_status.unsafe_ptr(),
        )
        subq_out = subq_slot[0]
        var text = self._take_c_buffer(buf_addr, out_len[0])
        return CaptureResult(output=text^, status=out_status[0])

    def query_next(self, pl: Int, mut subq_inout: Int) -> CaptureResult:
        var subq_slot = List[Int](capacity=1)
        subq_slot.append(subq_inout)
        var out_len = List[Int](capacity=1)
        out_len.append(0)
        var out_status = List[Int32](capacity=1)
        out_status.append(0)

        var buf_addr = self._lib.call["trealla_query_next", Int](
            pl,
            subq_slot.unsafe_ptr(),
            out_len.unsafe_ptr(),
            out_status.unsafe_ptr(),
        )
        subq_inout = subq_slot[0]
        var text = self._take_c_buffer(buf_addr, out_len[0])
        return CaptureResult(output=text^, status=out_status[0])

    def query_close(self, mut subq: Int):
        if subq != 0:
            self._lib.call["trealla_query_close"](subq)
            subq = 0

    def live_allocated_bytes(self) -> Int:
        """Query Trealla's internal allocator live byte count (useful for leak tests)."""
        var stats = List[Int](capacity=4)
        stats.resize(4, 0)
        self._lib.call["pl_get_allocator_stats"](stats.unsafe_ptr())
        return stats[0]
