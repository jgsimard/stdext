from stdext.clap import Arg


@fieldwise_init
struct Config(Defaultable, Writable):
    @__annotation(Arg(help="Application name", short="n"))
    var name: String

    @__annotation(Arg(help="Worker count", long="worker-count", short="w"))
    var workers: Int

    @__annotation(Arg(help="Verbose output", short="v"))
    var verbose: Bool
    var ratio: Float64
    var port: UInt16

    def __init__(out self):
        self.name = "app"
        self.workers = 4
        self.verbose = False
        self.ratio = 1.25
        self.port = 8080
