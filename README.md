# stdext

Small, reusable Mojo utilities until they belong in the standard library or an
established library. Keep additions focused, independent of applications, and
easy to replace when an upstream equivalent arrives.

Utilities include Clap, a reflection-based command-line parser, and the testing
framework extracted from Bajo: stdlib test discovery and assertions, module
failure aggregation, and a launcher that finds tests automatically. There are
no handwritten subsystem runners or test lists to maintain.

## Use from another project

Add a Pixi path dependency (adjust the path to your stdext checkout):

```toml
[workspace]
channels = ["https://conda.modular.com/max-nightly", "conda-forge"]
platforms = ["linux-64"]
preview = ["pixi-build"]

[dependencies]
stdext = { path = "../stdext" }

[tasks]
test = "stdext-test"
```

The package installs Mojo sources and the `stdext-test` command. Imports such as
`from stdext.testing import TestRunner` work without extra `-I` flags. Source
distribution avoids tying the package to one compiler's precompiled format.
The minimum supported compiler is Mojo `1.3.0.dev2026103105`; the launcher needs
Python 3.11 or later and uses only its standard library.

Create `test/test_example.mojo`:

```mojo
comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal


def test_example() raises:
    assert_equal(6 * 7, 42)
```

Each module exports `TEST_FUNCTIONS`, as in Bajo. Tests are parameterless
`def test_*() raises` functions. Use assertions from `std.testing`; the runner
uses its `TestSuite` to report individual tests with the original module path
and rejects modules that discover no tests.

```bash
pixi run test
pixi run test test/core
pixi run test test/core/test_vec.mojo
pixi run test test/core test/parser
pixi run test --list
pixi run test --build-only
pixi run test --jobs 2
pixi run test --cold
pixi run test --verbose
pixi run test -I src -D MY_TEST_FEATURE=1
pixi run test --mojo-arg=--target-accelerator --mojo-arg=sm_120 test/gpu
```

The launcher defaults to `test/`, falling back to `tests/`. Explicit paths are
relative to the project root, which defaults to the working directory and can
be set with `--root`. Paths such as `clap` also resolve beneath `test/` or
`tests/` when absent at the root, as in Bajo. It finds `test_*.mojo` and
`test_*.py` recursively, sorts and deduplicates selections, and skips hidden
directories and build caches.
Mojo test paths must be valid import paths beneath the project root. Python
files run as scripts with the launcher's Python interpreter, as in Bajo.

Selected Mojo modules build into one executable per subsystem (`test/core`,
`test/parser`, etc.). Builds run concurrently; executables and Python scripts
run sequentially. Only selected files are imported, so selecting CPU tests
does not compile neighboring GPU tests. Module failures, failed compilations,
and Python failures allow later suites to run; the command returns nonzero if
any fail. Missing paths and empty selections also fail. A native crash stops
the current Mojo process; later suites still run.

Executables are cached under `__mojocache__/tests/`. Cache keys include compiler
identity and target, flags, generated entry points, and transitive local Mojo
imports, including packages and additional `-I` directories. `--cold` bypasses
both executable reuse and the compiler cache. `--build-only` compiles Mojo suites
without executing them or Python files. Passing test details are hidden by
default; `--verbose` shows the full output. Failures, skips, and incomplete
output remain visible.

`--jobs` or `STDEXT_TEST_JOBS` controls parallel compilation; the default is
limited by CPU count and available memory. `STDEXT_TEST_THREADS` controls threads
per compiler (default: up to four), and `STDEXT_TEST_OPT_LEVEL` controls
optimization (default: `3`).

Without installing a package, run from your project's root:

```bash
pixi run python /path/to/stdext/stdext/_test_cli.py test
```

For direct Mojo imports from a checkout, add its root with `mojo run -I
/path/to/stdext ...`.

## Migrate Bajo-style tests

Modules exporting `comptime TEST_FUNCTIONS = __functions_in_module()` work
unchanged. Replace the project's shell runner with `stdext-test` and add the
dependency above. Existing handwritten `run_tests.mojo` files are ignored by
automatic discovery. For older modules, replace the parametric `run_tests`
entry point with the `TEST_FUNCTIONS` declaration shown above.

For manually assembled suites, import `TestRunner` and `module_selected` from
`stdext.testing` (the original `stdext.test_runner` import also works). Call
`tests.run_functions[module.TEST_FUNCTIONS]("test/path/test_module.mojo")`
for each module and consume the runner with `tests^.finish()`. The optional
`requires_accelerator=True` and `skip_if_no_accelerator=True` parameters match
Bajo's accelerator handling. Manual compile-time filters use
`STDEXT_TEST_FILTERED` and `STDEXT_TEST_<name>` in place of Bajo's defines.
The existing `TestRunner.run` and `run_module` APIs remain available for manually
assembled legacy suites.

## Develop

All tests are Mojo modules exporting `TEST_FUNCTIONS` and run through
`TestRunner`, including the CLI integration tests. Process tests use Mojo's
native process API to check output and exit status.

```bash
pixi run test          # Clap tests and runner integration tests
pixi run test_cli      # launcher tests only
pixi run test_build    # compile all Mojo suites without running tests
pixi run fmt
pixi build            # build a reusable Conda package
```
