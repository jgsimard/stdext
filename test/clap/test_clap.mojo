comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal, assert_almost_equal, assert_true
from std.utils.numerics import min_finite, max_finite
from stdext.clap import Arg, _arg_metadata, _parse_int, _parse_float


@fieldwise_init
struct Annotated(Defaultable):
    @__annotation(Arg(help="Worker count", long="worker-count", short="w"))
    var workers: Int
    var plain: Bool

    def __init__(out self):
        self.workers = 4
        self.plain = False


def test_metadata_and_unannotated_defaults() raises:
    var metadata = _arg_metadata[Annotated, 0]()
    assert_equal(String(metadata.help), "Worker count")
    assert_equal(String(metadata.long), "worker-count")
    assert_equal(String(metadata.short), "w")
    var plain = _arg_metadata[Annotated, 1]()
    assert_equal(String(plain.help), "")
    assert_equal(String(plain.long), "")
    assert_equal(String(plain.short), "")


def test_signed_integer_types_and_bounds() raises:
    comptime types = (
        DType.int,
        DType.int8,
        DType.int16,
        DType.int32,
        DType.int64,
        DType.int128,
        DType.int256,
    )
    comptime for i in range(len(types)):
        comptime dtype = types[i]
        assert_equal(_parse_int[dtype]("-42", "count"), Scalar[dtype](-42))
        assert_equal(
            _parse_int[dtype](String(min_finite[dtype]()), "count"),
            min_finite[dtype](),
        )
        assert_equal(
            _parse_int[dtype](String(max_finite[dtype]()), "count"),
            max_finite[dtype](),
        )
    assert_equal(_parse_int[DType.int8]("-128", "count"), Int8(-128))
    assert_equal(_parse_int[DType.int8]("127", "count"), Int8(127))
    assert_equal(
        _parse_int[DType.int128](
            "170141183460469231731687303715884105727", "count"
        ),
        Int128(170141183460469231731687303715884105727),
    )
    assert_equal(
        _parse_int[DType.int256](
            "-57896044618658097711785492504343953926634992332820282019728792003956564819968",
            "count",
        ),
        Int256(
            -57896044618658097711785492504343953926634992332820282019728792003956564819968
        ),
    )


def test_unsigned_integer_types_and_bounds() raises:
    comptime types = (
        DType.uint,
        DType.uint8,
        DType.uint16,
        DType.uint32,
        DType.uint64,
        DType.uint128,
        DType.uint256,
    )
    comptime for i in range(len(types)):
        comptime dtype = types[i]
        assert_equal(_parse_int[dtype]("42", "count"), Scalar[dtype](42))
        assert_equal(
            _parse_int[dtype](String(max_finite[dtype]()), "count"),
            max_finite[dtype](),
        )
    assert_equal(_parse_int[DType.uint8]("255", "count"), UInt8(255))
    assert_equal(
        _parse_int[DType.uint64]("18446744073709551615", "count"),
        UInt64(18446744073709551615),
    )
    assert_equal(
        _parse_int[DType.uint256](
            "115792089237316195423570985008687907853269984665640564039457584007913129639935",
            "count",
        ),
        UInt256(
            115792089237316195423570985008687907853269984665640564039457584007913129639935
        ),
    )


def test_integer_signs_whitespace_and_separators() raises:
    assert_equal(_parse_int[DType.int32](" +1_024 ", "count"), Int32(1024))
    assert_equal(_parse_int[DType.int32]("-0", "count"), Int32(0))
    assert_equal(_parse_int[DType.uint32]("-0", "count"), UInt32(0))


def _assert_integer_error[dtype: DType](value: String) raises:
    var failed = False
    try:
        _ = _parse_int[dtype](value, "count")
    except:
        failed = True
    assert_true(failed, String("Expected integer rejection: ") + value)


def test_invalid_and_out_of_range_integers() raises:
    _assert_integer_error[DType.int8]("128")
    _assert_integer_error[DType.int8]("-129")
    _assert_integer_error[DType.uint8]("256")
    _assert_integer_error[DType.uint8]("-1")
    _assert_integer_error[DType.uint256](
        "115792089237316195423570985008687907853269984665640564039457584007913129639936"
    )
    _assert_integer_error[DType.int256](
        "57896044618658097711785492504343953926634992332820282019728792003956564819968"
    )
    _assert_integer_error[DType.int32]("")
    _assert_integer_error[DType.int32]("+")
    _assert_integer_error[DType.int32]("1.5")
    _assert_integer_error[DType.int32]("12x")
    _assert_integer_error[DType.int32]("1__0")
    _assert_integer_error[DType.int32]("_10")
    _assert_integer_error[DType.int32]("10_")
    _assert_integer_error[DType.int256](
        "-57896044618658097711785492504343953926634992332820282019728792003956564819969"
    )


def test_float_types_and_negative_values() raises:
    comptime types = (DType.float16, DType.float32, DType.float64)
    comptime for i in range(len(types)):
        comptime dtype = types[i]
        assert_almost_equal(
            Float64(_parse_float[dtype]("-1.25", "ratio")), -1.25
        )
    assert_almost_equal(_parse_float[DType.float64]("1.5e2", "ratio"), 150.0)
    assert_equal(_parse_float[DType.float16]("65504", "ratio"), Float16(65504))


def _assert_float_error[dtype: DType](value: String) raises:
    var failed = False
    try:
        _ = _parse_float[dtype](value, "ratio")
    except:
        failed = True
    assert_true(failed, String("Expected float rejection: ") + value)


def test_invalid_and_out_of_range_floats() raises:
    _assert_float_error[DType.float16]("65505")
    _assert_float_error[DType.float16]("-65505")
    _assert_float_error[DType.float32]("1e39")
    _assert_float_error[DType.float64]("nan")
    _assert_float_error[DType.float64]("inf")
    _assert_float_error[DType.float64]("nope")
