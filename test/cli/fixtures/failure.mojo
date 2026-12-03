comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_true


def test_failure() raises:
    assert_true(False, "intentional fixture failure")
