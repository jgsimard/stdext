"""Discover project tests and generate temporary Mojo suite entry points.

Run from any project with ``python /path/to/stdext/stdext/_test_cli.py`` or,
after installing the Pixi package, ``stdext-test``. Uses only Python's stdlib.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import tokenize


_IGNORED_DIRS = {"__pycache__", "__mojocache__", "build", "dist"}
_IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z_0-9]*\Z")


def discover(root: Path, paths: list[str]) -> list[Path]:
    """Collect sorted, unique test files and reject invalid explicit paths."""
    selected: set[Path] = set()
    for value in paths:
        path = Path(value)
        if not path.is_absolute():
            path = root / path
            if not path.exists():
                for folder in ("test", "tests"):
                    shorthand = root / folder / value
                    if shorthand.exists():
                        path = shorthand
                        break
        if not path.exists():
            raise ValueError(f"Test path does not exist: {value}")
        if path.is_file():
            candidates = [path]
        else:
            candidates = []
            for directory, dirs, files in os.walk(path):
                dirs[:] = sorted(
                    d
                    for d in dirs
                    if not d.startswith(".") and d not in _IGNORED_DIRS
                )
                candidates.extend(Path(directory) / name for name in files)
        matches = 0
        for candidate in candidates:
            if not candidate.name.startswith(
                "test_"
            ) or candidate.suffix not in {".mojo", ".py"}:
                continue
            resolved = candidate.resolve()
            if not resolved.is_relative_to(root):
                raise ValueError(
                    f"Test file is outside project root {root}: {candidate}"
                )
            if resolved.suffix == ".mojo":
                parts = resolved.relative_to(root).with_suffix("").parts
                if not all(_IDENTIFIER.fullmatch(part) for part in parts):
                    raise ValueError(
                        f"Mojo test path must contain valid module identifiers: {candidate}"
                    )
            selected.add(resolved)
            matches += 1
        if not matches:
            raise ValueError(
                f"No test_*.mojo or test_*.py files found in: {value}"
            )
    return sorted(selected)


def group_key(relative: Path) -> str:
    """Use one compilation per subsystem, as in Bajo's original runner."""
    parents = relative.parts[:-1]
    if not parents:
        return "."
    count = 2 if parents[0] in {"test", "tests"} else 1
    return "/".join(parents[:count])


def runner_source(root: Path, files: list[Path]) -> str:
    """Import only selected files; unselected GPU modules are never compiled."""
    lines = ["from stdext.testing import TestRunner", ""]
    for index, file in enumerate(files):
        module = ".".join(file.relative_to(root).with_suffix("").parts)
        lines.append(f"import {module} as _stdext_module_{index}")
    lines.extend(["", "", "def main() raises:", "    var tests = TestRunner()"])
    for index, file in enumerate(files):
        name = json.dumps(file.relative_to(root).as_posix())
        lines.append(
            f"    tests.run_functions[_stdext_module_{index}.TEST_FUNCTIONS]({name})"
        )
    lines.append("    tests^.finish()")
    return "\n".join(lines) + "\n"


def run(command: list[str], root: Path) -> bool:
    try:
        return subprocess.run(command, cwd=root, check=False).returncode == 0
    except OSError as error:
        print(
            f"Could not run {command[0]}: {error}", file=sys.stderr, flush=True
        )
        return False


def default_jobs() -> int:
    """Limit concurrent compilers by CPU count and available memory."""
    jobs = max(1, min(8, (os.cpu_count() or 2) // 2))
    try:
        match = re.search(
            r"(?m)^MemAvailable:\s+(\d+)\s+kB",
            Path("/proc/meminfo").read_text(),
        )
        if match:
            jobs = max(1, min(jobs, int(match[1]) // (4 * 1024**2)))
    except OSError:
        pass
    return jobs


def import_items(tokens):
    item = []
    for word in [*tokens, ","]:
        if word == ",":
            if item:
                yield "".join(
                    item[: item.index("as")] if "as" in item else item
                )
            item = []
        elif word not in ("(", ")"):
            item.append(word)


def module_imports(data: bytes) -> list[str]:
    # Mojo shares Python's import syntax, including relative/multiline imports.
    ignored = {
        tokenize.COMMENT,
        tokenize.STRING,
        tokenize.NL,
        tokenize.INDENT,
        tokenize.DEDENT,
        tokenize.ENDMARKER,
    }
    words = [
        (token.type, token.string)
        for token in tokenize.generate_tokens(
            io.StringIO(data.decode()).readline
        )
        if token.type not in ignored
    ]
    imports = []
    index = 0
    while index < len(words):
        kind, word = words[index]
        if kind != tokenize.NAME or word not in ("from", "import"):
            index += 1
            continue
        end = index + 1
        while (
            end < len(words)
            and words[end][0] != tokenize.NEWLINE
            and words[end][1] != ";"
        ):
            end += 1
        statement = [value for _, value in words[index + 1 : end]]
        if word == "from" and "import" in statement:
            split = statement.index("import")
            module = "".join(statement[:split])
            imports.append(module)
            imports.extend(
                module + ("" if module.endswith(".") else ".") + item
                for item in import_items(statement[split + 1 :])
                if item != "*"
            )
        elif word == "import":
            imports.extend(import_items(statement))
        index = end + 1
    return imports


def local_module_sources(parts, roots):
    for root in roots:
        for end in range(len(parts), 0, -1):
            base = root.joinpath(*parts[:end])
            found = {
                p
                for p in (
                    base / "__init__.mojo",
                    base.with_suffix(".mojo"),
                    base.with_suffix(".mojopkg"),
                )
                if p.is_file()
            }
            if found:
                # Package initializers can affect submodule compilation too.
                found.update(
                    p
                    for n in range(1, end)
                    if (
                        p := root.joinpath(*parts[:n], "__init__.mojo")
                    ).is_file()
                )
                return found
    return set()


def source_dependencies(files, roots):
    pending = list(files) + list(
        local_module_sources(("stdext", "testing"), roots)
    )
    for file in files:
        for root in roots:
            if file.is_relative_to(root):
                parts = file.relative_to(root).with_suffix("").parts
                pending.extend(local_module_sources(parts, [root]))
                break
    seen = {}
    while pending:
        path = pending.pop().resolve()
        if path in seen:
            continue
        data = path.read_bytes()
        seen[path] = data
        if path.suffix != ".mojo":
            continue
        try:
            imports = module_imports(data)
        except (tokenize.TokenError, IndentationError, UnicodeError):
            # A syntax the lexer cannot handle must never produce a stale hit.
            for root in roots:
                for directory, dirs, names in os.walk(root):
                    dirs[:] = [
                        d
                        for d in dirs
                        if not d.startswith(".") and d not in _IGNORED_DIRS
                    ]
                    for name in names:
                        candidate = Path(directory) / name
                        if candidate.suffix in {".mojo", ".mojopkg"}:
                            seen[candidate] = candidate.read_bytes()
            return seen
        for module in imports:
            level = len(module) - len(module.lstrip("."))
            parts = tuple(filter(None, module[level:].split(".")))
            if level:
                base = path.parent
                for _ in range(level - 1):
                    base = base.parent
                dependencies = local_module_sources(parts, [base])
            else:
                dependencies = local_module_sources(parts, roots)
            pending.extend(dependencies - seen.keys())
    return seen


def compiler_fingerprint(compiler, flags, root):
    digest = hashlib.sha256()
    target = subprocess.check_output(
        [compiler, "build", *flags, "--print-effective-target"], cwd=root
    )
    for value in (
        compiler,
        str(Path(compiler).stat().st_mtime_ns),
        subprocess.check_output([compiler, "--version"]),
        target,
        *flags,
    ):
        digest.update(str(value).encode() + b"\0")
    for key, value in sorted(os.environ.items()):
        if key.startswith(("MOJO_", "MODULAR_")):
            digest.update(f"{key}={value}\0".encode())
    digest.update(Path(__file__).read_bytes())
    for name in ("pixi.toml", "pixi.lock"):
        path = root / name
        if path.is_file():
            digest.update(path.read_bytes())
    return digest.hexdigest()


def build_suite(
    compiler,
    flags,
    source_key,
    root,
    roots,
    group,
    files,
    cold,
    entry_point=None,
):
    start = time.monotonic()
    source = (
        runner_source(root, files)
        if entry_point is None
        else entry_point.read_text(encoding="utf-8")
    )
    digest = hashlib.sha256((source_key + source + str(root)).encode())
    for path, data in sorted(source_dependencies(files, roots).items()):
        digest.update(
            str(path).encode() + b"\0" + hashlib.sha256(data).digest()
        )
    cache = root / "__mojocache__" / "tests" / group
    cache.mkdir(parents=True, exist_ok=True)
    executable = cache / digest.hexdigest()
    if not cold and os.access(executable, os.X_OK):
        return group, executable, f"Reusing {group}\n", True
    with tempfile.TemporaryDirectory(prefix="build.", dir=cache) as directory:
        runner = entry_point or Path(directory) / "selected.mojo"
        output = Path(directory) / "run"
        if entry_point is None:
            runner.write_text(source, encoding="utf-8")
        env = None
        if cold:
            env = dict(
                os.environ,
                MODULAR_CACHE_DIR=str(Path(directory) / "compiler-cache"),
            )
        result = subprocess.run(
            [
                compiler,
                "build",
                *flags,
                str(runner),
                "-o",
                str(output),
            ],
            cwd=root,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        log = (
            f"Building {group}: {time.monotonic() - start:.2f}s\n"
            + result.stdout
        )
        if result.returncode:
            return group, executable, log, False
        output.replace(executable)
    return group, executable, log, True


TEST_SUMMARY = re.compile(
    r"Summary\s+\[\s*[\d.]+\s*\]\s+(\d+) tests run:\s*"
    r"(\d+) passed\s*,\s*(\d+) failed\s*,\s*(\d+) skipped\s*"
)
PASS_LINE = re.compile(r"\s*pass\s+\[\s*[\d.]+\s*\]\s+.*", re.IGNORECASE)


def print_test_output(lines):
    summary = TEST_SUMMARY.fullmatch(lines[-1].strip()) if lines else None
    all_passed = False
    if summary:
        total, passed, failed, skipped = map(int, summary.groups())
        all_passed = total == passed and failed == skipped == 0
    for line in lines:
        if all_passed and (
            not line.strip()
            or re.fullmatch(r"Running \d+ tests for .+", line.strip())
            or PASS_LINE.fullmatch(line.rstrip())
            or re.fullmatch(r"-+", line.strip())
            or TEST_SUMMARY.fullmatch(line.strip())
        ):
            continue
        print(line, end="", flush=True)


def run_mojo_tests(executable, root, verbose=False, env=None):
    if verbose:
        return subprocess.run([str(executable)], cwd=root, env=env).returncode
    # Keep progress visible and buffer each module until its result is known.
    # Incomplete output (including crashes) is always printed in full.
    pending = None
    with subprocess.Popen(
        [str(executable)],
        cwd=root,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    ) as process:
        for line in process.stdout:
            if line.startswith("Running: "):
                if pending is not None:
                    print_test_output(pending)
                print(line, end="", flush=True)
                pending = []
            elif pending is not None:
                pending.append(line)
                if TEST_SUMMARY.fullmatch(line.strip()):
                    print_test_output(pending)
                    pending = None
            elif line.strip():
                print(line, end="", flush=True)
        if pending is not None:
            print_test_output(pending)
        return process.wait()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--build-only",
        action="store_true",
        help="compile without running tests",
    )
    parser.add_argument(
        "--cold",
        action="store_true",
        help="rebuild with fresh executable and compiler caches",
    )
    parser.add_argument(
        "--verbose",
        action="store_true",
        help="show individual passing Mojo tests and summaries",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=None,
        help="parallel compilers (default: STDEXT_TEST_JOBS or available resources)",
    )
    parser.add_argument(
        "paths",
        nargs="*",
        help="test files or directories (default: test/ or tests/)",
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path.cwd(),
        help="project and import root (default: current directory)",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="list selected files without compiling or running",
    )
    parser.add_argument(
        "-I",
        "--include",
        action="append",
        default=[],
        help="additional Mojo import directory",
    )
    parser.add_argument(
        "-D",
        "--define",
        action="append",
        default=[],
        help="Mojo compile-time KEY=VALUE",
    )
    parser.add_argument(
        "--mojo", default="mojo", help="Mojo compiler executable"
    )
    parser.add_argument(
        "--mojo-arg",
        action="append",
        default=[],
        help="extra compiler argument; use --mojo-arg=--flag",
    )
    args = parser.parse_args(argv)
    try:
        jobs = (
            args.jobs
            if args.jobs is not None
            else int(os.environ.get("STDEXT_TEST_JOBS", default_jobs()))
        )
        threads = int(
            os.environ.get("STDEXT_TEST_THREADS", min(4, os.cpu_count() or 1))
        )
        if jobs < 1 or threads < 1:
            raise ValueError("--jobs and STDEXT_TEST_THREADS must be positive")
    except ValueError as error:
        parser.error(str(error))
    root = args.root.resolve()
    if not root.is_dir():
        parser.error(f"Project root is not a directory: {root}")
    paths = args.paths or ["test" if (root / "test").is_dir() else "tests"]
    try:
        files = discover(root, paths)
    except ValueError as error:
        parser.error(str(error))
    if args.list:
        for file in files:
            print(file.relative_to(root).as_posix())
        return 0

    groups: dict[str, list[Path]] = {}
    python_files: list[Path] = []
    for file in files:
        if file.suffix == ".mojo":
            groups.setdefault(group_key(file.relative_to(root)), []).append(
                file
            )
        else:
            python_files.append(file)

    # This works both in a checkout and in $PREFIX/lib/mojo/stdext/.
    library_root = Path(__file__).resolve().parent.parent
    roots = list(
        dict.fromkeys(
            [library_root, root, *((root / d).resolve() for d in args.include)]
        )
    )
    flags = [
        "-O" + os.environ.get("STDEXT_TEST_OPT_LEVEL", "3"),
        "--num-threads",
        str(threads),
    ]
    for directory in roots:
        flags.extend(["-I", str(directory)])
    for define in args.define:
        flags.extend(["-D", define])
    flags.extend(args.mojo_arg)

    failures = 0
    built = []
    test_directories = {
        module.parent for modules in groups.values() for module in modules
    }
    fixture_files = sorted(
        {
            fixture
            for directory in test_directories
            for fixture in directory.glob("fixture_*.mojo")
            if fixture.is_file()
        }
    )
    for fixture in fixture_files:
        if not fixture.resolve().is_relative_to(root):
            parser.error(
                f"Fixture file is outside project root {root}: {fixture}"
            )
    fixture_binaries = {}
    failed_fixture_directories = set()
    if groups:
        compiler = shutil.which(args.mojo)
        if compiler is None:
            parser.error(
                f"Mojo compiler not found: {args.mojo}; run through pixi"
            )
        try:
            key = compiler_fingerprint(compiler, flags, root)
            builds = [
                (group, modules, None) for group, modules in groups.items()
            ]
            for fixture in fixture_files:
                label = (
                    "fixtures/"
                    + fixture.relative_to(root).with_suffix("").as_posix()
                )
                builds.append((label, [fixture], fixture))
            jobs = min(jobs, len(builds))
            print(
                f"Building {len(builds)} Mojo test binaries with {jobs} compilers",
                flush=True,
            )
            with ThreadPoolExecutor(max_workers=jobs) as pool:
                futures = {
                    pool.submit(
                        build_suite,
                        compiler,
                        flags,
                        key,
                        root,
                        roots,
                        group,
                        modules,
                        args.cold,
                        fixture,
                    ): fixture
                    for group, modules, fixture in builds
                }
                for future in as_completed(futures):
                    fixture = futures[future]
                    try:
                        group, executable, log, success = future.result()
                        print(log, end="", flush=True)
                        if success:
                            if fixture is None:
                                built.append((group, executable))
                            else:
                                fixture_binaries[fixture] = executable
                        else:
                            failures += 1
                            if fixture is not None:
                                failed_fixture_directories.add(fixture.parent)
                    except (OSError, ValueError) as error:
                        print(
                            f"Could not build suite: {error}",
                            file=sys.stderr,
                            flush=True,
                        )
                        failures += 1
                        if fixture is not None:
                            failed_fixture_directories.add(fixture.parent)
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(
                f"Could not query Mojo compiler: {error}",
                file=sys.stderr,
                flush=True,
            )
            failures += 1
    if not args.build_only:
        # Tests can share fixtures or a GPU, so only compilation is concurrent.
        with tempfile.TemporaryDirectory(
            prefix="stdext-fixtures-"
        ) as directory:
            for fixture, executable in fixture_binaries.items():
                target = Path(directory) / fixture.relative_to(
                    root
                ).with_suffix("")
                target.parent.mkdir(parents=True, exist_ok=True)
                target.symlink_to(executable)
            env = dict(os.environ, STDEXT_TEST_FIXTURE_DIR=directory)
            for group, executable in sorted(built):
                if any(
                    module.parent in failed_fixture_directories
                    for module in groups[group]
                ):
                    print(
                        f"Skipping Mojo tests in: {group} (fixture build failed)",
                        flush=True,
                    )
                    continue
                print(f"Running Mojo tests in: {group}", flush=True)
                try:
                    failures += (
                        run_mojo_tests(
                            executable, root, verbose=args.verbose, env=env
                        )
                        != 0
                    )
                except OSError as error:
                    print(
                        f"Could not run {executable}: {error}",
                        file=sys.stderr,
                        flush=True,
                    )
                    failures += 1
        for file in python_files:
            print(f"Running: {file.relative_to(root).as_posix()}", flush=True)
            if not run([sys.executable, str(file)], root):
                failures += 1
    action = "Built" if args.build_only else "Ran"
    python_count = 0 if args.build_only else len(python_files)
    print(
        f"\n{action} {len(groups)} Mojo suites and {python_count} Python files; {failures} failed.",
        flush=True,
    )
    return int(failures > 0)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
