"""A deterministic compiler stand-in for launcher orchestration tests.

The tests assert discovery, cache invalidation, command forwarding, and output
handling. Native fixture modules exercise Mojo discovery and failure aggregation.
"""

from std.testing import assert_equal
from test.helpers import run_command, write_file


def write_compiler_fixture(root: String) raises -> String:
    var compiler = root + "/compiler"
    write_file(
        compiler,
        r"""#!/bin/sh
set -eu
for arg in "$@"; do
    case "$arg" in
        --version) printf 'stdext compiler fixture 1\n'; exit 0 ;;
        --print-effective-target) printf 'fixture target\n'; exit 0 ;;
    esac
done
[ "$1" = build ]
printf '%s\n' "cache=${MODULAR_CACHE_DIR-}" "$@" >> compiler-calls
if [ -f compile-fails ]; then
    printf 'fixture compilation failed\n'
    exit 1
fi
source_file=
output=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) shift; output=$1 ;;
        *.mojo) source_file=$1 ;;
    esac
    shift
done
printf '#!/bin/sh\nfailures=0\n' > "$output"
while IFS= read -r line; do
    case "$line" in
        *tests.run_functions*)
            module=${line#*\"}
            module=${module%%\"*}
            printf 'module="%s"\nprintf "\\nRunning: %%s\\n" "$module"\nfailed=0\n' "$module" >> "$output"
            cat compiler-body >> "$output"
            cat >> "$output" <<'REPORT'
if [ "$failed" = 0 ]; then
    printf '    PASS [ 0.001 ] test_answer\n'
    printf 'Summary [ 0.001 ] 1 tests run: 1 passed , 0 failed , 0 skipped\n'
else
    printf 'FAIL: %s\n' "$module"
    printf 'Summary [ 0.001 ] 1 tests run: 0 passed , 1 failed , 0 skipped\n'
    failures=1
fi
REPORT
            ;;
    esac
done < "$source_file"
printf 'exit "$failures"\n' >> "$output"
chmod +x "$output"
""",
    )
    var result = run_command(["chmod", "+x", compiler])
    assert_equal(result.code, 0, result.output)
    return compiler^
