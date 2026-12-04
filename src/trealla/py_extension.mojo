"""CPython extension module exposing Mojo's `TreallaEngine` to Python.

Compiled with:
    mojo build --emit shared-lib -I src src/trealla/py_extension.mojo -o _trealla.so
"""

from std.os import abort
from std.python import Python, PythonObject
from std.python.bindings import PythonModuleBuilder
from trealla import TreallaEngine


struct PyTreallaEngine(Movable, Writable):
    """Python-exposed wrapper holding a Mojo `TreallaEngine` by value."""

    var engine: TreallaEngine

    def __init__(out self, lib_path: String, bridge_path: String) raises:
        self.engine = TreallaEngine(lib_path, bridge_path)

    def write_to(self, mut writer: Some[Writer]):
        writer.write("<material_grammar._trealla.TreallaEngine>")

    def write_repr_to(self, mut writer: Some[Writer]):
        writer.write("<material_grammar._trealla.TreallaEngine>")

    @staticmethod
    def py_init(
        out self: Self, args: PythonObject, kwargs: PythonObject
    ) raises:
        var lib_path = String("")
        var bridge_path = String("")

        if args._obj_ptr:
            var n = len(args)
            if n >= 1 and args[0] != Python.none():
                lib_path = String(args[0])
            if n >= 2 and args[1] != Python.none():
                bridge_path = String(args[1])
            if n > 2:
                raise Error(
                    "TreallaEngine() accepts at most 2 positional arguments:"
                    " (lib_path, bridge_path)"
                )

        if kwargs._obj_ptr:
            if "lib_path" in kwargs and kwargs["lib_path"] != Python.none():
                lib_path = String(kwargs["lib_path"])
            if (
                "bridge_path" in kwargs
                and kwargs["bridge_path"] != Python.none()
            ):
                bridge_path = String(kwargs["bridge_path"])

        self = Self(lib_path, bridge_path)

    @staticmethod
    def consult(
        py_self: PythonObject, path: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var path_str = String(path)
        self_ptr[].engine.consult(path_str)
        return Python.none()

    @staticmethod
    def consult_text(
        py_self: PythonObject, source: PythonObject, source_name: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var src_str = String(source)
        var name_str = String(source_name)
        self_ptr[].engine.consult_text(src_str, name_str)
        return Python.none()

    @staticmethod
    def use_module(
        py_self: PythonObject, library_name: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var lib_str = String(library_name)
        self_ptr[].engine.use_module(lib_str)
        return Python.none()

    @staticmethod
    def eval(py_self: PythonObject, goal: PythonObject) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        return PythonObject(self_ptr[].engine.eval(goal_str))

    @staticmethod
    def run_json(
        py_self: PythonObject, goal: PythonObject, template: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        var tmpl_str = String(template)
        return PythonObject(self_ptr[].engine.run_json(goal_str, tmpl_str))

    @staticmethod
    def query_once(
        py_self: PythonObject, goal: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        var res = self_ptr[].engine.query_once(goal_str)
        if res:
            return PythonObject(res.value())
        return Python.none()

    @staticmethod
    def query_all(
        py_self: PythonObject, goal: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        return PythonObject(self_ptr[].engine.query_all(goal_str))

    @staticmethod
    def query_all_with_json(
        py_self: PythonObject, goal: PythonObject, json_input: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        var json_str = String(json_input)
        return PythonObject(
            self_ptr[].engine.query_all_with_json(goal_str, json_str)
        )

    @staticmethod
    def stream_open(
        py_self: PythonObject, goal: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        var pair = self_ptr[].engine.stream_open(goal_str)
        var subq = pair[0]
        var first = pair[1]
        if first:
            return Python.tuple(PythonObject(subq), PythonObject(first.value()))
        return Python.tuple(PythonObject(subq), Python.none())

    @staticmethod
    def stream_open_with_json(
        py_self: PythonObject, goal: PythonObject, json_input: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var goal_str = String(goal)
        var json_str = String(json_input)
        var pair = self_ptr[].engine.stream_open_with_json(goal_str, json_str)
        var subq = pair[0]
        var first = pair[1]
        if first:
            return Python.tuple(PythonObject(subq), PythonObject(first.value()))
        return Python.tuple(PythonObject(subq), Python.none())

    @staticmethod
    def stream_next(
        py_self: PythonObject, subq_handle: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var handle = Int(py=subq_handle)
        var pair = self_ptr[].engine.stream_next(handle)
        var next_subq = pair[0]
        var item = pair[1]
        if item:
            return Python.tuple(
                PythonObject(next_subq), PythonObject(item.value())
            )
        return Python.tuple(PythonObject(next_subq), Python.none())

    @staticmethod
    def stream_close(
        py_self: PythonObject, subq_handle: PythonObject
    ) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        var handle = Int(py=subq_handle)
        self_ptr[].engine.stream_close(handle)
        return Python.none()

    @staticmethod
    def close(py_self: PythonObject) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        self_ptr[].engine.close()
        return Python.none()

    @staticmethod
    def live_allocated_bytes(py_self: PythonObject) raises -> PythonObject:
        var self_ptr = py_self.downcast_value_ptr[Self]()
        return PythonObject(self_ptr[].engine.live_allocated_bytes())


@export
def PyInit__trealla() abi("C") -> PythonObject:
    try:
        var m = PythonModuleBuilder("_trealla")
        _ = (
            m.add_type[PyTreallaEngine]("TreallaEngine")
            .def_py_init[PyTreallaEngine.py_init]()
            .def_method[PyTreallaEngine.consult]("consult")
            .def_method[PyTreallaEngine.consult_text]("consult_text")
            .def_method[PyTreallaEngine.use_module]("use_module")
            .def_method[PyTreallaEngine.eval]("eval")
            .def_method[PyTreallaEngine.run_json]("run_json")
            .def_method[PyTreallaEngine.query_once]("query_once")
            .def_method[PyTreallaEngine.query_all]("query_all")
            .def_method[PyTreallaEngine.query_all_with_json](
                "query_all_with_json"
            )
            .def_method[PyTreallaEngine.stream_open]("stream_open")
            .def_method[PyTreallaEngine.stream_open_with_json](
                "stream_open_with_json"
            )
            .def_method[PyTreallaEngine.stream_next]("stream_next")
            .def_method[PyTreallaEngine.stream_close]("stream_close")
            .def_method[PyTreallaEngine.close]("close")
            .def_method[PyTreallaEngine.live_allocated_bytes](
                "live_allocated_bytes"
            )
        )
        return m.finalize()
    except e:
        abort(String("error creating material_grammar._trealla module: ", e))
