"""Native process and temporary-file helpers for Mojo integration tests."""

from std.os import Process, getenv, makedirs
from std.os.path import dirname
from std.pathlib import cwd as current_directory
from std.tempfile import mkdtemp
from std.tempfile.tempfile import _rmtree


struct TestDirectory:
    var path: String

    def __init__(out self) raises:
        self.path = mkdtemp(prefix="stdext-tests-")

    def __deinit__(deinit self):
        try:
            _rmtree(self.path)
        except:
            pass


@fieldwise_init
struct CommandResult:
    var code: Int
    var output: String


def shell_quote(value: String) -> String:
    return "'" + value.replace("'", "'\"'\"'") + "'"


def project_root() raises -> String:
    return String(current_directory())


def fixture_path(name: String) raises -> String:
    """Locate a fixture prebuilt by the stdext test launcher."""
    var fixtures = getenv("STDEXT_TEST_FIXTURE_DIR")
    if not fixtures:
        raise Error("Run fixture tests through the stdext test launcher")
    return String(t"{fixtures}/{name}")


def run_fixture(name: String, args: List[String]) raises -> CommandResult:
    """Run a fixture prebuilt by the stdext test launcher."""
    var command: List[String] = [fixture_path(name)]
    for arg in args:
        command.append(arg)
    return run_command(command)


def run_command(args: List[String], cwd: String = "") raises -> CommandResult:
    """Capture merged output and the child's actual exit status."""
    var capture = TestDirectory()
    return _run_command(args, cwd, capture)


def _run_command(
    args: List[String], cwd: String, capture: TestDirectory
) raises -> CommandResult:
    var output_file = capture.path + "/output"
    var command = String()
    if cwd:
        command += "cd " + shell_quote(cwd) + " && "
    command += "exec"
    for arg in args:
        command += " " + shell_quote(arg)
    command += " > " + shell_quote(output_file) + " 2>&1"
    var process = Process.run("sh", ["-c", command])
    var status = process.wait()
    var code = 128
    if status.exit_code:
        code = status.exit_code.value()
    elif status.term_signal:
        code += status.term_signal.value()
    var output: String
    with open(output_file, "r") as file:
        output = file.read()
    return CommandResult(code, output^)


def write_file(path: String, content: String) raises:
    makedirs(dirname(path), exist_ok=True)
    with open(path, "w") as file:
        file.write(content)
