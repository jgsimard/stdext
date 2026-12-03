from stdext.clap import Arg


__enum Food(Equatable, ImplicitlyCopyable):
    case patate
    case Carotte
    case VERY_SLOW


struct EnumOptions(Defaultable):
    @__annotation(Arg(short="f", help="Food to select"))
    var food: Food

    def __init__(out self):
        self.food = .patate
