#!/usr/bin/env python3
"""Makes Sources/InglenookCore/WebSearch/ShieldWords.swift.

The web search shield replaces a name it hears slightly wrong ("Isler" for Isla), but never an
ordinary word that happens to sit one or two letters from a name ("games" for James, "dairy" for
Daisy). This writes the ordinary words, from macOS's own word list, that are within two letters of
a common first name, plus every name that is itself an ordinary word. Run it on a Mac:

    python3 -I scripts/shield/make_words.py > Sources/InglenookCore/WebSearch/ShieldWords.swift
"""
import sys

UK_NAMES = """
oliver george noah arthur harry leo muhammad jack charlie oscar jacob henry thomas freddie alfie
theo william theodore archie joshua alexander james isaac edward lucas tommy finley max logan
ethan teddy mohammed benjamin arlo joseph sebastian elijah adam hugo rory louie albert reggie
jaxon carter jude ronnie frankie toby harrison mason elliot dylan samuel daniel ezra david
olivia amelia isla ava ivy freya lily florence mia willow rosie sophia isabella grace daisy
sienna poppy elsie emily ella evelyn phoebe sofia evie charlotte harper millie matilda maya
sophie alice emilia isabelle ruby luna maisie aria penelope mila bonnie eva hallie aurora
ada esme arabella delilah violet chloe margot nancy elizabeth eliza ellie harriet thea lottie
imogen jessica scarlett erin lucy holly molly niamh aoife siobhan saoirse ciara orla cian
oisin tadhg seren cerys ffion rhys dylan osian gethin megan bethan carys hamish callum ewan
fraser lachlan murray kirsty eilidh morag fiona ailsa catriona priya aisha zara amira fatima
maryam hana layla zainab yusuf ibrahim omar ali hassan ayaan arjun rohan aarav kavya ananya
anika diya chidi chioma emeka ngozi kwame kofi ama abena tunde funmi yemi tobi sade wei mei
jun hiro yuki kenji nadia sasha katya anya lena nina tomasz piotr kasia agnieszka marta pawel
sam sammy samantha alex jo jess will bill billy bob rob robbie tom tim jim jimmy kate katie
liz beth meg nick nicky ben benji dan danny joe josh matt mat pat patty sue sophie jen jenny
pip pippa izzy izzie lexi lottie mo mikey mike ted eddie ed ollie olly fred freddy harry
rose may june april summer hope faith joy dawn eve mark jack sandy penny honey star sky river
autumn heather iris violet jasmine pearl amber crystal holly ivy lily poppy daisy willow
hazel ruby fern rowan sage reed miles grant chase hunter mason carter cole dale glen heath
wade frank drew gene jean art ray rich kit sonny sunny angel august rocky dot max
""".split()


def edits1(word):
    letters = "abcdefghijklmnopqrstuvwxyz"
    splits = [(word[:i], word[i:]) for i in range(len(word) + 1)]
    deletes = [a + b[1:] for a, b in splits if b]
    swaps = [a + b[1] + b[0] + b[2:] for a, b in splits if len(b) > 1]
    replaces = [a + c + b[1:] for a, b in splits if b for c in letters]
    inserts = [a + c + b for a, b in splits for c in letters]
    return set(deletes + swaps + replaces + inserts)


def main():
    with open("/usr/share/dict/web2") as f:
        words = {w.strip() for w in f if w.strip().isalpha() and w.strip().islower() and 3 <= len(w.strip()) <= 12}
    with open("/usr/share/dict/propernames") as f:
        names = {w.strip().lower() for w in f if w.strip().isalpha()}
    names |= set(UK_NAMES)

    kept = {n for n in names if n in words}  # names that are ordinary words
    for name in sorted(names):
        if len(name) < 4:
            continue
        near = edits1(name)
        kept |= near & words
        for once in near:
            kept |= edits1(once) & words
    out = sys.stdout
    out.write("// Made by scripts/shield/make_words.py from macOS's word list. Don't edit it by hand.\n")
    out.write("// Ordinary words within two letters of a common first name, and names that are ordinary words.\n")
    out.write("// The web search shield never treats one of these as a name it heard slightly wrong.\n\n")
    out.write("enum ShieldWords {\n    static let ordinary: Set<String> = Set(list.split(separator: \" \").map(String.init))\n\n")
    out.write("    private static let list = \"\"\"\n")
    line = []
    for word in sorted(kept):
        line.append(word)
        if len(line) == 16:
            out.write("    " + " ".join(line) + " \\\n")
            line = []
    out.write("    " + " ".join(line) + "\n    \"\"\"\n}\n")
    print(f"{len(kept)} words", file=sys.stderr)


main()
