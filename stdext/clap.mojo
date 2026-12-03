from std.sys import argv, exit
from std.os.path import basename
from std.utils.numerics import max_finite, min_finite
from std.math import clamp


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


comptime _NUMBER_DTYPES: Array[DType, 17] = [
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
        comptime if types[i] != Bool and types[i] != String and _number_dtype[
            types[i]
        ]() == DType.bool:
            comptime type_name = reflect[types[i]].name()
            return String(
                t"Unsupported CLI field type for '{field_name}': {type_name}"
            )
    return ""


def _negative_number_prefix(value: String) -> Bool:
    var bytes = value.as_bytes()
    if len(bytes) < 2 or bytes[0] != 45:
        return False
    var second = Int(bytes[1])
    return (48 <= second <= 57) or (
        second == 46 and len(bytes) > 2 and 48 <= Int(bytes[2]) <= 57
    )


def _parse_value[
    T: ImplicitlyCopyable & Deinitable
](value: String, name: String) raises -> T:
    comptime if T == String:
        return rebind[T](value)
    else:
        comptime dtype = _number_dtype[T]()
        comptime if dtype.is_integral():
            return rebind[T](_parse_int[dtype](value, name))
        else:
            return rebind[T](_parse_float[dtype](value, name))


def parse_args[
    T: Defaultable & Movable & Deinitable
](args: List[String]) raises -> Optional[T]:
    """Parse options excluding the executable, without printing or exiting.

    Return None for a help request at an option position. Use --name=VALUE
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
            raise Error(t"Unexpected positional argument: {arg}")
        var option = arg
        var inline_value = Optional[String]()
        for split in range(arg.byte_length()):
            if arg.as_bytes()[split] == 61:
                option = String(arg[byte=:split])
                inline_value = String(arg[byte = split + 1 :])
                break
        if option == "--help" or option == "-h":
            if inline_value:
                raise Error(t"Arg {option} does not take a value")
            return None
        var arg_name = option[byte=2:] if option.startswith("--") else option[
            byte=1:
        ]
        var matched = False
        comptime for index in range(reflect[T].field_count()):
            comptime field_type = reflect[T].field_types()[index]
            comptime metadata = _arg_metadata[T, index]()
            comptime long_name = _arg_long_name[T, index]()
            var is_long = option.startswith("--") and arg_name == long_name
            var is_short = (
                not option.startswith("--")
                and metadata.short
                and arg_name == metadata.short
            )
            if not is_long and not is_short:
                continue
            matched = True
            ref field = reflect[T].field_ref[index](instance)
            comptime assert conforms_to(field_type, ImplicitlyCopyable)
            comptime assert conforms_to(field_type, Deinitable)
            comptime if field_type == Bool:
                if inline_value:
                    raise Error(t"Arg {option} does not take a value")
                field = rebind[field_type](True)
            else:
                var value: String
                if inline_value:
                    value = inline_value.take()
                else:
                    if i + 1 >= len(args):
                        raise Error(t"Arg {option} requires a value")
                    ref next_value = args[i + 1]
                    var starts_option = next_value.startswith("-")
                    comptime if field_type != String:
                        starts_option = (
                            starts_option
                            and not _negative_number_prefix(next_value)
                        )
                    if starts_option:
                        raise Error(
                            t"Arg {option} requires a value; use"
                            t" --{long_name}=VALUE for values starting with '-'"
                        )
                    i += 1
                    value = args[i]
                field = _parse_value[field_type](value, String(long_name))
            break
        if not matched:
            raise Error(t"Unknown arg: {option}")
        i += 1
    return Optional[T](instance^)


def cli_parse[T: Defaultable & Movable & Deinitable]() raises -> T:
    """Parse process arguments, printing help and exiting for -h/--help."""
    var process_args = argv()
    var args = List[String]()
    for i in range(1, len(process_args)):
        args.append(String(process_args[i]))
    var parsed = parse_args[T](args)
    if not parsed:
        var program = String(process_args[0]) if len(process_args) else String(
            "program"
        )
        _print_help[T](program)
        exit(0)
    return parsed.take()


def _parse_int[
    type: DType
](val: StringSpan, name: String) raises -> Scalar[type]:
    # Accumulate an unsigned magnitude so all advertised integer widths work,
    # including UInt256 and the asymmetric signed minimum. Check before each
    # multiply/add so even values wider than UInt256 cannot wrap into range.
    var digits = val.strip()
    var negative = digits.startswith("-")
    if negative or digits.startswith("+"):
        digits = digits[byte=1:]
    if not digits:
        raise Error(t"Invalid integer {val} for --{name}")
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
            raise Error(t"Invalid integer {val} for --{name}")
        previous_digit = True
        var digit = UInt256(byte - 48)
        if raw > limit // 10 or (raw == limit // 10 and digit > limit % 10):
            raise Error(t"Value {val} for --{name} is out of bounds for {type}")
        raw = raw * 10 + digit
    if not previous_digit:
        raise Error(t"Invalid integer {val} for --{name}")
    if negative:
        return Scalar[type](UInt256(0) - raw)
    return Scalar[type](raw)


def _parse_float[
    type: DType
](val: StringSpan, name: String) raises -> Scalar[type]:
    var raw = atof(val)
    comptime min = Float64(min_finite[type]())
    comptime max = Float64(max_finite[type]())
    if not min <= raw <= max:
        raise Error(
            t"Value {val} for --{name}  is out of bounds for {type} :"
            t" [{min}, {max}]"
        )
    return Scalar[type](raw)


def _print_help[T: Defaultable & Deinitable](program: String):
    print("Command Line Parser Help (-h or --help)")
    var program_name = basename(program)
    print(t"Usage: {program_name} [options]")
    print("\nOptions:")

    comptime r = reflect[T]

    comptime field_names = r.field_names()
    comptime field_types = r.field_types()
    comptime field_count = r.field_count()

    var default = T()

    comptime for i in range(field_count):
        comptime field_name = field_names[i]
        comptime field_type = field_types[i]
        var metadata = _arg_metadata[T, i]()
        var long_name = String(metadata.long)
        if not long_name:
            long_name = field_name

        var tn: String = reflect[field_type].name()

        ref val = reflect[T].field_ref[i](default)

        def _get_padding[S: Writable](a: S, max_pad_len: Int = 10) -> String:
            var len = String(a).byte_length()
            return " " * clamp(max_pad_len - len, 1, max_pad_len)

        var display_name = String(t"--{long_name}")
        if metadata.short:
            display_name = String(t"-{metadata.short}, {display_name}")

        var pad_name = _get_padding(display_name, 14)
        var pad_def = _get_padding(tn)

        comptime assert conforms_to(type_of(val), Writable)

        var help = String(metadata.help)
        if help:
            help = String(t" {help}")
        print(t"{display_name}{pad_name}: {tn} {pad_def}(default: {val}){help}")


def _arg_metadata[T: AnyType, field_index: Int]() -> Arg:
    var result = Arg()
    var annotations = reflect[T].field_annotations[field_index]()
    comptime types = type_of(annotations).Ts
    comptime for i in range(types.length):
        comptime if types[i] == Arg:
            result = rebind[Arg](annotations[i])
    return result^
