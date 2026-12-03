# stdext

Small, reusable Mojo utilities.

## Use from another project

Add stdext to your project's `pixi.toml`:

```toml
[workspace]
channels = ["https://conda.modular.com/max-nightly", "conda-forge"]
platforms = ["linux-64"]
preview = ["pixi-build"]

[dependencies]
stdext = { git = "https://github.com/jgsimard/stdext.git", branch = "main" }

[tasks]
test = "stdext-test"
```

Run `pixi install`. The package provides Mojo imports and the `stdext-test` command.

## `stdext.clap`

Parse command-line options into a defaultable struct. Supports strings, numbers,
boolean flags, `__enum` fields, and `-h` / `--help`. Use `Arg` annotations for aliases
and help text. Enum values match case names exactly (`case patate` accepts
`patate`); help lists the choices. Enums do not need `Writable`.
Use `--name=VALUE` for values starting with `-`. For explicit option lists,
`parse_args[T](args)` returns an `Optional[T]` (`None` requests help) without
printing or exiting.

```mojo
from stdext.clap import Arg, cli_parse


struct Options(Defaultable):
    @__annotation(Arg(short="n", help="Name to greet"))
    var name: String

    def __init__(out self):
        self.name = "world"


def main() raises:
    var options = cli_parse[Options]()
    print("Hello,", options.name)
```

Save as `app.mojo` and run:

```bash
pixi run mojo run app.mojo --name Mojo
pixi run mojo run app.mojo -n Mojo
```

## `stdext.testing` and `stdext.test_runner`

Discover tests and collect module failures with `TestRunner`, available from
both modules. The `stdext-test` launcher handles discovery and running suites.

Create `test/test_example.mojo`:

```mojo
comptime TEST_FUNCTIONS = __functions_in_module()

from std.testing import assert_equal


def test_example() raises:
    assert_equal(6 * 7, 42)
```

Run all tests or select a file:

```bash
pixi run test
pixi run test test/test_example.mojo
```
