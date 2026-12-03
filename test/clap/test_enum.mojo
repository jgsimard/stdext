comptime TEST_FUNCTIONS = __functions_in_module()

from std.os import getenv
from std.testing import assert_equal, assert_true, assert_false
from stdext.clap import parse_args, _arg_schema_error, _print_help
from test.clap.enum_options import Food, EnumOptions
from test.cli.output_capture import OutputCapture
from test.helpers import CommandResult, run_command


__enum PlainFood:
    case patate
    case carrot


struct PlainOptions(Defaultable):
    var food: PlainFood

    def __init__(out self):
        self.food = materialize[PlainFood.patate]()


__union Payload:
    case number(Int)


struct PayloadOptions:
    var choice: Payload


def _assert_enum_error(value: String) raises:
    try:
        _ = parse_args[EnumOptions](["--food", value])
    except error:
        var message = String(error)
        assert_true("--food" in message, message)
        assert_true(
            "expected one of: patate, Carotte, VERY_SLOW" in message, message
        )
        return
    raise Error(t"Enum unexpectedly accepted '{value}'")


def _run_enum_cli(args: List[String]) raises -> CommandResult:
    var fixtures = getenv("STDEXT_TEST_FIXTURE_DIR")
    assert_true(Bool(fixtures))
    var command: List[String] = [fixtures + "/test/clap/fixture_enum"]
    for arg in args:
        command.append(arg)
    return run_command(command)


def test_enum_fields_are_valid_schema_without_writable() raises:
    assert_false(conforms_to(Food, Writable))
    assert_equal(_arg_schema_error[EnumOptions](), "")
    assert_equal(_arg_schema_error[PlainOptions](), "")


def test_enum_defaults_and_exact_case_names() raises:
    var defaults = parse_args[EnumOptions]([])
    assert_true(defaults.value().food == Food.patate)
    var values: List[String] = ["patate", "Carotte", "VERY_SLOW"]
    for i in range(len(values)):
        var parsed = parse_args[EnumOptions](["--food", values[i]])
        assert_equal(parsed.value().food._get_enum_discriminant(), i)


def test_enum_short_equals_and_repeated_options() raises:
    var parsed = parse_args[EnumOptions](["--food=Carotte", "-f", "VERY_SLOW"])
    assert_true(parsed.value().food == Food.VERY_SLOW)
    parsed = parse_args[EnumOptions](["-f=patate"])
    assert_true(parsed.value().food == Food.patate)


def test_enum_rejects_case_changes_normalization_prefixes_and_numbers() raises:
    var invalid: List[String] = [
        "Patate",
        "PATATE",
        "carotte",
        "very-slow",
        "very_slow",
        "VERY-SLOW",
        "pat",
        "Food.patate",
        "1",
        "",
        " patate ",
    ]
    for value in invalid:
        _assert_enum_error(value)


def test_plain_enum_needs_no_explicit_traits() raises:
    assert_false(conforms_to(PlainFood, Writable))
    var parsed = parse_args[PlainOptions](["--food", "carrot"])
    var options = parsed.take()
    assert_equal(options.food._get_enum_discriminant(), 1)


def test_enum_help_lists_exact_choices_and_default() raises:
    var capture = OutputCapture()
    _print_help[EnumOptions]("food")
    var output = capture.finish()
    assert_true("--food" in output, output)
    assert_true("[choices: patate, Carotte, VERY_SLOW]" in output, output)
    assert_true("[default: patate]" in output, output)
    assert_false("Food.patate" in output, output)


def test_plain_enum_help_needs_no_writable() raises:
    var capture = OutputCapture()
    _print_help[PlainOptions]("food")
    var output = capture.finish()
    assert_true("[choices: patate, carrot]" in output, output)
    assert_true("[default: patate]" in output, output)


def test_payload_unions_are_rejected_as_cli_fields() raises:
    var error = _arg_schema_error[PayloadOptions]()
    assert_true("Unsupported CLI field type for 'choice'" in error, error)


def test_enum_cli_parses_names_and_reports_invalid_choices() raises:
    var result = _run_enum_cli(["--food", "Carotte"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "1")
    result = _run_enum_cli(["-f=VERY_SLOW"])
    assert_equal(result.code, 0, result.output)
    assert_equal(result.output.strip(), "2")
    result = _run_enum_cli(["--food=PATATE"])
    assert_true(result.code != 0, result.output)
    assert_true(
        "expected one of: patate, Carotte, VERY_SLOW" in result.output,
        result.output,
    )


def test_enum_cli_help_and_missing_values() raises:
    var result = _run_enum_cli(["-h"])
    assert_equal(result.code, 0, result.output)
    assert_true(
        "[choices: patate, Carotte, VERY_SLOW]" in result.output, result.output
    )
    result = _run_enum_cli(["--food", "--help"])
    assert_true(result.code != 0, result.output)
    assert_true("requires a value" in result.output, result.output)
    assert_false("Usage:" in result.output, result.output)
