comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_true
from stdext.clap import Arg, _arg_schema_error


struct AliasSchema[
    first_long: StaticString = "",
    second_long: StaticString = "",
    first_short: StaticString = "",
    second_short: StaticString = "",
]:
    @__annotation(Arg(long=Self.first_long, short=Self.first_short))
    var first: Int

    @__annotation(Arg(long=Self.second_long, short=Self.second_short))
    var second: Int


struct UnsupportedSchema:
    var values: List[Int]


def test_duplicate_long_aliases_are_rejected() raises:
    var error = _arg_schema_error[AliasSchema["shared", "shared"]]()
    assert_true("Duplicate long option --shared" in error, error)
    assert_true("'first' and 'second'" in error, error)


def test_duplicate_short_aliases_are_rejected() raises:
    var error = _arg_schema_error[AliasSchema["", "", "x", "x"]]()
    assert_true("Duplicate short option -x" in error, error)
    assert_true("'first' and 'second'" in error, error)


def test_long_alias_cannot_shadow_a_default_field_name() raises:
    var error = _arg_schema_error[AliasSchema["second"]]()
    assert_true("Duplicate long option --second" in error, error)
    error = _arg_schema_error[AliasSchema["", "first"]]()
    assert_true("Duplicate long option --first" in error, error)


def test_omitted_short_aliases_and_distinct_prefixes_are_valid() raises:
    assert_equal(_arg_schema_error[AliasSchema[]](), "")
    assert_equal(_arg_schema_error[AliasSchema["x", "other", "a", "x"]](), "")
    assert_equal(_arg_schema_error[AliasSchema["x", "other", "x", "y"]](), "")


def test_help_aliases_are_reserved() raises:
    var error = _arg_schema_error[AliasSchema["help"]]()
    assert_true("--help is reserved" in error, error)
    error = _arg_schema_error[AliasSchema["", "", "h"]]()
    assert_true("-h is reserved" in error, error)


def test_unsupported_field_types_are_rejected() raises:
    var error = _arg_schema_error[UnsupportedSchema]()
    assert_true("Unsupported CLI field type for 'values'" in error, error)
