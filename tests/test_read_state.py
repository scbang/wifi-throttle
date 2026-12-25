import importlib.util
import os
import pathlib
import sys
import tempfile

sys.dont_write_bytecode = True
source = pathlib.Path(__file__).parent.parent / "templates" / "read-state.py"
spec = importlib.util.spec_from_file_location("read_state", source)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

CASES = {
    b"on 5000 2000\n": "on 5000 2000",
    b"off\n": "off",
    b"on\n": "off",
    b"on 0 444\n": "off",
    b"on 5000 9999999\n": "off",
    b"on 5000 2000; id\n": "off",
}
with tempfile.TemporaryDirectory() as directory:
    path = os.path.join(directory, "state")
    for raw, expected in CASES.items():
        pathlib.Path(path).write_bytes(raw)
        assert module.read(path) == expected, raw
    pathlib.Path(path).write_bytes(b"on 5000 2000\n")
    os.symlink(path, path + "-link")
    assert module.read(path + "-link") == "off"
    os.utime(path, (0, 0))
    assert module.read(path) == "off"
    assert module.read(path + "-missing") == "off"
print("state file tests ok")
