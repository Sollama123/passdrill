// Short common English words for passphrases. The strength meter uses the real count.
let passphraseWords: [String] = """
acid acorn actor adult agent album alien alley almond alpha amber anchor angel angle ankle answer
ant apple apron arch arena armor army arrow art ash atlas atom attic aunt autumn award axis baby
bacon badge bagel baker balcony ball bamboo banana band banjo bank barber barge barn barrel base
basil basin basket bat bath beach beacon bead beak beam bean bear beard beast bed bee beef beetle
bell belt bench berry bike bill birch bird biscuit bison blade blanket blaze blend block bloom
blossom blouse blue board boat body bolt bone bonus book boot border boss bottle boulder bow bowl
box boy bracket braid brain brake branch brand brass brave bread brick bride bridge brief brim broom
brother brown brush bubble bucket buckle bud buddy buffalo bugle bulb bull bumper bunch bundle bunny
burger bus bush butter button buyer cab cabbage cabin cable cactus cage cake calf camel camera camp
canal candle candy cane canoe canvas canyon cap cape captain car caramel carbon card cargo carol
carp carpet carrot cart carton case cash castle cat catch cattle cave cedar ceiling celery cell
cello cement chain chair chalk champ channel chapel chapter charm chart chase cheek cheese chef
cherry chess chest chick chief child chili chime chimney chin chip chisel choir chord chrome chunk
cider cigar cinema circle circus city claim clam clamp clan clap clay cliff climate clinic clip
cloak clock cloth cloud clover clown club clue coach coal coast coat cobra cocoa coconut cod code
coffee coil coin cold collar colony color column comb comet comic compass concert cone cook cookie
copper coral cord core cork corn corner costume cot cottage cotton couch cough count county couple
course court cousin cover cow cowboy coyote crab cradle craft crane crate crater crayon cream creek
crest crew crib cricket crime crisp crop cross crow crowd crown crumb crust cube cuff cup curb cure
curl current curtain curve cushion custom cycle daisy dam dance dancer danger dart dash data date
dawn day deal dean debate debt decade deck decoy deed deer defense degree delta demand den denim
dent depot depth deputy desert design desk dessert detail device dew dial diamond diary dice diesel
diet dime dimple diner dinner dirt disco dish disk ditch dive diver dock doctor dog doll dollar
dolphin domain dome donkey donor door dose dot double dough dove dozen draft dragon drain drama
drawer dream dress drift drill drink drive driver drop drum duck duct duel duke dune dusk dust duty
dwarf eagle ear earl earth easel east echo edge editor eel effort egg elbow elder elf elm ember
emblem emerald empire enemy energy engine entry epic equal equator era errand escape essay estate
event exam exit expert express eye fable fabric face fact factory fair fairy faith falcon fall fame
family fan fang farm farmer fashion fast fault favor fawn feast feather fee fellow felt fence fern
ferry fever fiber fiddle field fig fight figure file film filter fin finch finger finish fire firm
fish fist flag flake flame flask flat flavor flax flea fleet flesh flight flint flip float flock
flood floor flour flower fluid flute foam focus fog foil fold folk food fool foot force forest fork
form fort fortune forum fossil fox frame freedom freezer friar friend fringe frog front frost fruit
fudge fuel fun fund fungus funnel fur furnace fuse gable gadget gain galaxy gale gallery gallon game
gang gap garage garden garlic gas gate gauge gavel gear gecko gem gender genie genius gentle germ
ghost giant gift giraffe girl glacier glade glance glass glaze gleam glide globe glory glove glow
glue goal goat goblin goggles gold golf gong goose gorilla gospel gossip gourd gown grace grade
grain granite grant grape graph grasp grass gravel gravy gray grease green greet grid grief grill
grin grip groom groove ground group grove growth guard guess guest guide guild guitar gulf gull gum
gust gym habit hail hair half hall halo ham hammer hammock hamster hand handle harbor hare harp
harvest hat hatch hawk hay hazard haze hazel head heap heart heat heaven hedge heel height heir
helmet help hem hen herb herd hero heron hill hinge hint hip hippo hive hobby hockey hoe hog hold
hole holiday hollow home honey hood hoof hook hoop hope horizon horn horse hose host hotel hound
hour house hub hug hull human humor hunger hunter hurdle hut hymn ice icicle icing icon idea igloo
image impact inch income index ink inlet inn input insect inside iris iron island issue item ivory
ivy jacket jade jaguar jail jam jar jasmine jaw jazz jeans jeep jelly jersey jet jewel job jockey
jog joint joke jolly journal journey joy judge jug juice jumbo jump jungle junior juniper jury kale
kayak keel keeper kennel kernel kettle key kick kid kidney kilt kind king kiosk kiss kit kitchen
kite kitten kiwi knee knife knight knob knock knot koala label lace ladder lady lagoon lake lamb
lamp lance land lane lantern lap lapel larch lard large lark laser lass latch lather laugh lava lawn
lawyer layer leader leaf league leak leap leash leather ledge leg legend lemon lens lentil leopard
lesson letter lettuce level lever liberty library license lid life lift light lilac lily limb lime
limit linen liner link lion lip liquid list liter lizard llama load loaf loan lobby lobster local
lock locket lodge loft log logic loop lord lorry loser lot lotus lounge love lumber lunar lunch lung
lure lute luxury lynx lyric machine magic magnet maid mail main major maker male mall mallet mammal
manager mango manner mansion mantle manual maple marble march mare margin marine mark market marsh
mascot mask mason mass mast master match mate matrix mayor maze meadow meal meaning measure meat
medal media medium melody melon member memo memory menu mercy merit mermaid mesh mess message metal
meteor meter method midge might mile milk mill mimic mind mine miner mint minute mirror mirth miss
mist mitten mix moat mobile model modem modern moist mold mole moment money monk monkey month mood
moon moose mop moral morning mortar mosaic moss motel moth mother motion motor motto mound mount
mouse mouth move movie mud muffin mug mule mural muscle museum mush music mussel mustard mutton myth
nail name nanny napkin narrow nation native nature navy neck nectar need needle nephew nerve nest
net network neutral news newt nickel niece night nimble ninja noble nod noise nomad noodle noon
north nose notch note notion novel nugget number nun nurse nut nylon oak oar oasis oat object ocean
octave octopus odor offer office oil olive omega omen onion onset opal opera option orange orbit
orchard orchid order ore organ origin orphan ostrich otter ounce outfit outlet oval oven owl owner
oxygen oyster pace pack packet pad paddle page pail pain paint pair palace pale palm pan panda panel
panic pansy panther pantry paper parade parcel pardon parent park parrot parsley part party pass
pasta paste pastry patch path patio patrol pattern pause pave paw pawn peace peach peak peanut pear
pearl pebble pecan pedal peel peg pelican pen penalty pencil penguin penny people pepper perch
period permit person pest pet petal phase phone photo phrase piano pickle picnic picture pie piece
pier pig pigeon pike pile pill pillar pillow pilot pin pine pink pint pioneer pipe pirate piston pit
pitch pity pivot pixel pizza place plaid plain plan plane planet plank plant plaster plate play
player plaza plea pledge plenty pliers plot plow plug plum plume plump plush pocket pod poem poet
point poison poke polar pole police policy polish poll pollen polo pond pony poodle pool poppy porch
pork port portal portion pose post pot potato pouch pound powder power praise prank prawn prayer
present press pretzel prey price pride priest prime prince print prism prison prize probe profile
profit program project promise prompt proof prop prose protest proud proverb prune public pudding
puddle puff pulley pulp pulse puma pump pumpkin punch pupil puppet puppy purple purpose purse push
puzzle pyramid quail quake quality quarry quart quarter quartz queen query quest queue quick quiet
quill quilt quince quit quiz quota quote rabbit raccoon race rack radar radio radish raft rage raid
rail rain rainbow raise raisin rake rally ramp ranch range rank rapid rascal rash raven ray razor
reach reader realm reaper reason rebel recess recipe record red reef reel reform refuge region reign
rein relay relic relief remedy remote rent repair reply report rescue resin resort rest result
retreat reward rhino rhyme rhythm rib ribbon rice rich riddle ride rider ridge rifle rift right rim
ring rink ripple rise risk rival river road roar roast robe robin robot rock rocket rod rodeo role
roll roof rookie room root rope rose rotor rough round route rover row royal rubber ruby rudder rug
rugby ruin rule ruler rumble rumor run rural rush rust sack saddle safari safe saffron saga sage
sail sailor saint salad salmon salon salsa salt salute sample sand sandal satin sauce sausage savage
saw scale scalp scan scar scarf scene scent scheme scholar school science scone scoop scooter scope
score scout scrap screen screw script scroll scrub sea seal seam search season seat second secret
section sector seed segment self seller senate senior sense sentry sequel series sermon server
session settle shade shadow shaft shake shallow shame shape share shark shawl shed sheep sheet shelf
shell shelter shield shift shin shine ship shirt shock shoe shoot shop shore short shot shout shovel
show shower shred shrimp shrine shrub shrug sibling side siege sieve sigh sight sign signal silence
silk silly silver simple sink siren sister site sitting size skate sketch ski skill skin skirt skull
skunk sky slab slack slam slang slate sled sleep sleeve sleigh slice slide slime sling slip slogan
slope slot sloth slug slum smile smith smoke snack snail snake snap sneaker sniff snore snout snow
soap soccer sock soda sofa soft soil solar soldier sole solid solo sonar song sonic soot sorrow sort
soul sound soup source south space spade span spare spark sparrow spatula speaker spear special
speech speed spell sphere spice spider spike spill spin spinach spine spiral spirit spit splash
splint spoke sponge spool spoon sport spot spout spray spread spring sprout spruce spur spy squad
square squash squid stable stack stadium staff stag stage stain stair stake stale stalk stall stamp
stand staple star starch stare start state station statue status steak steam steel steep steeple
stem step stereo stew steward stick still sting stitch stock stomach stone stool stop storage store
stork storm story stove strait strap straw stream street stress stretch stride strike string stripe
stroke stroll strong studio study stuff stump stunt style subject subway sugar suit suite sulfur
summer summit sun sunset supper supply surf surface surge surname survey sushi swamp swan swarm
sweat sweater sweet swift swim swing switch sword symbol syrup system tab table tablet tack tackle
taco tact tag tail tailor tale talent talk tall tame tan tango tank tap tape target tariff tart task
taste tavern tax taxi tea teacher team tear tease tempo tenant tennis tent term terrace test text
thank theater theme theory thief thigh thimble thing thorn thread threat throat throne thumb thunder
thyme tiara ticket tide tidy tiger tile till timber time tin tinsel tip tiptoe tire tissue title
toad toast today toddler toe toffee toga token toll tomato tomb tone tongs tongue tonic tool tooth
top topaz topic torch tornado torso toss total totem toucan touch tough tour towel tower town toy
trace track tractor trade trail train trait tram trap trash travel tray tread treat treaty tree
trellis trench trend trial tribe trick trigger trim trio trip trolley troop trophy trot trouble
trough trout truck trumpet trunk trust truth tub tuba tube tuck tug tulip tumble tuna tundra tune
tunic tunnel turban turf turkey turn turnip turtle tusk tutor tuxedo tweed twig twin twist type
tyrant umpire uncle unicorn uniform union unit unity upper uproar urban urchin urge urn usage user
usher utensil utmost vacuum vague valet valley valor value valve van vanilla vapor vase vault veal
vector veil vein velvet vendor venom vent venue verb verdict verse version vessel vest veteran
viaduct vial vibe vicar victim victor video view vigil villa village vine vinegar vintage vinyl
viola violet violin viper virtue virus visa vision visit visor vista vital vivid vocal voice void
volcano volley volume vote voter vowel voyage wafer wage wagon waist wait waiter waiver wake walk
wall wallet walnut walrus waltz wand want ward warden warmth warning warp warrant warrior wart wash
wasp waste watch water wave wax way wealth weapon weasel weather weave web wedding wedge weed week
weekend weight weird welcome welfare well west wet whale wharf wheat wheel whim whip whisk whisper
whistle white whole wick wicker widow width wife wig wild will willow wilt win winch wind window
wine wing wink winner winter wipe wire wisdom wise wish wit witch witness wizard wobble wolf woman
wonder wood wool word work worker world worm worry worth wound wrap wreath wreck wren wrench wrist
writer yacht yak yam yard yarn yawn year yeast yell yellow yield yodel yoga yogurt yoke yolk young
youth zeal zebra zenith zero zest zigzag zinc zipper zodiac zone zoo zoom
""".split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
