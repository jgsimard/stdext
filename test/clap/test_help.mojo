comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_true, assert_false
from stdext.clap import Arg, _print_help
from test.cli.output_capture import OutputCapture


struct HelpOptions(Defaultable):
    @__annotation(Arg(short="n", help="Name to greet"))
    var name: String

    @__annotation(
        Arg(
            long="an-extraordinarily-long-option",
            help="First line\nSecond line",
        )
    )
    var count: UInt16

    def __init__(out self):
        self.name = "hello\nworld"
        self.count = 2


def _text_column(output: String, text: String) raises -> Int:
    for line in output.split("\n"):
        if text in line:
            return line.split(text)[0].byte_length()
    raise Error(t"Missing help text: {text}")


def test_help_aligns_long_options_and_multiline_descriptions() raises:
    var capture = OutputCapture()
    _print_help[HelpOptions]("/tmp/pretty-help")
    var output = capture.finish()
    assert_true("Usage: pretty-help [OPTIONS]" in output, output)
    assert_true("--an-extraordinarily-long-option" in output, output)
    assert_equal(
        _text_column(output, "<String>"), _text_column(output, "<UInt16>")
    )
    assert_true("[default: 'hello\\nworld']" in output, output)
    assert_false("\nworld" in output, output)
    var column = _text_column(output, "Name to greet")
    assert_equal(_text_column(output, "First line"), column)
    assert_equal(_text_column(output, "Second line"), column)
    assert_equal(_text_column(output, "Print help"), column)
