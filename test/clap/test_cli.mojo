"""Exercise Clap's public argv parser and help exit in child processes."""

comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_true, assert_false
from std.os import getenv
from test.helpers import CommandResult, run_command


struct CliFixture:
    var executable: String

    def __init__(out self) raises:
        var fixtures = getenv("STDEXT_TEST_FIXTURE_DIR")
        assert_true(
            Bool(fixtures), "Run CLI tests through the stdext test launcher"
        )
        self.executable = fixtures + "/test/clap/fixture_cli"

    def run(self, args: List[String]) raises -> CommandResult:
        var command: List[String] = [self.executable]
        for arg in args:
            command.append(arg)
        return run_command(command)


def test_cli_defaults() raises:
    var fixture = CliFixture()
    var result = fixture.run([])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "app 4 False 1.25 8080")


def test_cli_long_options() raises:
    var fixture = CliFixture()
    var result = fixture.run(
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
    var fixture = CliFixture()
    var result = fixture.run(["-n", "demo", "-w", "-3", "-v"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "demo -3 True 1.25 8080")


def test_cli_last_value_wins_and_empty_strings() raises:
    var fixture = CliFixture()
    var result = fixture.run(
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
    var fixture = CliFixture()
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
        var result = fixture.run([option])
        assert_true(result.code != 0, option + ": " + result.output)
        assert_true("Unknown arg" in result.output, result.output)


def test_cli_positional_argument() raises:
    var fixture = CliFixture()
    var result = fixture.run(["file.txt"])
    assert_true(result.code != 0, result.output)
    assert_true(
        "Unexpected positional argument" in result.output, result.output
    )


def test_cli_missing_value() raises:
    var fixture = CliFixture()
    var options: List[String] = ["--name", "--worker-count", "-n", "-w"]
    for option in options:
        var result = fixture.run([option])
        assert_true(result.code != 0, option + ": " + result.output)
        assert_true("requires a value" in result.output, result.output)


def _assert_cli_error(fixture: CliFixture, args: List[String]) raises:
    var result = fixture.run(args)
    assert_true(result.code != 0, result.output)


def test_cli_invalid_and_out_of_range_values() raises:
    var fixture = CliFixture()
    _assert_cli_error(fixture, ["--port", "65536"])
    _assert_cli_error(fixture, ["--port", "-1"])
    _assert_cli_error(fixture, ["--ratio", "nan"])
    _assert_cli_error(fixture, ["--ratio", "inf"])
    _assert_cli_error(fixture, ["--ratio", "nope"])
    _assert_cli_error(fixture, ["-w", "1.5"])


def test_cli_help() raises:
    var fixture = CliFixture()
    var flags: List[String] = ["--help", "-h"]
    for flag in flags:
        var result = fixture.run([flag])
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
    var fixture = CliFixture()
    var flags: List[String] = ["--verbose", "--help", "-h"]
    for flag in flags:
        var result = fixture.run(["--name", flag])
        assert_true(result.code != 0, result.output)
        assert_true("requires a value" in result.output, result.output)
        assert_false("Usage:" in result.output, result.output)


def test_cli_equals_values_preserve_help_names() raises:
    var fixture = CliFixture()
    var values: List[String] = ["--help", "-h", "--verbose", "a=b", ""]
    for value in values:
        var result = fixture.run(["--name=" + value])
        assert_equal(result.code, 0, result.output)
        var expected = value + " 4 False 1.25 8080"
        assert_equal(result.output.strip(), expected.strip())
