"""Collect module failures while allowing the remaining tests to run."""

from std.sys import has_accelerator, is_defined
from std.reflection import SourceLocation
from std.testing import TestSuite


def module_selected[name: StaticString]() -> Bool:
    """Select a module using optional STDEXT_TEST_* compile-time defines."""
    return (
        not is_defined["STDEXT_TEST_FILTERED"]()
        or is_defined["STDEXT_TEST_" + name]()
    )


struct TestRunner(
    Deinitable where (False, "Call tests^.finish() to report all test results")
):
    """Run module entry points and report failures after all modules finish."""

    var modules: Int
    var failures: Int

    def __init__(out self):
        """Create an empty runner."""
        self.modules = 0
        self.failures = 0

    def run[Fn: def() raises -> None](mut self, name: String, test: Fn):
        """Run a module, recording its failure without stopping later modules.
        """
        self.modules += 1
        print("\nRunning:", name)
        try:
            test()
        except error:
            self.failures += 1
            print("FAIL:", name, error)

    def run_functions[
        functions: Tuple,
        *,
        requires_accelerator: Bool = False,
        skip_if_no_accelerator: Bool = False,
    ](mut self, name: StaticString):
        """Discover exported tests and report their source module, as in Bajo.
        """

        def run_discovered() raises {imm}:
            comptime if skip_if_no_accelerator and not has_accelerator():
                print("SKIP:", name, "(no accelerator)")
            else:
                comptime if requires_accelerator and not has_accelerator():
                    raise Error("No accelerator found")
                var suite = TestSuite.discover_tests[functions](
                    location=SourceLocation(1, 1, name)
                )
                if len(suite.tests) == 0:
                    suite^.abandon()
                    raise Error("No Mojo tests discovered in module")
                suite^.run()

        self.run(String(name), run_discovered)

    def finish(deinit self) raises:
        """Consume the runner and raise if any module failed or none ran."""
        print("\nRan", self.modules, "test modules;", self.failures, "failed.")
        if self.modules == 0:
            raise Error("No Mojo test modules selected")
        if self.failures > 0:
            raise Error("Mojo tests failed")
