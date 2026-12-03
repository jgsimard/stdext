"""Capture stdout while testing help output and nested test runners."""

from std.sys._libc import dup, dup2, close
from test.helpers import TestDirectory


struct OutputCapture:
    var directory: TestDirectory
    var saved_stdout: Int32

    def __init__(out self) raises:
        self.directory = TestDirectory()
        self.saved_stdout = dup(1)
        if self.saved_stdout < 0:
            raise Error("Could not duplicate stdout")
        with open(self.directory.path + "/output", "w") as file:
            if dup2(file._get_raw_fd()._value, 1) < 0:
                raise Error("Could not redirect stdout")

    def __deinit__(deinit self):
        self.restore()

    def restore(mut self):
        if self.saved_stdout >= 0:
            _ = dup2(self.saved_stdout, 1)
            _ = close(self.saved_stdout)
            self.saved_stdout = -1

    def finish(mut self) raises -> String:
        self.restore()
        with open(self.directory.path + "/output", "r") as file:
            return file.read()
