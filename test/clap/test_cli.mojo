"""Exercise Clap's public argv parser and help exit in child processes."""

comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_true, assert_false
from test.helpers import (
    CommandResult,
    TestDirectory,
    fixture_path,
    run_command,
    run_fixture,
)


def _run_cli(args: List[String]) raises -> CommandResult:
    return run_fixture("test/clap/fixture_cli", args)


def test_cli_defaults() raises:
    var result = _run_cli([])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "app 4 False 1.25 8080")


def test_cli_long_options() raises:
    var result = _run_cli(
        [
            "--name",
            "demo",
            "--worker-count",
            "8",
            "--verbose",
            "--ratio",
            "-2.5",
            "--port",
            "65535",
        ]
    )
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "demo 8 True -2.5 65535")


def test_cli_short_options() raises:
    var result = _run_cli(["-n", "demo", "-w", "-3", "-v"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "demo -3 True 1.25 8080")


def test_cli_last_value_wins_and_empty_strings() raises:
    var result = _run_cli(
        [
            "--name",
            "first",
            "-n",
            "",
            "--worker-count",
            "1",
            "-w",
            "2",
        ]
    )
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "2 False 1.25 8080")


def test_cli_unknown_and_malformed_options() raises:
    var options: List[String] = [
        "--unknown",
        "--workers",
        "-name",
        "---name",
        "-",
        "--",
        "--unknown=value",
    ]
    for option in options:
        var result = _run_cli([option])
        assert_true(result.code != 0, String(t"{option}: {result.output}"))
        assert_true("Unknown arg" in result.output, result.output)


def test_cli_positional_argument() raises:
    var result = _run_cli(["file.txt"])
    assert_true(result.code != 0, result.output)
    assert_true(
        "Unexpected positional argument" in result.output, result.output
    )


def test_cli_missing_value() raises:
    var options: List[String] = ["--name", "--worker-count", "-n", "-w"]
    for option in options:
        var result = _run_cli([option])
        assert_true(result.code != 0, String(t"{option}: {result.output}"))
        assert_true("requires a value" in result.output, result.output)


def _assert_cli_error(args: List[String]) raises:
    var result = _run_cli(args)
    assert_equal(result.code, 2, result.output)
    assert_true(result.output.startswith("error: "), result.output)
    assert_false("Unhandled exception" in result.output, result.output)


def test_cli_invalid_and_out_of_range_values() raises:
    _assert_cli_error(["--port", "65536"])
    _assert_cli_error(["--port", "-1"])
    _assert_cli_error(["--ratio", "nan"])
    _assert_cli_error(["--ratio", "inf"])
    _assert_cli_error(["--ratio", "nope"])
    _assert_cli_error(["-w", "1.5"])


def test_cli_help() raises:
    var flags: List[String] = ["--help", "-h"]
    for flag in flags:
        var result = _run_cli([flag])
        assert_equal(result.code, 0, result.output)
        assert_true(
            "Usage: fixture_cli [OPTIONS]" in result.output, result.output
        )
        assert_true("-n, --name" in result.output, result.output)
        assert_true("-w, --worker-count" in result.output, result.output)
        assert_true("Worker count" in result.output, result.output)
        assert_true("default: 4" in result.output, result.output)
        assert_true("<UInt16>" in result.output, result.output)
        assert_true("<Float64>" in result.output, result.output)
        assert_false("SIMD[" in result.output, result.output)
        assert_true("-h, --help" in result.output, result.output)
        assert_true("Print help" in result.output, result.output)
        assert_true("[default: 'app']" in result.output, result.output)
        assert_false("<Bool>" in result.output, result.output)
        assert_false("--workers" in result.output, result.output)


def test_cli_does_not_swallow_flags_as_values() raises:
    var flags: List[String] = ["--verbose", "--help", "-h"]
    for flag in flags:
        var result = _run_cli(["--name", flag])
        assert_true(result.code != 0, result.output)
        assert_true("requires a value" in result.output, result.output)
        assert_false("Usage:" in result.output, result.output)


def test_cli_equals_values_preserve_help_names() raises:
    var values: List[String] = ["--help", "-h", "--verbose", "a=b", ""]
    for value in values:
        var result = _run_cli([String(t"--name={value}")])
        assert_equal(result.code, 0, result.output)
        var expected = String(t"{value} 4 False 1.25 8080")
        assert_equal(result.output.strip(), expected.strip())


def _assert_cli_streams(directory: TestDirectory) raises:
    var executable = fixture_path("test/clap/fixture_cli")
    var errors = directory.path + "/errors"
    var flags: List[String] = ["--unknown", "--help"]
    for flag in flags:
        var result = run_command(
            ["sh", "-c", 'exec "$0" "$2" 2> "$1"', executable, errors, flag]
        )
        var diagnostic: String
        with open(errors, "r") as file:
            diagnostic = file.read()
        if flag == "--help":
            assert_equal(result.code, 0, result.output)
            assert_true(result.output.startswith("Usage:"), result.output)
            assert_equal(diagnostic, "")
        else:
            assert_equal(result.code, 2, diagnostic)
            assert_equal(result.output, "")
            assert_equal(diagnostic, "error: Unknown arg: --unknown\n")


def test_cli_uses_stdout_for_help_and_stderr_for_errors() raises:
    var directory = TestDirectory()
    _assert_cli_streams(directory)
