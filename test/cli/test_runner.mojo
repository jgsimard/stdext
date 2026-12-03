"""Verify launcher discovery, builds, caching, output, and failure handling."""

comptime TEST_FUNCTIONS = __functions_in_module()

from std.os import symlink, remove
from test.cli.compiler_fixture import write_compiler_fixture
from test.cli.output_capture import OutputCapture
from stdext.testing import TestRunner
import test.cli.fixtures.failure as failing_fixture
import test.cli.fixtures.empty as empty_fixture
import test.cli.fixtures.success as passing_fixture
from std.os.path import exists
from std.testing import assert_equal, assert_true, assert_false
from test.helpers import (
    TestDirectory,
    CommandResult,
    project_root,
    run_command,
    write_file,
)


struct TestProject:
    var directory: TestDirectory
    var launcher: String
    var compiler: String

    def __init__(out self) raises:
        self.directory = TestDirectory()
        self.launcher = project_root() + "/stdext/_test_cli.py"
        self.compiler = write_compiler_fixture(self.directory.path)
        self.body("")

    def write(self, path: String, source: String = "") raises:
        write_file(self.directory.path + "/" + path, source)

    def body(self, source: String) raises:
        self.write(
            "compiler-body",
            """case "$module" in
    *test_beta.mojo) printf ran > beta-ran ;;
esac
"""
            + source,
        )

    def read(self, path: String) raises -> String:
        with open(self.directory.path + "/" + path, "r") as file:
            return file.read()

    def run(self, args: List[String]) raises -> CommandResult:
        var command: List[String] = [
            "python",
            self.launcher,
            "--root",
            self.directory.path,
            "--jobs",
            "2",
            "--mojo",
            self.compiler,
        ]
        for arg in args:
            command.append(arg)
        return run_command(command, cwd=self.directory.path)

    def has_file(self, path: String) -> Bool:
        return exists(self.directory.path + "/" + path)


def _write_passing_test(project: TestProject, path: String) raises:
    project.write(
        path,
        """comptime TEST_FUNCTIONS = __functions_in_module()
from std.testing import assert_equal

def test_answer() raises:
    assert_equal(6 * 7, 42)
""",
    )


def test_selection_is_sorted_unique_and_skips_caches() raises:
    var project = TestProject()
    project.write("test/b/test_b.mojo")
    project.write("test/a/test_a.mojo")
    project.write("test/.hidden/test_hidden.mojo")
    project.write("test/__mojocache__/test_cached.mojo")
    project.write("test/a/helper.mojo")
    var result = project.run(["--list", "test", "test/a/test_a.mojo"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output, "test/a/test_a.mojo\ntest/b/test_b.mojo\n")
    result = project.run(["--list", "a"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output, "test/a/test_a.mojo\n")
    assert_false(project.has_file("__mojocache__"))


def test_invalid_selections() raises:
    var project = TestProject()
    project.write("empty/helper.mojo")
    project.write("bad-name/test_bad.mojo")
    var paths: List[String] = [
        "missing",
        "empty",
        "empty/helper.mojo",
        "bad-name",
    ]
    for path in paths:
        var result = project.run(["--list", path])
        assert_true(result.code != 0, path + ": " + result.output)
    symlink(
        project_root() + "/test/clap/test_clap.mojo",
        project.directory.path + "/test_link.mojo",
    )
    var result = project.run(["--list", "test_link.mojo"])
    assert_true(result.code != 0, result.output)
    assert_true("outside project root" in result.output, result.output)
    result = project.run(["--jobs", "0", "--list", "bad-name"])
    assert_true(result.code != 0, result.output)
    assert_true("must be positive" in result.output, result.output)
    _write_passing_test(project, "test/valid/test_valid.mojo")
    symlink(
        project_root() + "/test/clap/fixture_cli.mojo",
        project.directory.path + "/test/valid/fixture_outside.mojo",
    )
    result = project.run(["test/valid"])
    assert_true(result.code != 0, result.output)
    assert_true(
        "Fixture file is outside project root" in result.output, result.output
    )


def test_dependency_cache_tracks_imports_and_packages() raises:
    var project = TestProject()
    project.write(
        "test/core/test_example.mojo",
        """comptime TEST_FUNCTIONS = __functions_in_module()
from std.testing import assert_equal
from . import helper
from library import (
    util as renamed,
)
# import fake.comment

def test_answer() raises:
    var text = "import fake.string"
    assert_equal(helper.answer() + renamed.answer(), 42)
""",
    )
    project.write(
        "test/core/helper.mojo", "def answer() -> Int:\n    return 21\n"
    )
    project.write("test/__init__.mojo")
    project.write("library/__init__.mojo")
    project.write("library/util.mojo", "def answer() -> Int:\n    return 21\n")
    project.write("library/unrelated.mojo")
    var result = project.run([])
    assert_equal(result.code, 0, result.output)
    project.write("library/unrelated.mojo", "# Unimported module changed\n")
    result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true("Reusing test/core" in result.output, result.output)
    project.write("test/__init__.mojo", "comptime PACKAGE_VERSION = 2\n")
    result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true("Building test/core:" in result.output, result.output)
    project.body("failed=1\n")
    project.write("library/util.mojo", "def answer() -> Int:\n    return 22\n")
    result = project.run([])
    assert_true(result.code != 0, result.output)
    assert_true("Building test/core:" in result.output, result.output)
    assert_true("FAIL:" in result.output, result.output)


def test_compact_verbose_and_incomplete_output() raises:
    var project = TestProject()
    _write_passing_test(project, "test/alpha/test_alpha.mojo")
    _write_passing_test(project, "test/beta/test_beta.mojo")
    var result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true(
        "Running: test/alpha/test_alpha.mojo" in result.output, result.output
    )
    assert_false("test_answer\n" in result.output, result.output)
    assert_false("Summary [" in result.output, result.output)
    result = project.run(["--verbose"])
    assert_equal(result.code, 0, result.output)
    assert_true("test_answer" in result.output, result.output)
    assert_true("Summary [" in result.output, result.output)
    project.body('printf "incomplete module output\\n"\nexit 7\n')
    project.write(
        "test/alpha/test_alpha.mojo",
        """comptime TEST_FUNCTIONS = __functions_in_module()
from std.ffi import external_call

def test_crash() raises:
    print("incomplete module output", flush=True)
    external_call["_exit", NoneType](Int32(7))
""",
    )
    result = project.run([])
    assert_true(result.code != 0, result.output)
    assert_true("incomplete module output" in result.output, result.output)
    assert_true(
        "Running: test/beta/test_beta.mojo" in result.output, result.output
    )


def test_build_cache_selection_and_failure_continuation() raises:
    var project = TestProject()
    project.write(
        "test/alpha/helper.mojo", "def answer() -> Int:\n    return 42\n"
    )
    project.write(
        "test/alpha/test_alpha.mojo",
        """comptime TEST_FUNCTIONS = __functions_in_module()
from std.testing import assert_equal
from .helper import answer

def test_answer() raises:
    assert_equal(answer(), 42)
""",
    )
    _write_passing_test(project, "test/alpha/test_z_after.mojo")
    project.write(
        "test/beta/test_beta.mojo",
        """comptime TEST_FUNCTIONS = __functions_in_module()

def test_beta() raises:
    with open("beta-ran", "w") as file:
        file.write("ran")
""",
    )
    var result = project.run(["--build-only"])
    assert_equal(result.code, 0, result.output)
    assert_true("Building test/alpha:" in result.output, result.output)
    assert_false(project.has_file("beta-ran"))
    result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true("Reusing test/alpha" in result.output, result.output)
    assert_true("Reusing test/beta" in result.output, result.output)
    assert_true(project.has_file("beta-ran"))
    remove(project.directory.path + "/beta-ran")
    project.body('case "$module" in *test_alpha.mojo) failed=1 ;; esac\n')
    project.write(
        "test/alpha/helper.mojo", "def answer() -> Int:\n    return 43\n"
    )
    result = project.run([])
    assert_true(result.code != 0, result.output)
    assert_true("Building test/alpha:" in result.output, result.output)
    assert_true("Reusing test/beta" in result.output, result.output)
    assert_true("FAIL:" in result.output, result.output)
    assert_true(
        "Running: test/alpha/test_z_after.mojo" in result.output, result.output
    )
    assert_true(
        "Running: test/beta/test_beta.mojo" in result.output, result.output
    )
    assert_true(project.has_file("beta-ran"))
    remove(project.directory.path + "/beta-ran")
    project.write("compile-fails")
    project.write("test/alpha/test_broken.mojo", "this is invalid Mojo\n")
    result = project.run(["test/beta", "test/alpha/test_broken.mojo"])
    assert_true(result.code != 0, result.output)
    assert_true(project.has_file("beta-ran"))
    result = project.run(["test/beta"])
    assert_equal(result.code, 0, result.output)
    remove(project.directory.path + "/compile-fails")
    project.body("")
    result = project.run(["--cold", "--build-only", "test/beta"])
    assert_equal(result.code, 0, result.output)
    assert_true("Building test/beta:" in result.output, result.output)
    assert_true("compiler-cache" in project.read("compiler-calls"))
    result = project.run(["--build-only", "-D", "CACHE_FLAG=1", "test/beta"])
    assert_equal(result.code, 0, result.output)
    assert_true("Building test/beta:" in result.output, result.output)
    assert_true("CACHE_FLAG=1" in project.read("compiler-calls"))
    project.body('printf "No Mojo tests discovered in module\\n"\nfailed=1\n')
    project.write(
        "test/empty/test_empty.mojo",
        "comptime TEST_FUNCTIONS = __functions_in_module()\n",
    )
    result = project.run(["test/empty"])
    assert_true(result.code != 0, result.output)
    assert_true("No Mojo tests discovered" in result.output, result.output)


def test_mojo_discovery_and_failure_continuation() raises:
    var capture = OutputCapture()
    var tests = TestRunner()
    tests.run_functions[failing_fixture.TEST_FUNCTIONS]("fixtures/failure.mojo")
    tests.run_functions[empty_fixture.TEST_FUNCTIONS]("fixtures/empty.mojo")
    tests.run_functions[passing_fixture.TEST_FUNCTIONS]("fixtures/success.mojo")
    var modules = tests.modules
    var failures = tests.failures
    var finish_failed = False
    try:
        tests^.finish()
    except:
        finish_failed = True
    var output = capture.finish()
    assert_equal(modules, 3)
    assert_equal(failures, 2)
    assert_true(finish_failed)
    assert_true("intentional fixture failure" in output, output)
    assert_true("No Mojo tests discovered" in output, output)
    assert_true("fixture success" in output, output)


def test_fixture_builds_are_cached_and_finish_before_tests_run() raises:
    var project = TestProject()
    _write_passing_test(project, "test/alpha/test_alpha.mojo")
    _write_passing_test(project, "test/beta/test_beta.mojo")
    project.write(
        "test/alpha/helper.mojo", "def answer() -> Int:\n    return 42\n"
    )
    project.write(
        "test/alpha/fixture_tool.mojo",
        """from test.alpha.helper import answer

def main() raises:
    print(answer())
""",
    )
    project.body(
        """case "$module" in
    test/alpha/*)
        if [ ! -x "$STDEXT_TEST_FIXTURE_DIR/test/alpha/fixture_tool" ]; then
            failed=1
        fi
        printf ran > alpha-ran
        ;;
esac
"""
    )
    var result = project.run(["--build-only"])
    assert_equal(result.code, 0, result.output)
    assert_true(
        "Building fixtures/test/alpha/fixture_tool:" in result.output,
        result.output,
    )
    assert_false(project.has_file("alpha-ran"))
    assert_true(
        project.directory.path + "/test/alpha/fixture_tool.mojo"
        in project.read("compiler-calls")
    )
    result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true(
        "Reusing fixtures/test/alpha/fixture_tool" in result.output,
        result.output,
    )
    assert_true(project.has_file("alpha-ran"))
    project.write(
        "test/alpha/helper.mojo", "def answer() -> Int:\n    return 43\n"
    )
    result = project.run([])
    assert_equal(result.code, 0, result.output)
    assert_true(
        "Building fixtures/test/alpha/fixture_tool:" in result.output,
        result.output,
    )
    assert_true("Reusing test/alpha" in result.output, result.output)
    remove(project.directory.path + "/alpha-ran")
    remove(project.directory.path + "/beta-ran")
    project.write("compile-fails")
    project.write(
        "test/alpha/helper.mojo", "def answer() -> Int:\n    return 44\n"
    )
    result = project.run([])
    assert_true(result.code != 0, result.output)
    assert_true(
        "Skipping Mojo tests in: test/alpha" in result.output, result.output
    )
    assert_false(project.has_file("alpha-ran"))
    assert_true(project.has_file("beta-ran"))
