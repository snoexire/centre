import Foundation

// Reads a payment from the text of any app's "successful" screen. Back Tap
// runs a shortcut that screenshots the screen, reads its text on the device
// and passes it here. Nothing depends on one app's exact wording: Centre looks
// for a success word, an HK$ amount, who was paid and, when shown, the time
// and transaction number. Only those fields leave this parser.
nonisolated enum ScreenPaymentParser {
    struct Result: Equatable {
        var payment: WalletNotificationRouter.Payment
        // The app's transaction number, when the screen shows one.
        var reference: String?
        // True when the date came from the screen (an older payment
        // opened from history) rather than "now".
        var dateFromScreen: Bool
        var isTransfer: Bool
    }

    static let parserID = "screen.v2"

    static func parse(_ text: String, date: Date) -> WalletNotificationRouter.Payment? {
        read(text, now: date)?.payment
    }

    static func read(_ text: String, now: Date) -> Result? {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty,
              !lines.contains(where: { $0.contains(failure) }),
              lines.contains(where: { $0.contains(success) }),
              let amount = amount(in: lines) else { return nil }

        let method = paymentMethod(in: lines)
        let isTransfer = lines.contains { $0.contains(transferWord) }
        let screenDate = screenDate(in: lines, now: now)
        let merchant = payee(in: lines) ?? method.fallbackName

        let payment = WalletNotificationRouter.Payment(
            amountInCents: amount,
            currencyCode: "HKD",
            merchant: merchant,
            category: isTransfer ? "Transfer" : "Needs details",
            paymentMethod: method.name,
            date: screenDate ?? now,
            parserID: parserID
        )
        return Result(
            payment: payment,
            reference: reference(in: lines),
            dateFromScreen: screenDate != nil,
            isTransfer: isTransfer
        )
    }

    // MARK: - Success and failure

    private static let success = #/success|completed|成功|已支付|已付款|已轉賬|已转账|已轉帳/#.ignoresCase()
    private static let failure = #/fail|unsuccessful|declined|cancelled|canceled|pending|processing|失敗|失败|處理中|处理中|已取消/#.ignoresCase()
    private static let transferWord = #/transfer|sent to|轉賬|转账|轉帳|轉數快/#.ignoresCase()

    // MARK: - Amount

    // HK$45.00, HKD 1.00, -HKD 1.00, $1,234.50, HK$ 45
    private static let money = #/(?:HK\$|HKD|\$)\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.([0-9]{1,2}))?(?![0-9.])/#.ignoresCase()
    // 10.00 HKD, 1,234.50 HK$ (HSBC writes the currency after).
    private static let moneyAfter = #/(?:^|[^0-9.,])([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.([0-9]{1,2}))?\s*(?:HKD|HK\$)/#.ignoresCase()
    private static let currencyOnly = #/[-−]?\s*(?:HK\$|HKD|\$)/#.ignoresCase()
    private static let bareNumber = #/([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.([0-9]{1,2}))?/#
    // Amounts that are not what was paid.
    private static let notThePayment = #/balance|remaining|available|fee|discount|coupon|reward|cash ?back|saved|original|limit|餘額|余额|手續費|手续费|優惠|优惠|回贈|回赠|原價|原价|限額|限额/#.ignoresCase()

    // The first HK$ amount that isn't a balance, fee or discount. Payment
    // screens put the amount paid at the top, above any balance.
    private static func amount(in lines: [String]) -> Int? {
        for (index, line) in lines.enumerated() {
            if line.contains(notThePayment) || hasForeignCurrency(line) { continue }
            // A label on its own line ("Balance remaining") covers the value below it.
            if index > 0, lines[index - 1].contains(notThePayment),
               lines[index - 1].firstMatch(of: money) == nil { continue }

            if let match = line.firstMatch(of: money) {
                if let cents = cents(String(match.1), match.2.map(String.init)) { return cents }
            } else if let match = line.firstMatch(of: moneyAfter) {
                if let cents = cents(String(match.1), match.2.map(String.init)) { return cents }
            } else if index > 0, lines[index - 1].wholeMatch(of: currencyOnly) != nil,
                      let match = line.wholeMatch(of: bareNumber) {
                // "HKD" and "1.00" read as two lines.
                if let cents = cents(String(match.1), match.2.map(String.init)) { return cents }
            }
        }
        return nil
    }

    private static func cents(_ dollars: String, _ fraction: String?) -> Int? {
        guard let whole = Int(dollars.replacing(",", with: "")), whole <= 100_000 else { return nil }
        let part = fraction.map { $0.count == 1 ? $0 + "0" : $0 } ?? "00"
        guard let fractionValue = Int(part) else { return nil }
        let cents = whole * 100 + fractionValue
        return (1...10_000_000).contains(cents) ? cents : nil
    }

    private static let currencyCodes = Set(Locale.Currency.isoCurrencies.map(\.identifier))
        .subtracting(["HKD"]).union(["RMB", "CNH"])

    // US$, MOP$, ¥, RMB 12… A line in another currency is never the HK$ amount.
    private static func hasForeignCurrency(_ line: String) -> Bool {
        if line.unicodeScalars.contains(where: { $0.properties.generalCategory == .currencySymbol && $0 != "$" }) {
            return true
        }
        let upper = line.uppercased()
        for word in upper.matches(of: #/([A-Z]+)(\$?)/#) {
            if !word.2.isEmpty && word.1 != "HK" { return true }
            guard currencyCodes.contains(String(word.1)) else { continue }
            let following = upper[word.range.upperBound...].first(where: { !$0.isWhitespace })
            let preceding = upper[..<word.range.lowerBound].last(where: { !$0.isWhitespace })
            if following?.isNumber == true || preceding?.isNumber == true { return true }
        }
        return line.contains(#/[0-9]\s*[元圆圓]/#)
    }

    // MARK: - Who was paid

    private static let sentTo = #/(?:sent to|paid to|transfer(?:red)? to|pay to|to|付款給|付款给|轉賬給|转账给|轉帳給)\s*[:：]?\s+(.+)/#.ignoresCase()
    private static let payeeLabel = #/(?:to|payee|payee name|merchant|merchant name|recipient|recipient name|receiver|shop|收款方|收款人|收款商戶|商戶|商户|對方|对方)(?:\s*[:：]\s*|\s+|$)(.*)/#.ignoresCase()
    private static let masked = #/\s*[(（][^)）]*\*[^)）]*(?:[)）]|$)/#

    // Row labels on detail screens. Text reading sometimes gives the left
    // column first ("Payment Method", "Payee", "Receiving Account") and then
    // the right column, so a label's value isn't always on the next line.
    private static let rowLabel = #/(?:payment method|receiving account|recipient[’'‘]?s? account|account(?: no\.?| number)?|remarks?|note|message|payee|payee name|merchant|merchant name|recipient|receiver|to|from|time|date|date and time|transfer date|transfer type|submission time|fees?|transaction (?:no\.?|number|id|time)|reference(?: no\.?| number)?|order (?:no\.?|number)|FPS ID|amount|status|付款方式|支付方式|收款賬戶|收款账户|收款帳戶|收款方|收款人|商戶|商户|備註|备注|時間|时间|交易號碼|交易号码)\s*[:：]?/#.ignoresCase()

    private static func isRowLabel(_ line: String) -> Bool {
        line.wholeMatch(of: rowLabel) != nil
    }

    private static func payee(in lines: [String]) -> String? {
        for (index, line) in lines.enumerated() {
            guard let match = line.wholeMatch(of: payeeLabel) else { continue }
            if let name = cleanName(String(match.1)) { return name }
            guard index + 1 < lines.count else { continue }
            if !isRowLabel(lines[index + 1]) {
                if let name = cleanName(lines[index + 1]) { return name }
                continue
            }
            // Labels read as a column: the value is in the same place in
            // the column of values that follows.
            var start = index
            while start > 0, isRowLabel(lines[start - 1]) { start -= 1 }
            var end = index
            while end + 1 < lines.count, isRowLabel(lines[end + 1]) { end += 1 }
            // A value can run over two lines (a bank name and its account
            // number), so look a little further for the first real name.
            let valueIndex = end + 1 + (index - start)
            for candidate in valueIndex..<min(valueIndex + 3, lines.count) {
                if let name = cleanName(lines[candidate]) { return name }
            }
        }
        for line in lines {
            if let match = line.wholeMatch(of: sentTo), let name = cleanName(String(match.1)) {
                return name
            }
        }
        return nil
    }

    // "Jack Tsui (TSUI, C** T***)" → "Jack Tsui". Masked names and
    // account numbers are never kept.
    private static func cleanName(_ raw: String) -> String? {
        let name = raw.replacing(masked, with: "")
            .replacing(#/\s*(?:…|\.\.\.)$/#, with: "")
            .replacing(#/\s*[(（][^)）]*[)）]\s*$/#, with: "")
            .trimmingCharacters(in: .whitespaces)
        guard name.contains(where: \.isLetter), !name.contains("*"),
              !isRowLabel(name), name.firstMatch(of: money) == nil else { return nil }
        return String(name.prefix(100))
    }

    // MARK: - Which app

    private struct Method: Sendable {
        let name: String
        let fallbackName: String
    }

    // The app named first on the screen wins: an HSBC transfer to an
    // AlipayHK wallet says "HSBC" (From) before "Alipay" (To).
    private static let methods: [(Regex<Substring>, Method)] = [
        (#/alipay|支付寶|支付宝/#.ignoresCase(), Method(name: "Alipay", fallbackName: "AlipayHK")),
        (#/wechat|微信/#.ignoresCase(), Method(name: "WeChat Pay", fallbackName: "WeChat Pay")),
        (#/\bpayme\b/#.ignoresCase(), Method(name: "PayMe", fallbackName: "PayMe")),
        (#/\bFPS\b|轉數快|转数快/#, Method(name: "FPS", fallbackName: "FPS transfer")),
        (#/HSBC|滙豐|匯豐|汇丰|Hang Seng|恒生|Bank of China|BOCHK|中銀|中银|Standard Chartered|渣打|\bMox\b|ZA Bank|\blivi\b|Citibank|\bDBS\b|星展/#.ignoresCase(),
         Method(name: "Bank transfer", fallbackName: "Bank transfer"))
    ]
    // AlipayHK's screens don't always say "AlipayHK" (it's in the logo),
    // so its own wording counts when no app is named.
    private static let fps = #/\bFPS\b|轉數快|转数快/#
    private static let alipayWording = #/notify friend|HKD balance|subject to the payment page/#.ignoresCase()

    private static func paymentMethod(in lines: [String]) -> Method {
        for line in lines {
            for (pattern, method) in methods where line.contains(pattern) {
                // A bank transfer sent by FPS is recorded as FPS.
                if method.name == "Bank transfer",
                   lines.contains(where: { $0.contains(fps) }) {
                    return Method(name: "FPS", fallbackName: "FPS transfer")
                }
                return method
            }
        }
        if lines.contains(where: { $0.contains(alipayWording) }) {
            return Method(name: "Alipay", fallbackName: "AlipayHK")
        }
        return Method(name: "Other", fallbackName: "Payment")
    }

    // MARK: - When

    // 14/12/26 17:46:24 · 14/12/2026 17:46 · 2026-12-14 17:46:24 · 2026/12/14 17:46
    private static let yearFirst = #/(\d{4})[/.-](\d{1,2})[/.-](\d{1,2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?/#
    private static let dayFirst = #/(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d{2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?/#

    // 14 Dec 2026 19:55 HKT, with the time on the same line or the next.
    private static let monthName = #/(\d{1,2})\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?,?\s+(\d{4})(?:,?\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?/#.ignoresCase()
    private static let timeOnly = #/(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s*[A-Za-z]{2,4})?/#
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static func screenDate(in lines: [String], now: Date) -> Date? {
        for (index, line) in lines.enumerated() {
            var components = DateComponents()
            if let m = line.firstMatch(of: monthName),
               let month = months.firstIndex(of: m.2.lowercased()) {
                components.year = Int(m.3)
                components.month = month + 1
                components.day = Int(m.1)
                if let hour = m.4, let minute = m.5 {
                    components.hour = Int(hour)
                    components.minute = Int(minute)
                    components.second = m.6.flatMap { Int($0) } ?? 0
                } else if index + 1 < lines.count,
                          let time = lines[index + 1].wholeMatch(of: timeOnly) {
                    components.hour = Int(time.1)
                    components.minute = Int(time.2)
                    components.second = time.3.flatMap { Int($0) } ?? 0
                } else {
                    continue
                }
            } else if let m = line.firstMatch(of: yearFirst) {
                components.year = Int(m.1)
                components.month = Int(m.2)
                components.day = Int(m.3)
                components.hour = Int(m.4)
                components.minute = Int(m.5)
                components.second = m.6.flatMap { Int($0) } ?? 0
            } else if let m = line.firstMatch(of: dayFirst) {
                // Hong Kong writes the day first.
                let year = Int(m.3) ?? 0
                components.year = year < 100 ? year + 2000 : year
                components.month = Int(m.2)
                components.day = Int(m.1)
                components.hour = Int(m.4)
                components.minute = Int(m.5)
                components.second = m.6.flatMap { Int($0) } ?? 0
            } else {
                continue
            }
            let calendar = Calendar.current
            guard let date = calendar.date(from: components),
                  calendar.component(.day, from: date) == components.day,
                  calendar.component(.month, from: date) == components.month,
                  date <= now.addingTimeInterval(5 * 60),
                  date >= now.addingTimeInterval(-400 * 24 * 60 * 60) else { continue }
            return date
        }
        return nil
    }

    // MARK: - Transaction number

    private static let referenceLabel = #/(?:transaction (?:no\.?|number|id)|reference(?: no\.?| number)?|ref\.? no\.?|order (?:no\.?|number|id)|交易號碼|交易号码|交易編號|交易编号|參考編號|参考编号|訂單號|订单号)\s*[:：]?\s*(.*)/#.ignoresCase()
    private static let referencePiece = #/[A-Za-z0-9-]{4,}/#

    // Long numbers wrap onto the next line; the pieces are joined.
    private static func reference(in lines: [String]) -> String? {
        // Sentences can start with "reference", so try each label until one
        // is followed by a real number.
        for (index, line) in lines.enumerated() {
            guard let match = line.wholeMatch(of: referenceLabel) else { continue }
            var pieces = [String]()
            let inline = String(match.1).replacing(" ", with: "")
            if inline.wholeMatch(of: referencePiece) != nil, inline.contains(where: \.isNumber) {
                pieces.append(inline)
            } else if !inline.isEmpty {
                continue
            }
            var next = index + 1
            while next < lines.count, pieces.count < 3 {
                let piece = lines[next].replacing(" ", with: "")
                guard piece.wholeMatch(of: referencePiece) != nil,
                      piece.contains(where: \.isNumber) else { break }
                pieces.append(piece)
                next += 1
            }
            let joined = pieces.joined()
            if joined.count >= 6 { return String(joined.prefix(64)) }
        }
        return nil
    }
}
