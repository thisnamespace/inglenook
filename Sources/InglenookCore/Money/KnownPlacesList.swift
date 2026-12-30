/// The well-known places (`KnownPlaces`): the same list for every family, in the order it is asked for. Names, web
/// addresses and the ways statements write them, and never a picture.
///
/// name|web address|kind|words
/// - The kind is a `MoneyCategory`, or "-" where the name says too little: a bank, or a shop that sells many things.
/// - The words start a statement's line. "!" is for a word others use too, such as "shell!": only the whole name, or
///   the name with a branch number after it.
/// - The web address is the company's own site, without "www.", and it is where its logo comes from (`CompanyLogos`): this
///   list is every site that source may ask, and no other. Any in doubt were looked up on 30 Dec 2026. When a company moves, change it here:
///   an old address that leads to another site gets no logo, never the wrong one.
/// - At most `CompanyLogos.most`, so a run takes a few minutes.
extension KnownPlaces {
    static let table = """
    Tesco|tesco.com|groceries|tesco
    Tesco Bank|tescobank.com|-|tesco bank
    Tesco Mobile|tescomobile.com|household|tesco mobile
    Sainsbury's|sainsburys.co.uk|groceries|sainsburys, sainsbury, j sainsbury
    Asda|asda.com|groceries|asda
    Morrisons|morrisons.com|groceries|morrisons, wm morrison, wm morrisons
    Waitrose|waitrose.com|groceries|waitrose
    Aldi|aldi.co.uk|groceries|aldi
    Lidl|lidl.co.uk|groceries|lidl
    Co-op|coop.co.uk|groceries|co op, coop, co operative food
    Iceland|iceland.co.uk|groceries|iceland!, iceland foods, iceland frozen
    Ocado|ocado.com|groceries|ocado
    Marks & Spencer|marksandspencer.com|-|marks and spencer, marksandspencer, m and s!, m and s simply, m and s food, m and s foodhall
    Farmfoods|farmfoods.co.uk|groceries|farmfoods
    Costco|costco.co.uk|groceries|costco
    Spar|spar.co.uk|groceries|spar!
    Londis|londis.co.uk|groceries|londis
    Whole Foods Market|wholefoodsmarket.co.uk|groceries|whole foods market, whole foods mkt, wholefoods
    Gousto|gousto.co.uk|groceries|gousto
    HelloFresh|hellofresh.co.uk|groceries|hellofresh, hello fresh
    Milk & More|milkandmore.co.uk|groceries|milk and more, milkandmore
    Too Good To Go|toogoodtogo.com|eatingOut|too good to go, toogoodtogo
    Boots|boots.com|health|boots!, boots the, boots com, boots uk, boots pharmacy, boots opticians
    Superdrug|superdrug.com|health|superdrug
    Holland & Barrett|hollandandbarrett.com|health|holland and barrett, hollandandbarrett
    Specsavers|specsavers.co.uk|health|specsavers
    Vision Express|visionexpress.com|health|vision express
    Argos|argos.co.uk|shopping|argos
    Next|next.co.uk|shopping|next!, next retail, next directory, next online, next co uk
    Primark|primark.com|shopping|primark
    H&M|hm.com|shopping|h and m!, h and m hennes, hm com
    Zara|zara.com|shopping|zara!, zara com, zara uk
    Uniqlo|uniqlo.com|shopping|uniqlo
    New Look|newlook.com|shopping|new look!, new look retailers, newlook
    River Island|riverisland.com|shopping|river island!, river island clothing, riverisland
    TK Maxx|tkmaxx.com|shopping|tk maxx, tkmaxx, t k maxx
    Matalan|matalan.co.uk|shopping|matalan
    John Lewis|johnlewis.com|shopping|john lewis!, john lewis partnership, john lewis and partners, johnlewis
    ASOS|asos.com|shopping|asos
    Very|very.co.uk|shopping|very!, very co uk
    Shein|shein.com|shopping|shein
    Temu|temu.com|shopping|temu
    Vinted|vinted.co.uk|shopping|vinted
    Etsy|etsy.com|shopping|etsy
    eBay|ebay.co.uk|shopping|ebay
    Amazon|amazon.co.uk|shopping|amazon, amzn, amznmktplace, amznmktplc
    Amazon Prime|primevideo.com|subscriptions|amazon prime, amzn prime, amznprime, prime video, amazon video
    Clarks|clarks.com|shopping|clarks!, clarks shoes, clarks retail, c and j clark
    Schuh|schuh.co.uk|shopping|schuh
    JD Sports|jdsports.co.uk|shopping|jd sports, jdsports
    Sports Direct|sportsdirect.com|shopping|sports direct, sportsdirect
    Decathlon|decathlon.co.uk|shopping|decathlon
    Mountain Warehouse|mountainwarehouse.com|shopping|mountain warehouse
    Waterstones|waterstones.com|leisure|waterstones
    WHSmith|whsmithplc.co.uk|shopping|whsmith, wh smith, w h smith
    The Works|theworks.co.uk|shopping|the works!, the works stores, theworks
    Card Factory|cardfactory.co.uk|shopping|card factory, cardfactory
    Smyths Toys|smythstoys.com|children|smyths toys, smythstoys, smyths!
    The Entertainer|thetoyshop.com|children|the entertainer!, the entertainer toy, thetoyshop
    LEGO|lego.com|children|lego
    Hobbycraft|hobbycraft.co.uk|leisure|hobbycraft
    HMV|hmv.com|leisure|hmv
    Currys|currys.co.uk|technology|currys!, currys online, currys pc world, currys group, currys co uk
    Apple|apple.com|-|apple!, apple com, apple bill, apple services, apple store, apple pay, apple retail, itunes, icloud
    Microsoft|microsoft.com|technology|microsoft, msft
    Google|google.com|-|google
    Samsung|samsung.com|technology|samsung
    AO|ao.com|shopping|ao com, ao retail
    B&M|bmstores.co.uk|shopping|b and m!, b and m retail, b and m stores, b and m bargains, b and m home
    Poundland|poundland.co.uk|shopping|poundland
    Home Bargains|home.bargains|shopping|home bargains, tj morris
    The Range|therange.co.uk|shopping|the range!, therange, cds superstores
    Dunelm|dunelm.com|shopping|dunelm
    IKEA|ikea.com|shopping|ikea
    B&Q|diy.com|household|b and q, diy com
    Wickes|wickes.co.uk|household|wickes
    Homebase|homebase.co.uk|household|homebase!, homebase ltd, homebase co uk
    Screwfix|screwfix.com|household|screwfix
    Toolstation|toolstation.com|household|toolstation
    Dobbies|dobbies.com|household|dobbies
    Pets at Home|petsathome.com|shopping|pets at home, petsathome
    Moonpig|moonpig.com|shopping|moonpig
    Royal Mail|royalmail.com|shopping|royal mail, royalmail
    Post Office|postoffice.co.uk|shopping|post office!, post office counter
    Evri|evri.com|shopping|evri
    McDonald's|mcdonalds.com|eatingOut|mcdonalds
    KFC|kfc.co.uk|eatingOut|kfc
    Burger King|burgerking.co.uk|eatingOut|burger king
    Subway|subway.com|eatingOut|subway!
    Greggs|greggs.com|eatingOut|greggs
    Costa Coffee|costa.co.uk|eatingOut|costa!, costa coffee
    Starbucks|starbucks.co.uk|eatingOut|starbucks
    Caffè Nero|caffenero.com|eatingOut|caffe nero, caffenero
    Pret A Manger|pret.co.uk|eatingOut|pret!, pret a manger
    Nando's|nandos.co.uk|eatingOut|nandos
    Wagamama|wagamama.com|eatingOut|wagamama
    Pizza Express|pizzaexpress.com|eatingOut|pizza express, pizzaexpress
    Pizza Hut|pizzahut.co.uk|eatingOut|pizza hut
    Domino's|dominos.co.uk|eatingOut|dominos!, dominos pizza
    Papa Johns|papajohns.co.uk|eatingOut|papa johns, papajohns
    Five Guys|fiveguys.co.uk|eatingOut|five guys
    Leon|leon.co|eatingOut|leon!, leon restaurants
    itsu|itsu.com|eatingOut|itsu
    Wetherspoon|jdwetherspoon.com|eatingOut|jd wetherspoon, j d wetherspoon, wetherspoon, wetherspoons
    Just Eat|just-eat.co.uk|eatingOut|just eat, justeat
    Deliveroo|deliveroo.co.uk|eatingOut|deliveroo
    Uber Eats|ubereats.com|eatingOut|uber eats, ubereats
    Uber|uber.com|transport|uber!, uber trip, uber bv
    Bolt|bolt.eu|transport|bolt!, bolt eu
    Shell|shell.co.uk|transport|shell!, shell uk, shell recharge, shell petrol
    BP|bp.com|transport|bp!, bp connect, bp express, bp pulse
    Esso|esso.co.uk|transport|esso
    Texaco|texaco.co.uk|transport|texaco
    Welcome Break|welcomebreak.co.uk|transport|welcome break
    Trainline|thetrainline.com|transport|trainline, thetrainline
    LNER|lner.co.uk|transport|lner
    GWR|gwr.com|transport|gwr
    Avanti West Coast|avantiwestcoast.co.uk|transport|avanti west coast, avantiwestcoast
    Northern|northernrailway.co.uk|transport|northern rail, northern railway, northern trains
    ScotRail|scotrail.co.uk|transport|scotrail
    South Western Railway|southwesternrailway.com|transport|south western railway
    Southeastern|southeasternrailway.co.uk|transport|southeastern!, southeastern railway, southeastern trains
    TransPennine Express|tpexpress.co.uk|transport|transpennine
    Transport for London|tfl.gov.uk|transport|tfl, transport for london
    National Express|nationalexpress.com|transport|national express
    Stagecoach|stagecoachbus.com|transport|stagecoach!, stagecoach bus, stagecoach services
    Arriva|arrivabus.co.uk|transport|arriva
    RingGo|ringgo.co.uk|transport|ringgo
    PayByPhone|paybyphone.co.uk|transport|paybyphone
    NCP|ncp.co.uk|transport|ncp
    Halfords|halfords.com|transport|halfords
    Kwik Fit|kwik-fit.com|transport|kwik fit
    The AA|theaa.com|transport|the aa!, aa membership, aa breakdown, automobile association
    RAC|rac.co.uk|transport|rac!, rac motoring, rac membership, rac breakdown
    British Gas|britishgas.co.uk|household|british gas, britishgas
    Octopus Energy|octopus.energy|household|octopus energy
    EDF|edfenergy.com|household|edf
    E.ON|eonnext.com|household|eon!, eon next, eon energy, e on next, e on energy, e on uk
    OVO Energy|ovoenergy.com|household|ovo!, ovo energy
    ScottishPower|scottishpower.co.uk|household|scottishpower, scottish power
    Utilita|utilita.co.uk|household|utilita
    Utility Warehouse|uw.co.uk|household|utility warehouse
    Thames Water|thameswater.co.uk|household|thames water
    Severn Trent|stwater.co.uk|household|severn trent
    United Utilities|unitedutilities.com|household|united utilities
    Yorkshire Water|yorkshirewater.com|household|yorkshire water
    Anglian Water|anglianwater.co.uk|household|anglian water
    Southern Water|southernwater.co.uk|household|southern water
    South West Water|southwestwater.co.uk|household|south west water
    Wessex Water|wessexwater.co.uk|household|wessex water
    Dŵr Cymru Welsh Water|dwrcymru.com|household|welsh water, dwr cymru
    Northumbrian Water|nwl.co.uk|household|northumbrian water
    Scottish Water|scottishwater.co.uk|household|scottish water
    TV Licensing|tvlicensing.co.uk|household|tv licence, tv licensing
    BT|bt.com|household|bt!, bt group, bt broadband
    EE|ee.co.uk|household|ee!, ee limited, ee mobile
    O2|o2.co.uk|household|o2!, o2 uk, telefonica uk
    Vodafone|vodafone.co.uk|household|vodafone
    Three|three.co.uk|household|three!, three uk, three mobile, hutchison 3g
    giffgaff|giffgaff.com|household|giffgaff
    VOXI|voxi.co.uk|household|voxi
    Lebara|lebara.co.uk|household|lebara
    iD Mobile|idmobile.co.uk|household|id mobile
    Sky|sky.com|household|sky!, sky digital, sky uk, sky subscribers, sky mobile, sky broadband, sky tv
    Virgin Media|virginmedia.com|household|virgin media, virginmedia
    TalkTalk|talktalk.co.uk|household|talktalk
    Plusnet|plus.net|household|plusnet
    Aviva|aviva.co.uk|household|aviva
    Direct Line|directline.com|household|direct line, directline
    Admiral|admiral.com|household|admiral!, admiral insurance, admiral group
    AXA|axa.co.uk|household|axa
    LV=|lv.com|household|lv insurance, lv general, liverpool victoria
    Hastings Direct|hastingsdirect.com|household|hastings direct, hastings insurance
    esure|esure.com|household|esure
    Legal & General|legalandgeneral.com|household|legal and general
    Petplan|petplan.co.uk|household|petplan
    Bupa|bupa.co.uk|health|bupa
    Vitality|vitality.co.uk|health|vitality!, vitality health, vitality life
    Netflix|netflix.com|subscriptions|netflix
    Spotify|spotify.com|subscriptions|spotify
    Disney+|disneyplus.com|subscriptions|disney plus, disneyplus
    YouTube|youtube.com|subscriptions|youtube, youtubepremium
    Paramount+|paramountplus.com|subscriptions|paramount plus, paramountplus
    NOW|nowtv.com|subscriptions|now tv, nowtv
    ITVX|itv.com|subscriptions|itvx
    Audible|audible.co.uk|subscriptions|audible
    Dropbox|dropbox.com|subscriptions|dropbox
    Adobe|adobe.com|subscriptions|adobe
    OpenAI|openai.com|subscriptions|openai, chatgpt
    Anthropic|anthropic.com|subscriptions|anthropic, claude ai
    Canva|canva.com|subscriptions|canva
    1Password|1password.com|subscriptions|1password
    NordVPN|nordvpn.com|subscriptions|nordvpn
    LinkedIn|linkedin.com|subscriptions|linkedin
    Duolingo|duolingo.com|subscriptions|duolingo
    Strava|strava.com|subscriptions|strava
    PlayStation|playstation.com|subscriptions|playstation, sony playstation
    Xbox|xbox.com|subscriptions|xbox
    Nintendo|nintendo.com|subscriptions|nintendo
    Steam|steampowered.com|leisure|steam!, steamgames, steam games, steam purchase
    Roblox|roblox.com|leisure|roblox
    The Guardian|theguardian.com|subscriptions|the guardian!, guardian news
    The Times|thetimes.com|subscriptions|the times!, times newspapers
    PureGym|puregym.com|leisure|puregym, pure gym
    The Gym Group|thegymgroup.com|leisure|the gym group, the gym!
    Odeon|odeon.co.uk|leisure|odeon
    Cineworld|cineworld.co.uk|leisure|cineworld
    Vue|myvue.com|leisure|vue!, vue cinema, vue cinemas, vue entertainment, myvue
    Ticketmaster|ticketmaster.co.uk|leisure|ticketmaster
    National Trust|nationaltrust.org.uk|leisure|national trust
    easyJet|easyjet.com|holidays|easyjet
    Ryanair|ryanair.com|holidays|ryanair
    British Airways|britishairways.com|holidays|british airways, britishairways
    Jet2|jet2.com|holidays|jet2, jet2holidays
    TUI|tui.co.uk|holidays|tui
    Booking.com|booking.com|holidays|booking com
    Airbnb|airbnb.co.uk|holidays|airbnb
    Premier Inn|premierinn.com|holidays|premier inn, premierinn
    Travelodge|travelodge.co.uk|holidays|travelodge
    Eurostar|eurostar.com|holidays|eurostar
    Center Parcs|centerparcs.co.uk|holidays|center parcs, centerparcs
    Barclays|barclays.co.uk|-|barclays
    Barclaycard|barclaycard.co.uk|-|barclaycard
    HSBC|hsbc.co.uk|-|hsbc
    Lloyds Bank|lloydsbank.com|-|lloyds!, lloyds bank
    Halifax|halifax.co.uk|-|halifax!, halifax plc, halifax bank, halifax credit
    NatWest|natwest.com|-|natwest
    Santander|santander.co.uk|-|santander!, santander uk, santander cards, santander bank
    Nationwide|nationwide.co.uk|-|nationwide!, nationwide building society, nationwide bs
    TSB|tsb.co.uk|-|tsb
    Monzo|monzo.com|-|monzo
    Starling Bank|starlingbank.com|-|starling!, starling bank
    Revolut|revolut.com|-|revolut
    Chase|chase.co.uk|-|chase!, chase bank, chase uk
    First Direct|firstdirect.com|-|first direct, firstdirect
    American Express|americanexpress.com|-|american express, amex
    PayPal|paypal.com|-|paypal
    Klarna|klarna.com|-|klarna
    """
}
