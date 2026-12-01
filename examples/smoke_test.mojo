"""Milestone 1 smoke test: verify C FFI to libtrealla from Mojo."""

from std.ffi import OwnedDLHandle
from std.os import getenv
from std.sys import CompilationTarget
from std.testing import assert_equal, assert_false, assert_true


def default_lib_path() -> String:
    var env_path = getenv("TREALLA_LIB_PATH", "")
    if env_path:
        return env_path
    comptime if CompilationTarget.is_macos():
        return "build/libtrealla.dylib"
    else:
        return "build/libtrealla.so"


def main() raises:
    var lib = OwnedDLHandle(default_lib_path())

    # 1. Direct Trealla C API smoke test: pl_create / pl_eval("true.") / pl_destroy
    var pl = lib.call["pl_create", Int]()
    assert_true(pl != 0, "pl_create returned NULL")
    lib.call["set_quiet"](pl)

    var goal_true = String("true.")
    var ok_true = lib.call["pl_eval", Bool](
        pl, Int(goal_true.as_c_string_span().ptr()), False
    )
    var status_true = lib.call["get_status", Bool](pl)
    assert_true(ok_true and status_true, "pl_eval('true.') should succeed")

    var goal_false = String("fail.")
    var ok_false = lib.call["pl_eval", Bool](
        pl, Int(goal_false.as_c_string_span().ptr()), False
    )
    assert_true(ok_false, "pl_eval('fail.') should not error")
    assert_false(
        lib.call["get_status", Bool](pl),
        "pl_eval('fail.') status should be false",
    )

    lib.call["pl_destroy"](pl)

    # 2. Thin C shim output-capture smoke test
    var eng = lib.call["trealla_create", Int]()
    assert_true(eng != 0, "trealla_create returned NULL")

    var write_goal = String("write('hello_from_trealla').")
    var out_len = List[Int](capacity=1)
    out_len.append(0)
    var out_status = List[Int32](capacity=1)
    out_status.append(0)

    var buf_addr = lib.call["trealla_eval_capture", Int](
        eng,
        Int(write_goal.as_c_string_span().ptr()),
        Int(out_len.unsafe_ptr()),
        Int(out_status.unsafe_ptr()),
    )
    assert_equal(out_status[0], Int32(1))
    assert_true(buf_addr != 0)

    var n = out_len[0]
    var bytes = List[UInt8](capacity=n)
    bytes.resize(n, 0)
    lib.call["trealla_memcpy"](Int(bytes.unsafe_ptr()), buf_addr, n)
    lib.call["trealla_free"](buf_addr)

    var captured = String(unsafe_from_utf8=bytes)
    assert_equal(captured, "hello_from_trealla")

    lib.call["trealla_destroy"](eng)
    print("Milestone 1 smoke test passed! Captured output:", captured)
