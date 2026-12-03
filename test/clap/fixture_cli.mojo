from stdext.clap import cli_parse
from test.clap.config import Config


def main() raises:
    var config = cli_parse[Config]()
    print(
        config.name, config.workers, config.verbose, config.ratio, config.port
    )
