import Foundation

/// The first password: four short words, "maple-comet-river-otter". Someone whose iPad has
/// no working camera types it by hand, from another screen. Four of these are 37 random bits, and
/// the server makes whoever guesses wait, longer each time.
enum PasswordWords {
    static func make() -> String {
        var random = SystemRandomNumberGenerator()
        return (0..<4).map { _ in all.randomElement(using: &random)! }.joined(separator: "-")
    }

    /// Everyday words of three to six letters. Hand-picked: nothing rude, nothing hard to spell.
    static let all = """
        acorn actor agent album alert alley amber angle ankle apple april apron arena arrow atlas
        attic autumn award bacon badge bagel baker bamboo banjo barn basil basin basket beach beads
        beam bean bear beard beast bench berry bike birch bird blade blaze blend block bloom blue
        board boat bold bonus book boost boots bottle bounce bowl brave bread breeze brick bridge
        bright broom brown brush bubble bucket bugle bunny butter cabin cable cactus camel camera
        camp canal candle candy canoe canvas canyon cape card cargo carpet carrot cart castle cedar
        cello chain chair chalk charm chart cheer cherry chess chest chief chime chin circle circus
        city clay clever cliff clock cloud clover clown coach coast cobalt cocoa coffee coin comet
        comic cookie copper coral corn cosmic cotton couch cougar crab crane crater crayon cream
        creek crisp crown cruise crumb cube dairy daisy dance dash dawn deer delta denim desert desk
        diary dice dinner disco diver dock donkey donut door dove dragon drama dream drift drum duck
        dune dust eagle early earth easel echo eight elbow elk ember engine equal fable fabric
        falcon family fancy farm feast fence fern ferry field fifty film finch fire fish flag flame
        flash fleet flint float flock flour flower flute foam focus fog forest fork fossil fox frame
        fresh friend frog frost fruit galaxy garden garlic gate gear gecko gentle giant ginger glade
        glass globe glove glow goat gold goose grain grand grape grass gravel green grill grove
        guitar gull habit hammer happy harbor harp hat hawk hazel heart hedge helmet hero heron
        hiker hill hippo hobby honey hood hoop horn horse hotel house humble hut ice igloo indigo
        ink iris iron island ivory ivy jacket jaguar jam jar jazz jeans jelly jersey jetty jewel
        jigsaw jolly judge juice jumbo jungle kayak kettle key kind king kite kitten kiwi koala
        label lace ladder lagoon lake lamp lark laser laugh lava lawn leaf lemon lens letter level
        lilac lily lime linen lion lizard llama lobby local locket lodge logic lotus lucky lunar
        lunch magic magnet mango maple marble march market marsh mask meadow medal mellow melon
        metal meteor middle milk mill mimic mint mirror mitten model monkey moon moose mosaic moss
        moth motor mouse muffin mural museum music napkin nature navy nebula nectar needle nest
        nickel night noble noodle north novel nut oak oasis oat ocean office olive onion opal opera
        orange orbit orchid otter oval oven owl oyster paddle page paint palace palm panda panel
        paper parade park parrot party pasta path peach peanut pear pearl pebble pecan pencil pepper
        piano picnic pilot pine pink pirate pixel pizza planet plant plaza plum pocket poem polar
        pond pony poppy porch potato powder prism proud puddle puffin puppet puppy purple puzzle
        quail queen quick quiet quilt rabbit radar radio raft rain ranch rapid raven reef ribbon
        rice ridge ring ripple river road robin robot rocket rodeo roof root rope rose rover royal
        ruby rug saddle sage sail salad salmon salt sand sandal satin sauce scarf school scout sea
        seal season seed seven shadow shell shield ship shoe shore shovel silver simple singer
        sister six skate sketch ski sky sled sleepy slice smile smoke smooth snack snail snow soap
        soccer sock sofa solar song sonic soup south space spark spice spider spiral splash spoon
        sport spring spruce square squid stable stage stamp star steam stone storm story stove straw
        stream street sugar summer sun sunny sunset super surf swan sweet swift swing syrup table
        taco talent tango target taxi teapot temple ten tennis tent ticket tiger timber toast tomato
        topaz torch tower town toy trail train travel treat tree trophy trout truck tulip tundra
        tunnel turkey turtle twelve twig twin uncle urban valley vapor vase velvet violet violin
        visit voyage waffle wagon walnut walrus water wave wax west whale wheat wheel white wide
        wild willow window winter wise wizard wolf wonder wood wool world yacht yarn yellow yodel
        yogurt young zebra zero zigzag zipper
        """.split(whereSeparator: \.isWhitespace).map(String.init)
}
