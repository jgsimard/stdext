comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_true, assert_false, assert_raises
from std.utils.numerics import max_finite
from stdext.clap import ClapError, parse_args
from test.clap.config import Config
from test.output_capture import OutputCapture


struct NumericOptions[dtype: DType](Defaultable):
    var value: Scalar[Self.dtype]

    def __init__(out self):
        self.value = 0


struct UnsignedOptions(Defaultable):
    var value: UInt

    def __init__(out self):
        self.value = 0


def _assert_parse_error(args: List[String], message: String) raises:
    with assert_raises(contains=message):
        _ = parse_args[Config](args)


def _assert_help_request(args: List[String]) raises:
    with assert_raises[ClapError](error=ClapError.help_requested()):
        _ = parse_args[Config](args)


def test_explicit_arguments_return_a_config() raises:
    var options = parse_args[Config](
        [
            "--name=demo",
            "-w",
            "-3",
            "--verbose",
            "--ratio",
            "-.5",
        ]
    )
    assert_equal(options.name, "demo")
    assert_equal(options.workers, -3)
    assert_true(options.verbose)
    assert_equal(options.ratio, -0.5)


def test_help_is_recoverable_and_only_recognized_as_an_option() raises:
    _assert_help_request(["--help"])
    _assert_help_request(["-h"])
    _assert_help_request(["--name", "demo", "--help"])
    _assert_parse_error(["--name", "--help"], "requires a value")
    _assert_parse_error(["--unknown", "--help"], "Unknown arg")
    _assert_parse_error(["file.txt", "--help"], "Unexpected positional")


def test_parsing_and_help_requests_do_not_print() raises:
    var capture = OutputCapture()
    _assert_help_request(["--help"])
    _assert_parse_error(["--unknown"], "Unknown arg")
    var options = parse_args[Config]([])
    assert_equal(options.name, "app")
    assert_equal(capture.finish(), "")


def _parse_temporary_string_spans() raises ClapError -> Config:
    var text = String("--name=borrowed")
    var views: List[StringSpan[origin_of(text)]] = [StringSpan(text)]
    return parse_args[Config](views)


def test_borrowed_string_spans_return_a_config() raises:
    var options = _parse_temporary_string_spans()
    assert_equal(options.name, "borrowed")


def test_equals_values_preserve_help_names_hyphens_and_empty_strings() raises:
    var values: List[String] = ["--help", "-h", "--verbose", "a=b", "", "-3"]
    for value in values:
        var options = parse_args[Config](["--name=" + value])
        assert_equal(options.name, value)
        assert_false(options.verbose)
    var short = parse_args[Config](["-n=--help"])
    assert_equal(short.name, "--help")


def test_separate_values_cannot_consume_an_option() raises:
    var options: List[String] = [
        "--name",
        "-n",
        "--worker-count",
        "-w",
        "--ratio",
        "--port",
    ]
    var flags: List[String] = [
        "--verbose",
        "-v",
        "--help",
        "-h",
        "--unknown",
        "--",
    ]
    for option in options:
        for flag in flags:
            _assert_parse_error([option, flag], "requires a value")


def test_boolean_and_help_flags_reject_attached_values() raises:
    var options: List[String] = [
        "--verbose=true",
        "--verbose=false",
        "--verbose=",
        "-v=true",
        "--help=x",
        "-h=",
    ]
    for option in options:
        _assert_parse_error([option], "does not take a value")


def test_numeric_field_dispatch_uses_scalar_types() raises:
    comptime dtypes = (
        DType.int,
        DType.int8,
        DType.int16,
        DType.int32,
        DType.int64,
        DType.int128,
        DType.int256,
        DType.uint,
        DType.uint8,
        DType.uint16,
        DType.uint32,
        DType.uint64,
        DType.uint128,
        DType.uint256,
        DType.float16,
        DType.float32,
        DType.float64,
    )
    comptime for i in range(len(dtypes)):
        comptime dtype = dtypes[i]
        var parsed = parse_args[NumericOptions[dtype]](["--value", "42"])
        assert_equal(parsed.value, Scalar[dtype](42))
    var unsigned = parse_args[UnsignedOptions](["--value=42"])
    assert_equal(unsigned.value, UInt(42))
    var wide = parse_args[NumericOptions[DType.uint256]](
        [
            "--value",
            String(max_finite[DType.uint256]()),
        ]
    )
    assert_equal(wide.value, max_finite[DType.uint256]())
