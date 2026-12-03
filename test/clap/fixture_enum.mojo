from stdext.clap import cli_parse
from test.clap.enum_options import EnumOptions


def main() raises:
    var options = cli_parse[EnumOptions]()
    print(options.food._get_enum_discriminant())
