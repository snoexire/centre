import Foundation

// Curated card descriptors only. A brand identifies no particular branch
// and never creates a learned place or a report.
nonisolated enum BrandMerchants {
    nonisolated enum Kind {
        case shop
        case online
    }

    nonisolated struct Brand {
        let name: String
        let category: String
        let kind: Kind
        let keywords: [String]

        init(_ name: String, _ category: String, _ kind: Kind, _ keywords: [String]) {
            self.name = name
            self.category = category
            self.kind = kind
            self.keywords = keywords
        }
    }

    static let allowedShortKeywords: Set<String> = [
        "MCD", // McDonald's branch codes use this prefix before a separate number.
        "KFC", // The chain trades under these initials, including in KFC-HK.
        "H&M", // The ampersand is part of the retailer's name.
        "KMB", // Hong Kong's Kowloon Motor Bus uses this operator code.
        "CLP", // The local electricity supplier bills under these initials.
        "CSL", // The Hong Kong mobile network trades under these initials.
        "3HK"  // The digit and territory together identify Three Hong Kong.
    ]

    static func normalized(_ text: String) -> String {
        let characters = text.map { character -> Character in
            switch character {
            case "’", "‘": "'"
            case "‐", "‑", "‒", "–", "—", "−": "-"
            default: character
            }
        }
        return String(characters)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .uppercased()
            .replacingOccurrences(of: #"\s*([/&-])\s*"#, with: "$1", options: .regularExpression)
    }

    private typealias Entry = (keyword: String, brand: Brand)

    // Build once. At each possible word start only check keywords with
    // that first character, including punctuation such as the % in % Arabica.
    private static let byInitial: [Character: [Entry]] = {
        var index: [Character: [Entry]] = [:]
        for brand in brands {
            for variant in brand.keywords {
                let keyword = normalized(variant)
                let length = keyword.filter { $0.isLetter || $0.isNumber }.count
                guard let initial = keyword.first,
                      length > 3 || allowedShortKeywords.contains(keyword) else { continue }
                index[initial, default: []].append((keyword, brand))
            }
        }
        return index
    }()

    // Whole words: a letter or digit right before or after a keyword stops
    // the match ("PINEAPPLE" never matches APPLE, "中KFC" never matches KFC).
    // Chinese has no spaces, so a Chinese keyword may touch other Chinese
    // characters: 譚仔三哥 matches inside 譚仔三哥米線.
    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func blocks(_ neighbour: Character?, edge: Character?) -> Bool {
        guard let neighbour, neighbour.isLetter || neighbour.isNumber else { return false }
        if let edge, isHan(neighbour), isHan(edge) { return false }
        return true
    }

    static func match(for merchant: String) -> Brand? {
        let text = normalized(merchant)
        var best: Entry?
        var previous: Character?
        for index in text.indices {
            let character = text[index]
            defer { previous = character }
            guard let candidates = byInitial[character] else { continue }
            let suffix = text[index...]
            for entry in candidates where suffix.hasPrefix(entry.keyword) {
                if blocks(previous, edge: entry.keyword.first) { continue }
                if blocks(suffix.dropFirst(entry.keyword.count).first, edge: entry.keyword.last) { continue }
                if entry.keyword.count > (best?.keyword.count ?? 0) {
                    best = entry
                }
            }
        }
        return best?.brand
    }

    static let brands: [Brand] = [
        // MARK: - Food · Restaurants and bakeries

        Brand("McDonald's", "Food", .shop, ["MCDONALD'S", "MCDONALDS", "MC DONALD'S", "MC DONALDS", "MCD"]),
        Brand("KFC", "Food", .shop, ["KFC", "KENTUCKY FRIED CHICKEN"]),
        Brand("Subway", "Food", .shop, ["SUBWAY SANDWICH", "SUBWAY SANDWICHES", "SUBWAY RESTAURANTS", "SUBWAY #"]),
        Brand("Burger King", "Food", .shop, ["BURGER KING", "BURGERKING"]),
        Brand("Jollibee", "Food", .shop, ["JOLLIBEE"]),
        Brand("Pepper Lunch", "Food", .shop, ["PEPPER LUNCH", "PEPPER LUNCH EXPRESS"]),
        Brand("MOS Burger", "Food", .shop, ["MOS BURGER", "MOSBURGER"]),
        Brand("Pizza Hut", "Food", .shop, ["PIZZA HUT", "PIZZAHUT"]),
        Brand("Domino's", "Food", .shop, ["DOMINO'S", "DOMINO'S PIZZA", "DOMINOS PIZZA"]),
        Brand("Shake Shack", "Food", .shop, ["SHAKE SHACK", "SHAKESHACK"]),
        Brand("Five Guys", "Food", .shop, ["FIVE GUYS", "FIVEGUYS"]),
        Brand("PizzaExpress", "Food", .shop, ["PIZZAEXPRESS", "PIZZA EXPRESS"]),
        Brand("Café de Coral", "Food", .shop, ["CAFE DE CORAL", "CAFÉ DE CORAL", "CAFEDECORAL"]),
        Brand("Fairwood", "Food", .shop, ["FAIRWOOD"]),
        Brand("Maxim's", "Food", .shop, ["MAXIM'S", "MAXIMS CATERERS", "MAXIMS CAKES", "MAXIMS HK"]),
        Brand("Tai Hing", "Food", .shop, ["TAI HING", "TAIHING"]),
        Brand("TamJai", "Food", .shop, ["TAMJAI", "TAM JAI", "TAM CHAI YUNNAN", "譚仔雲南米線"]),
        Brand("TamJai SamGor", "Food", .shop, ["TAMJAI SAMGOR", "TAM JAI SAM GOR", "TAMJAI SAM GOR", "TAMJAISAMGOR", "譚仔三哥"]),
        Brand("Yoshinoya", "Food", .shop, ["YOSHINOYA"]),
        Brand("Genki Sushi", "Food", .shop, ["GENKI SUSHI", "GENKISUSHI", "元氣壽司"]),
        Brand("Sushiro", "Food", .shop, ["SUSHIRO"]),
        Brand("Ichiran", "Food", .shop, ["ICHIRAN"]),
        Brand("Saizeriya", "Food", .shop, ["SAIZERIYA"]),
        Brand("Sukiya", "Food", .shop, ["SUKIYA"]),
        Brand("Marugame Seimen", "Food", .shop, ["MARUGAME SEIMEN", "MARUGAME UDON", "丸亀製麵"]),
        Brand("CoCo Ichibanya", "Food", .shop, ["COCO ICHIBANYA", "COCOICHI", "COCO ICHIBAN YA"]),
        Brand("Ippudo", "Food", .shop, ["IPPUDO"]),
        Brand("Haidilao", "Food", .shop, ["HAIDILAO", "HAI DI LAO", "海底撈火鍋"]),
        Brand("Din Tai Fung", "Food", .shop, ["DIN TAI FUNG", "DINTAIFUNG"]),
        Brand("Tim Ho Wan", "Food", .shop, ["TIM HO WAN", "TIMHOWAN"]),
        Brand("Tsui Wah", "Food", .shop, ["TSUI WAH", "TSUIWAH", "翠華餐廳"]),
        Brand("Kam Kee Café", "Food", .shop, ["KAM KEE CAFE", "KAM KEE CAFÉ", "金記冰室"]),
        Brand("Oliver's Super Sandwiches", "Food", .shop, ["OLIVER'S SUPER SANDWICHES", "OLIVERS SUPER SANDWICHES"]),
        Brand("Pret A Manger", "Food", .shop, ["PRET A MANGER", "PRETAMANGER"]),
        Brand("Kee Wah Bakery", "Food", .shop, ["KEE WAH BAKERY", "KEE WAH", "奇華餅家"]),
        Brand("Saint Honore Cake Shop", "Food", .shop, ["SAINT HONORE CAKE", "SAINT HONORÉ CAKE", "聖安娜餅屋"]),
        Brand("Häagen-Dazs", "Food", .shop, ["HAAGEN-DAZS", "HÄAGEN-DAZS", "HAAGEN DAZS", "HAAGENDAZS"]),

        // MARK: - Food · Coffee and tea

        Brand("Starbucks", "Food", .shop, ["STARBUCKS", "STARBUCKS COFFEE", "STARBUCKSCOFFEE"]),
        Brand("Pacific Coffee", "Food", .shop, ["PACIFIC COFFEE", "PACIFICCOFFEE"]),
        Brand("% Arabica", "Food", .shop, ["% ARABICA", "%ARABICA", "ARABICA COFFEE"]),
        Brand("Blue Bottle Coffee", "Food", .shop, ["BLUE BOTTLE", "BLUEBOTTLE COFFEE"]),
        Brand("Tim Hortons", "Food", .shop, ["TIM HORTONS", "TIMHORTONS"]),
        Brand("HEYTEA", "Food", .shop, ["HEYTEA", "HEY TEA"]),
        Brand("Mixue", "Food", .shop, ["MIXUE", "MI XUE BING CHENG", "蜜雪冰城"]),
        Brand("CHAGEE", "Food", .shop, ["CHAGEE", "霸王茶姬"]),
        Brand("Gong cha", "Food", .shop, ["GONG CHA", "GONGCHA"]),
        Brand("TenRen's Tea", "Food", .shop, ["TENREN'S TEA", "TEN REN TEA", "TENRENS TEA", "天仁茗茶"]),
        Brand("CHICHA San Chen", "Food", .shop, ["CHICHA SAN CHEN", "CHICHASANCHEN", "吃茶三千"]),
        Brand("Nayuki", "Food", .shop, ["NAYUKI", "NAIXUE", "奈雪的茶"]),
        Brand("Luckin Coffee", "Food", .shop, ["LUCKIN COFFEE", "LUCKINCOFFEE", "瑞幸咖啡"]),
        Brand("NOC Coffee Co.", "Food", .shop, ["NOC COFFEE", "NOCCOFFEE"]),
        Brand("The Coffee Academïcs", "Food", .shop, ["COFFEE ACADEMICS", "COFFEE ACADEMÏCS"]),

        // MARK: - Food · Delivery

        Brand("foodpanda", "Food", .online, ["FOODPANDA", "FOOD PANDA"]),
        Brand("Deliveroo", "Food", .online, ["DELIVEROO"]),
        Brand("Uber Eats", "Food", .online, ["UBER EATS", "UBEREATS", "UBER *EATS", "UBER*EATS", "UBER * EATS"]),

        // MARK: - Groceries

        Brand("7-Eleven", "Groceries", .shop, ["7-ELEVEN", "7 ELEVEN", "7ELEVEN", "SEVEN ELEVEN"]),
        Brand("Circle K", "Groceries", .shop, ["CIRCLE K", "CIRCLE-K", "CIRCLEK"]),
        // Exact grocery aliases such as ParknShop retain their original spelling.
        Brand("PARKnSHOP", "Groceries", .shop, ["PARKNSHOP HK", "PARKNSHOP SUPERMARKET", "PARK N SHOP SUPERMARKET", "百佳超級市場"]),
        Brand("Wellcome", "Groceries", .shop, ["WELLCOME", "惠康超級市場"]),
        Brand("fusion", "Groceries", .shop, ["FUSION BY PARKNSHOP", "FUSION SUPERMARKET"]),
        Brand("Kmart", "Groceries", .shop, ["KMART", "K-MART", "K MART"]),
        Brand("city'super", "Groceries", .shop, ["CITY'SUPER", "CITYSUPER"]),
        Brand("AEON", "Groceries", .shop, ["AEON STORES", "AEON STYLE", "AEON SUPERMARKET", "AEON HK"]),
        Brand("YATA", "Groceries", .shop, ["YATA", "一田超市"]),
        Brand("DON DON DONKI", "Groceries", .shop, ["DON DON DONKI", "DONDONDONKI", "DONKI"]),
        Brand("759 Store", "Groceries", .shop, ["759 STORE", "759STORE", "759阿信屋"]),
        Brand("Best Mart 360", "Groceries", .shop, ["BEST MART 360", "BESTMART 360", "BESTMART360"]),
        Brand("M&S Food", "Groceries", .shop, ["M&S FOOD", "MARKS & SPENCER FOOD", "MARKS AND SPENCER FOOD"]),

        // MARK: - Health and beauty

        Brand("Watsons", "Health", .shop, ["WATSONS", "WATSON'S HK"]),
        Brand("Mannings", "Health", .shop, ["MANNINGS"]),
        Brand("Sa Sa", "Shopping", .shop, ["SASA", "SA SA COSMETICS", "SA SA INTERNATIONAL", "SA SA HK"]),
        Brand("Bonjour", "Shopping", .shop, ["BONJOUR COSMETICS", "BONJOUR HK", "BONJOUR HOLDINGS"]),
        Brand("Sephora", "Shopping", .shop, ["SEPHORA"]),
        Brand("L'Oréal", "Shopping", .shop, ["L'OREAL", "L'ORÉAL", "LOREAL"]),
        Brand("L'Occitane", "Shopping", .shop, ["L'OCCITANE", "LOCCITANE"]),
        Brand("Estée Lauder", "Shopping", .shop, ["ESTEE LAUDER", "ESTÉE LAUDER"]),
        Brand("Kiehl's", "Shopping", .shop, ["KIEHL'S", "KIEHLS"]),
        Brand("Shiseido", "Shopping", .shop, ["SHISEIDO"]),
        Brand("The Body Shop", "Shopping", .shop, ["THE BODY SHOP", "THEBODYSHOP"]),

        // MARK: - Shopping · Fashion, luxury and home

        Brand("Uniqlo", "Shopping", .shop, ["UNIQLO", "UNIQLO.COM"]),
        Brand("GU", "Shopping", .shop, ["GU HK", "GU HONG KONG", "GU HYSAN", "GU MIRA", "GU MIRAMAR"]),
        Brand("Zara", "Shopping", .shop, ["ZARA"]),
        Brand("H&M", "Shopping", .shop, ["H&M", "HENNES & MAURITZ", "HENNES AND MAURITZ"]),
        Brand("MUJI", "Shopping", .shop, ["MUJI", "MUJI HONG KONG", "無印良品"]),
        Brand("Dior", "Shopping", .shop, ["DIOR", "CHRISTIAN DIOR"]),
        Brand("Chanel", "Shopping", .shop, ["CHANEL"]),
        Brand("Louis Vuitton", "Shopping", .shop, ["LOUIS VUITTON", "LOUISVUITTON"]),
        Brand("Gucci", "Shopping", .shop, ["GUCCI"]),
        Brand("Hermès", "Shopping", .shop, ["HERMES", "HERMÈS"]),
        Brand("Prada", "Shopping", .shop, ["PRADA"]),
        Brand("Burberry", "Shopping", .shop, ["BURBERRY"]),
        Brand("Cartier", "Shopping", .shop, ["CARTIER"]),
        Brand("Tiffany & Co.", "Shopping", .shop, ["TIFFANY & CO", "TIFFANY AND CO"]),
        Brand("Chow Tai Fook", "Shopping", .shop, ["CHOW TAI FOOK", "CHOWTAIFOOK"]),
        Brand("Coach", "Shopping", .shop, ["COACH LEATHERWARE", "COACH HONG KONG LIMITED", "COACH OUTLET"]),
        Brand("Gap", "Shopping", .shop, ["GAP APPAREL", "GAP FACTORY STORE", "GAP.COM"]),
        Brand("Next", "Shopping", .shop, ["NEXT RETAIL", "NEXTDIRECT.COM", "NEXT.CO.UK"]),
        Brand("Nike", "Shopping", .shop, ["NIKE", "NIKE.COM", "NIKE STORE"]),
        Brand("adidas", "Shopping", .shop, ["ADIDAS"]),
        Brand("Skechers", "Shopping", .shop, ["SKECHERS"]),
        Brand("lululemon", "Shopping", .shop, ["LULULEMON"]),
        Brand("Decathlon", "Shopping", .shop, ["DECATHLON HK", "DECATHLON HONG KONG", "DECATHLON.COM.HK"]),
        Brand("IKEA", "Shopping", .shop, ["IKEA"]),
        Brand("Francfranc", "Shopping", .shop, ["FRANCFRANC"]),
        Brand("Miniso", "Shopping", .shop, ["MINISO", "名創優品"]),

        // MARK: - Shopping · Electronics

        Brand("Apple Store", "Shopping", .shop, ["APPLE STORE", "APPLE HONG KONG", "APPLE ONLINE STORE", "APPLE RETAIL HK"]),
        Brand("Fortress", "Shopping", .shop, ["FORTRESS HK", "FORTRESS HONG KONG", "FORTRESS ELECTRIC", "FORTRESS.COM.HK"]),
        Brand("Broadway", "Shopping", .shop, ["BROADWAY PHOTO", "BROADWAY ELECTRONICS", "BROADWAY COMPUTER", "BROADWAY.COM.HK"]),
        Brand("Xiaomi", "Shopping", .shop, ["XIAOMI", "MI HOME HK", "小米之家"]),
        Brand("Samsung", "Shopping", .shop, ["SAMSUNG"]),
        Brand("Sony", "Shopping", .shop, ["SONY STORE", "SONY HONG KONG", "SONY HK"]),
        Brand("Huawei", "Shopping", .shop, ["HUAWEI"]),

        // MARK: - Shopping · Online marketplaces

        Brand("Amazon", "Shopping", .online, ["AMAZON", "AMAZON.COM", "AMAZON.CO.JP", "AMZN", "AMZN MKTP", "AMZN.COM"]),
        Brand("Taobao", "Shopping", .online, ["TAOBAO", "TAO BAO", "TAOBAO.COM"]),
        Brand("HKTVmall", "Shopping", .online, ["HKTVMALL", "HKTV MALL"]),
        Brand("Tmall", "Shopping", .online, ["TMALL", "TMALL.COM"]),
        Brand("JD.com", "Shopping", .online, ["JD.COM", "JINGDONG"]),
        Brand("AliExpress", "Shopping", .online, ["ALIEXPRESS", "ALI EXPRESS"]),
        Brand("iHerb", "Shopping", .online, ["IHERB"]),
        Brand("SHEIN", "Shopping", .online, ["SHEIN"]),

        // MARK: - Transport

        Brand("Uber", "Transport", .online, ["UBER", "UBER TRIP", "UBER *TRIP", "UBER*TRIP", "UBER.COM"]),
        Brand("HKTaxi", "Transport", .online, ["HKTAXI", "HK TAXI APP"]),
        Brand("DiDi", "Transport", .online, ["DIDI", "DIDI CHUXING", "DIDI GLOBAL", "滴滴出行"]),
        Brand("Fly Taxi", "Transport", .online, ["FLY TAXI", "FLYTAXI"]),
        Brand("Citybus", "Transport", .shop, ["CITYBUS", "CITYBUS LIMITED"]),
        Brand("KMB", "Transport", .shop, ["KMB", "KOWLOON MOTOR BUS", "九龍巴士"]),
        Brand("Cathay Pacific", "Transport", .online, ["CATHAY PACIFIC", "CATHAYPACIFIC", "國泰航空"]),
        Brand("HK Express", "Transport", .online, ["HK EXPRESS", "HKEXPRESS", "HONG KONG EXPRESS AIRWAYS", "香港快運"]),
        Brand("Hong Kong Airlines", "Transport", .online, ["HONG KONG AIRLINES", "HK AIRLINES", "香港航空"]),
        Brand("Greater Bay Airlines", "Transport", .online, ["GREATER BAY AIRLINES", "大灣區航空"]),
        Brand("Shell", "Transport", .shop, ["SHELL HK", "SHELL SERVICE", "SHELL HONG KONG", "SHELL PETROL"]),
        Brand("Caltex", "Transport", .shop, ["CALTEX"]),
        Brand("Esso", "Transport", .shop, ["ESSO"]),
        Brand("Sinopec", "Transport", .shop, ["SINOPEC"]),
        Brand("HKeToll", "Transport", .online, ["HKETOLL", "HK E TOLL"]),

        // MARK: - Entertainment · Subscriptions and games

        Brand("Apple Services", "Entertainment", .online, [
            "APPLE.COM/BILL", "APPLE SERVICES", "ITUNES.COM/BILL", "APPLE MUSIC", "APP STORE", "ICLOUD", "APPLE TV+"
        ]),
        Brand("Netflix", "Entertainment", .online, ["NETFLIX", "NETFLIX.COM"]),
        Brand("Spotify", "Entertainment", .online, ["SPOTIFY", "SPOTIFY.COM"]),
        Brand("Disney+", "Entertainment", .online, ["DISNEY+", "DISNEY PLUS", "DISNEYPLUS", "DISNEYPLUS.COM"]),
        Brand("YouTube Premium", "Entertainment", .online, ["YOUTUBE PREMIUM", "YOUTUBEPREMIUM", "YOUTUBE MUSIC", "YOUTUBE PREM"]),
        Brand("ChatGPT", "Entertainment", .online, ["CHATGPT", "CHAT GPT", "OPENAI", "OPENAI.COM"]),
        Brand("Steam Games", "Entertainment", .online, [
            "STEAMGAMES", "STEAMGAMES.COM", "STEAMPOWERED.COM", "STEAM GAMES", "STEAM PURCHASE", "STEAM WALLET"
        ]),
        Brand("PlayStation", "Entertainment", .online, ["PLAYSTATION", "PLAYSTATION NETWORK", "SONY INTERACTIVE ENTERTAINMENT"]),
        Brand("Nintendo", "Entertainment", .online, ["NINTENDO", "NINTENDO ESHOP"]),
        Brand("Xbox", "Entertainment", .online, ["XBOX", "XBOX GAME PASS"]),
        Brand("Google Play", "Entertainment", .online, ["GOOGLE PLAY", "GOOGLE*PLAY", "GOOGLEPLAY"]),
        Brand("Prime Video", "Entertainment", .online, ["PRIME VIDEO", "PRIMEVIDEO", "AMAZON PRIME VIDEO"]),
        Brand("HBO Max", "Entertainment", .online, ["HBO MAX", "HBOMAX"]),
        Brand("Viu Premium", "Entertainment", .online, ["VIU PREMIUM", "VIU.COM", "VIU SUBSCRIPTION"]),
        Brand("KKBOX", "Entertainment", .online, ["KKBOX"]),

        // MARK: - Entertainment · Cinemas and attractions

        Brand("Broadway Circuit", "Entertainment", .shop, ["BROADWAY CIRCUIT", "BROADWAY CINEMA", "BROADWAY CINEMAS", "百老匯院線"]),
        Brand("MCL Cinemas", "Entertainment", .shop, ["MCL CINEMA", "MCL CINEMAS", "MCL TICKET", "MCL TICKETING"]),
        Brand("UA Cinemas", "Entertainment", .shop, ["UA CINEMA", "UA CINEMAS", "UA CINE TIMES"]),
        Brand("Emperor Cinemas", "Entertainment", .shop, ["EMPEROR CINEMA", "EMPEROR CINEMAS", "英皇戲院"]),
        Brand("Hong Kong Disneyland", "Entertainment", .shop, ["HONG KONG DISNEYLAND", "HK DISNEYLAND", "香港迪士尼樂園"]),
        Brand("Ocean Park", "Entertainment", .shop, ["OCEAN PARK HONG KONG", "OCEAN PARK HK", "香港海洋公園"]),

        // MARK: - Bills

        Brand("CLP", "Bills", .online, ["CLP", "CLP POWER", "CHINA LIGHT AND POWER", "中華電力"]),
        Brand("HK Electric", "Bills", .online, ["HK ELECTRIC", "HKELECTRIC", "HONGKONG ELECTRIC", "HONG KONG ELECTRIC", "香港電燈"]),
        Brand("Towngas", "Bills", .online, ["TOWNGAS", "HONG KONG AND CHINA GAS", "香港中華煤氣"]),
        Brand("CSL", "Bills", .online, ["CSL", "CSL MOBILE"]),
        Brand("3HK", "Bills", .online, ["3HK", "THREE HONG KONG", "HUTCHISON TELEPHONE"]),
        Brand("SmarTone", "Bills", .online, ["SMARTONE", "SMARTONE MOBILE"]),
        Brand("China Mobile HK", "Bills", .online, ["CHINA MOBILE HK", "CHINA MOBILE HONG KONG", "CMHK", "中國移動香港"]),
        Brand("HKBN", "Bills", .online, ["HKBN", "HONG KONG BROADBAND", "香港寬頻"]),
        Brand("NETVIGATOR", "Bills", .online, ["NETVIGATOR"]),
        Brand("Now TV", "Bills", .online, ["NOW TV", "NOWTV"])
    ]
}
