"""Parse greeting options from the command line."""

from stdext.clap import Arg, cli_parse


struct Options(Defaultable):
    @__annotation(Arg(short="n", help="Name to greet"))
    var name: String

    @__annotation(Arg(long="repeat", short="r", help="Number of greetings"))
    var count: UInt16

    @__annotation(Arg(short="v", help="Show the selected options"))
    var verbose: Bool

    def __init__(out self):
        self.name = "world"
        self.count = 1
        self.verbose = False


def main() raises:
    var options = cli_parse[Options]()
    if options.verbose:
        print(t"name={options.name}, repeat={options.count}")
    for _ in range(Int(options.count)):
        print(t"Hello, {options.name}!")
