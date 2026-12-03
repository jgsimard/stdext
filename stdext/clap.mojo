"""Parse command-line options into annotated, defaultable structs."""

from std.builtin._enum import __Enum
from std.builtin.variadics import ParameterList
from std.format import repr
from std.os.path import basename
from std.sys import argv, exit, stderr
from std.utils.numerics import max_finite, min_finite


__union ClapError(Equatable, Writable):
    """A help request or an invalid command-line argument."""

    case help_requested()
    case parsing_error(String)


struct Arg(ImplicitlyCopyable):
    var help: StaticString
    var long: StaticString
    var short: StaticString

    def __init__(
        out self,
        *,
        help: StaticString = "",
        long: StaticString = "",
        short: StaticString = "",
    ):
        self.help = help
        self.long = long
        self.short = short


comptime _NUMBER_DTYPES = [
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
]


def _number_dtype[T: AnyType]() -> DType:
    comptime if T == Int:
        return DType.int
    elif T == UInt:
        return DType.uint
    comptime for dtype in _NUMBER_DTYPES:
        comptime if T == Scalar[dtype]:
            return dtype
    return DType.bool


def _enum_case_name[T: __Enum, index: Int]() -> StaticString:
    comptime names = ParameterList[T._enum_case_names]()
    return StaticString(StringLiteral[names[index]]())


def _enum_choices[T: __Enum]() -> String:
    comptime names = ParameterList[T._enum_case_names]()
    var choices = List[String](capacity=names.length)
    comptime for i in range(names.length):
        choices.append(String(_enum_case_name[T, i]()))
    return String(", ").join(choices)


def _enum_value_name[T: __Enum](value: T) -> String:
    comptime names = ParameterList[T._enum_case_names]()
    var index = value._get_enum_discriminant()
    comptime for i in range(names.length):
        if index == i:
            return String(_enum_case_name[T, i]())
    return "<invalid enum>"


def _parse_enum[
    T: __Enum & Movable & Deinitable
](value: StringSpan, name: StringSpan) raises ClapError -> T:
    comptime names = ParameterList[T._enum_case_names]()
    comptime for i in range(names.length):
        comptime case_name = _enum_case_name[T, i]()
        if value == case_name:
            return T.__enum_init[i]()
    var choices = _enum_choices[T]()
    raise ClapError.parsing_error(
        String(
            t"Invalid value '{value}' for --{name}; expected one of: {choices}"
        )
    )


def _arg_long_name[T: AnyType, index: Int]() -> StaticString:
    comptime metadata = _arg_metadata[T, index]()
    comptime if metadata.long:
        return metadata.long
    return reflect[T].field_names()[index]


def _arg_schema_error[T: AnyType]() -> String:
    """Return the first schema error, for compile-time validation."""
    comptime names = reflect[T].field_names()
    comptime types = reflect[T].field_types()
    comptime for i in range(reflect[T].field_count()):
        comptime metadata = _arg_metadata[T, i]()
        comptime field_name = names[i]
        comptime long_name = _arg_long_name[T, i]()
        comptime if long_name == "help":
            return String(t"Option --help is reserved (field '{field_name}')")
        comptime if metadata.short == "h":
            return String(t"Option -h is reserved (field '{field_name}')")
        comptime for j in range(i):
            comptime previous = _arg_metadata[T, j]()
            comptime previous_name = names[j]
            comptime if long_name == _arg_long_name[T, j]():
                return String(
                    t"Duplicate long option --{long_name} for fields "
                    t"'{previous_name}' and '{field_name}'"
                )
            comptime if metadata.short and metadata.short == previous.short:
                return String(
                    t"Duplicate short option -{metadata.short} for fields "
                    t"'{previous_name}' and '{field_name}'"
                )
        comptime supported = (
            types[i] == Bool
            or types[i] == String
            or conforms_to(types[i], __Enum)
            or _number_dtype[types[i]]() != DType.bool
        )
        comptime if not supported:
            comptime type_name = reflect[types[i]].name()
            return String(
                t"Unsupported CLI field type for '{field_name}': {type_name}"
            )
    return ""


def _negative_number_prefix(value: StringSpan) -> Bool:
    var bytes = value.as_bytes()
    if len(bytes) < 2 or bytes[0] != 45:
        return False
    var second = Int(bytes[1])
    return (48 <= second <= 57) or (
        second == 46 and len(bytes) > 2 and 48 <= Int(bytes[2]) <= 57
    )


def _parse_value[
    T: Movable & Deinitable
](value: StringSpan, name: StringSpan) raises ClapError -> T:
    comptime if conforms_to(T, __Enum):
        return _parse_enum[T](value, name)
    else:
        comptime assert conforms_to(T, ImplicitlyCopyable)
        comptime if T == String:
            return rebind[T](String(value))
        else:
            comptime dtype = _number_dtype[T]()
            comptime if dtype.is_integral():
                return rebind[T](_parse_int[dtype](value, name))
            else:
                return rebind[T](_parse_float[dtype](value, name))


def parse_args[
    T: Defaultable & Movable & Deinitable
](args: Span[StringSpan[_], _]) raises ClapError -> T:
    """Parse options excluding the executable, without printing or exiting.

    Raise ClapError.help_requested() for help at an option position, or
    ClapError.parsing_error(message) for invalid arguments. Use --name=VALUE
    for string values starting with '-'; negative numbers also work separately.
    """
    comptime assert reflect[T].is_struct()
    comptime schema_error = _arg_schema_error[T]()
    comptime assert schema_error == "", schema_error
    var instance = T()
    var i = 0
    while i < len(args):
        var arg = args[i]
        if not arg.startswith("-"):
            raise ClapError.parsing_error(
                String(t"Unexpected positional argument: {arg}")
            )
        var option = arg
        var inline_value = Optional[type_of(arg)]()
        for split in range(arg.byte_length()):
            if arg.as_bytes()[split] == 61:
                option = arg[byte=:split]
                inline_value = arg[byte = split + 1 :]
                break
        if option == "--help" or option == "-h":
            if inline_value:
                raise ClapError.parsing_error(
                    String(t"Arg {option} does not take a value")
                )
            raise ClapError.help_requested()
        var long_option = option.startswith("--")
        var arg_name = option[byte=2:] if long_option else option[byte=1:]
        var matched = False
        comptime for index in range(reflect[T].field_count()):
            comptime field_type = reflect[T].field_types()[index]
            comptime metadata = _arg_metadata[T, index]()
            comptime long_name = _arg_long_name[T, index]()
            var is_long = long_option and arg_name == long_name
            var is_short = (
                not long_option
                and metadata.short
                and arg_name == metadata.short
            )
            if not is_long and not is_short:
                continue
            matched = True
            ref field = reflect[T].field_ref[index](instance)
            comptime assert conforms_to(field_type, Movable)
            comptime assert conforms_to(field_type, Deinitable)
            comptime if field_type == Bool:
                comptime assert conforms_to(field_type, ImplicitlyCopyable)
                if inline_value:
                    raise ClapError.parsing_error(
                        String(t"Arg {option} does not take a value")
                    )
                field = rebind[field_type](True)
            else:
                var value: type_of(arg)
                if inline_value:
                    value = inline_value.take()
                else:
                    if i + 1 >= len(args):
                        raise ClapError.parsing_error(
                            String(t"Arg {option} requires a value")
                        )
                    ref next_value = args[i + 1]
                    var starts_option = next_value.startswith("-")
                    comptime if _number_dtype[field_type]() != DType.bool:
                        starts_option = (
                            starts_option
                            and not _negative_number_prefix(next_value)
                        )
                    if starts_option:
                        raise ClapError.parsing_error(
                            String(
                                t"Arg {option} requires a value; use"
                                t" --{long_name}=VALUE for values starting"
                                t" with '-'"
                            )
                        )
                    i += 1
                    value = args[i]
                field = _parse_value[field_type](value, long_name)
            break
        if not matched:
            raise ClapError.parsing_error(String(t"Unknown arg: {option}"))
        i += 1
    return instance^


def parse_args[
    T: Defaultable & Movable & Deinitable
](args: List[String]) raises ClapError -> T:
    """Parse an owned argument list using borrowed string views."""
    return parse_args[T]([StringSpan(arg) for arg in args])


def cli_parse[T: Defaultable & Movable & Deinitable]() -> T:
    """Parse argv, exiting with status 0 for help or 2 for invalid arguments."""
    var args = argv()
    try:
        return parse_args[T](args[1:])
    except error:
        match error:
            case ClapError.help_requested():
                _print_help[T](args[0])
                exit(0)
            case ClapError.parsing_error(message):
                print(t"error: {message}", file=stderr)
                exit(2)


def _parse_int[
    type: DType
](val: StringSpan, name: StringSpan) raises ClapError -> Scalar[type]:
    # Accumulate an unsigned magnitude so all advertised integer widths work,
    # including UInt256 and the asymmetric signed minimum. Check before each
    # multiply/add so even values wider than UInt256 cannot wrap into range.
    var digits = val.strip()
    var negative = digits.startswith("-")
    if negative or digits.startswith("+"):
        digits = digits[byte=1:]
    if not digits:
        raise ClapError.parsing_error(
            String(t"Invalid integer {val} for --{name}")
        )
    var limit = UInt256(max_finite[type]())
    comptime if type.is_signed():
        if negative:
            limit += 1
    else:
        if negative:
            limit = 0
    var raw = UInt256(0)
    var previous_digit = False
    for byte in digits.as_bytes():
        if byte == 95 and previous_digit:
            previous_digit = False
            continue
        if byte < 48 or byte > 57:
            raise ClapError.parsing_error(
                String(t"Invalid integer {val} for --{name}")
            )
        previous_digit = True
        var digit = UInt256(byte - 48)
        if raw > limit // 10 or (raw == limit // 10 and digit > limit % 10):
            raise ClapError.parsing_error(
                String(t"Value {val} for --{name} is out of bounds for {type}")
            )
        raw = raw * 10 + digit
    if not previous_digit:
        raise ClapError.parsing_error(
            String(t"Invalid integer {val} for --{name}")
        )
    if negative:
        return Scalar[type](UInt256(0) - raw)
    return Scalar[type](raw)


def _parse_float[
    type: DType
](val: StringSpan, name: StringSpan) raises ClapError -> Scalar[type]:
    var raw: Float64
    try:
        raw = atof(val)
    except error:
        raise ClapError.parsing_error(String(error))
    comptime min = Float64(min_finite[type]())
    comptime max = Float64(max_finite[type]())
    if not min <= raw <= max:
        raise ClapError.parsing_error(
            String(
                t"Value {val} for --{name} is out of bounds for {type}:"
                t" [{min}, {max}]"
            )
        )
    return Scalar[type](raw)


def _arg_type_label[T: AnyType]() -> String:
    comptime if T == Bool:
        return ""
    var type_name: String = reflect[T].name()
    comptime dtype = _number_dtype[T]()
    comptime if dtype != DType.bool:
        type_name = (
            String(dtype)
            .replace("uint", "UInt")
            .replace("int", "Int")
            .replace("float", "Float")
        )
    return String(t"<{type_name}>")


def _arg_description[T: AnyType](value: T, help: StaticString) -> String:
    var parts = List[String]()
    if help:
        parts.append(String(help))
    var default_text: String
    comptime if conforms_to(T, __Enum):
        var choices = _enum_choices[T]()
        parts.append(String(t"[choices: {choices}]"))
        default_text = _enum_value_name(value)
    else:
        comptime assert conforms_to(T, Writable)
        comptime if T == String:
            default_text = repr(value)
        else:
            default_text = String(value)
    parts.append(String(t"[default: {default_text}]"))
    return String(" ").join(parts)


def _print_help[T: Defaultable & Deinitable](program: StringSpan):
    var program_name = basename(program)
    print(t"Usage: {program_name} [OPTIONS]")
    print("\nOptions:")

    comptime r = reflect[T]
    var default = T()
    var labels = List[String](capacity=r.field_count() + 1)
    var types = List[String](capacity=r.field_count() + 1)
    var descriptions = List[String](capacity=r.field_count() + 1)
    var help_label = "-h, --help"
    var width = help_label.byte_length()
    var type_width = 0

    comptime for i in range(r.field_count()):
        comptime field_type = r.field_types()[i]
        comptime metadata = _arg_metadata[T, i]()
        comptime long_name = _arg_long_name[T, i]()
        var label = String(t"--{long_name}")
        comptime if metadata.short:
            label = String(t"-{metadata.short}, {label}")
        else:
            label = String(t"    {label}")
        var type_label = _arg_type_label[field_type]()
        ref value = r.field_ref[i](default)
        var description = _arg_description(value, metadata.help)
        if label.byte_length() > width:
            width = label.byte_length()
        if type_label.byte_length() > type_width:
            type_width = type_label.byte_length()
        labels.append(label^)
        types.append(type_label^)
        descriptions.append(description^)

    labels.append(help_label^)
    types.append("")
    descriptions.append("Print help")
    for i in range(len(labels)):
        var padding = " " * (width - labels[i].byte_length() + 2)
        var prefix = String(t"  {labels[i]}{padding}")
        if type_width:
            var type_padding = " " * (type_width - types[i].byte_length() + 2)
            prefix = String(t"{prefix}{types[i]}{type_padding}")
        var lines = descriptions[i].split("\n")
        print(t"{prefix}{lines[0]}")
        for line in range(1, len(lines)):
            var indent = " " * prefix.byte_length()
            print(t"{indent}{lines[line]}")


def _arg_metadata[T: AnyType, field_index: Int]() -> Arg:
    var result = Arg()
    var annotations = reflect[T].field_annotations[field_index]()
    comptime types = type_of(annotations).Ts
    comptime for i in range(types.length):
        comptime if types[i] == Arg:
            result = rebind[Arg](annotations[i])
    return result^
