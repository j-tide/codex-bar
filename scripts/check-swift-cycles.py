"""Check direct, compiler-indexed references among production Swift source files."""
import argparse
from collections import defaultdict
import ctypes
from graphlib import CycleError, TopologicalSorter
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1] / "codexBar"

# C ABI of the active Swift toolchain's libIndexStore. Strings are borrowed
# pointer/length pairs, copied before the enclosing reader is disposed.
class StringRef(ctypes.Structure):
    _fields_ = [("data", ctypes.c_void_p), ("length", ctypes.c_size_t)]

    def text(self):
        return ctypes.string_at(self.data, self.length).decode()


Pointer = ctypes.c_void_p
Visitor = ctypes.CFUNCTYPE(ctypes.c_bool, Pointer, Pointer)


def read_graph(store_path):
    swiftc = subprocess.check_output(["xcrun", "--find", "swiftc"], text=True).strip()
    library = ctypes.CDLL(str(Path(swiftc).parent.parent / "lib/libIndexStore.dylib"))

    def function(name, result, *arguments):
        fn = getattr(library, "indexstore_" + name)
        fn.restype = result
        fn.argtypes = arguments
        return fn

    open_store = function("store_create", Pointer, ctypes.c_char_p, Pointer)
    close_store = function("store_dispose", None, Pointer)
    open_unit = function("unit_reader_create", Pointer, Pointer, ctypes.c_char_p, Pointer)
    close_unit = function("unit_reader_dispose", None, Pointer)
    main_file = function("unit_reader_get_main_file", StringRef, Pointer)
    dependencies = function("unit_reader_dependencies_apply_f", ctypes.c_bool, Pointer, Pointer, Visitor)
    dep_file = function("unit_dependency_get_filepath", StringRef, Pointer)
    dep_name = function("unit_dependency_get_name", StringRef, Pointer)
    open_record = function("record_reader_create", Pointer, Pointer, ctypes.c_char_p, Pointer)
    close_record = function("record_reader_dispose", None, Pointer)
    occurrences = function("record_reader_occurrences_apply_f", ctypes.c_bool, Pointer, Pointer, Visitor)
    symbol = function("occurrence_get_symbol", Pointer, Pointer)
    identity = function("symbol_get_usr", StringRef, Pointer)
    roles = function("occurrence_get_roles", ctypes.c_uint64, Pointer)

    expected = {p.resolve(): p.relative_to(ROOT).as_posix() for p in ROOT.rglob("*.swift")}
    records = {}
    owners = defaultdict(set)
    references = defaultdict(set)
    if not store_path.is_dir():
        raise SystemExit(f"Missing compiler index at {store_path}")
    store = open_store(bytes(store_path), None)
    if not store:
        raise SystemExit(f"Cannot open compiler index at {store_path}")
    try:
        for path in store_path.glob("v*/units/*.o-*"):
            unit = open_unit(store, path.name.encode(), None)
            if not unit:
                raise SystemExit(f"Cannot open index unit {path.name}")
            try:
                original = main_file(unit).text()
                filename = expected.get(Path(original).resolve())
                if filename is None:
                    continue

                @Visitor
                def dependency(_, item):
                    if dep_file(item).text() == original:
                        name = dep_name(item).text()
                        if name:
                            records[filename] = name
                    return True

                if not dependencies(unit, None, dependency):
                    raise SystemExit(f"Incomplete unit {filename}")
            finally:
                close_unit(unit)

        missing = sorted(set(expected.values()) - records.keys())
        if missing:
            raise SystemExit("Incomplete compiler index. Build this checkout first. Missing " + ", ".join(missing))

        for filename, name in records.items():
            reader = open_record(store, name.encode(), None)
            if not reader:
                raise SystemExit(f"Cannot open index record for {filename}")
            try:
                @Visitor
                def occurrence(_, item):
                    usr = identity(symbol(item)).text()
                    role = roles(item)
                    if role & 3:  # declaration or definition
                        owners[usr].add(filename)
                    if role & 4:  # reference
                        references[filename].add(usr)
                    return True

                if not occurrences(reader, None, occurrence):
                    raise SystemExit(f"Incomplete record {filename}")
            finally:
                close_record(reader)
    finally:
        close_store(store)
    return {filename: {owner for usr in references[filename] for owner in owners[usr]} - {filename}
            for filename in records}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("store", type=Path, help="Index.noindex/DataStore of a completed app build")
    parser.add_argument("--dot", type=Path, help="write a Graphviz graph for inspection")
    args = parser.parse_args()
    graph = read_graph(args.store)
    if args.dot:
        with args.dot.open("w") as output:
            print("digraph codexBar {", "  rankdir=LR;", sep="\n", file=output)
            for filename, targets in sorted(graph.items()):
                node = json.dumps(filename)
                if targets:
                    targets = " ".join(map(json.dumps, sorted(targets)))
                    print(f"  {node} -> {{ {targets} }};", file=output)
                else:
                    print(f"  {node};", file=output)
            print("}", file=output)
    try:
        TopologicalSorter(graph).prepare()
    except CycleError as error:
        cycle = reversed(error.args[1])  # graphlib reports successors, the map stores dependencies
        raise SystemExit("Swift source reference cycle: " + " -> ".join(cycle))
    print(f"{len(graph)} Swift files, {sum(map(len, graph.values()))} direct reference edges, no cycle")


if __name__ == "__main__":
    main()
