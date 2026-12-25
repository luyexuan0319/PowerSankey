import Foundation

// Keep the residual's identity shared across the footer and its ribbon.
struct BalanceReadoutState {
    static let wheelDuration: TimeInterval = 0.40
    private(set) var text = "—"
    private(set) var epoch = 0
    private var route: Int?

    mutating func update(_ value:String, routeRevision:Int, allowsRolling:Bool,separator:String=".") {
        if route != routeRevision || (text != value && (!allowsRolling ||
            PowerNumberToken.roll(from:text,to:value,separator:separator) == .replace)) {
            epoch += 1
        }
        text=value
        route=routeRevision
    }
}

enum PowerNumberMotion {case replace,native}

// An equation or an hours+minutes label contains interdependent numbers;
// mixing their digits would misstate the actual reading.
struct PowerNumberToken {
    let head:String,amount:String,tail:String,value:Double
    let power:Bool
    private static let regex=try! NSRegularExpression(pattern:"[-−+]?\\p{Nd}+(?:[.,٫]\\p{Nd}+)?")
    init?(_ s:String, separator:String) {
        guard !s.contains("<"),!s.contains("﹤") else{return nil}
        let ms=Self.regex.matches(in:s,range:NSRange(s.startIndex...,in:s))
        guard ms.count==1,let m=ms.first,let r=Range(m.range,in:s) else{return nil}
        let raw=String(s[r])
        let sign=raw.first.map{"+-−".contains($0)} ?? false
        let digits=sign ? String(raw.dropFirst()):raw
        let groups=digits.components(separatedBy:separator)
        guard groups.count<=2,groups.allSatisfy({!$0.isEmpty&&$0.allSatisfy{$0.wholeNumberValue != nil}}) else{return nil}
        let number=groups.map{$0.compactMap{ $0.wholeNumberValue }.map(String.init).joined()}.joined(separator:".")
        let normalized=(raw.hasPrefix("-")||raw.hasPrefix("−") ? "-":"")+number
        guard let n=Double(normalized),n.isFinite else{return nil}
        let after=String(s[r.upperBound...])
        let cleaned=after.unicodeScalars.filter{$0.properties.generalCategory != .format}
        let units=String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in:.whitespacesAndNewlines)
        let watts=units=="W" || units.hasPrefix("W ") || units.hasPrefix("W（") || units.hasPrefix("W(")
        let percent=["%","٪","％"].contains(units)
        let temperature=["°C","°F","℃","℉"].contains(units)
        let time=["min","minute","minutes","hour","hours","分钟","分鐘","小时","小時"].contains(units)
        guard watts||percent||temperature||time else{return nil}
        // The sign, qualifier, unit and bidi/spacing are fixed glyphs.
        head=String(s[..<r.lowerBound])+(sign ? String(raw.prefix(1)):"")
        amount=digits;tail=after;value=n
        power=watts
    }
    static func roll(from old:String,to new:String,separator:String)->PowerNumberMotion {
        guard let a=Self(old,separator:separator),let b=Self(new,separator:separator),
              a.head==b.head,a.tail==b.tail,
              a.value != b.value,(!a.power || (a.value != 0 && b.value != 0)) else{return .replace}
        // Let SwiftUI match and move the changed digit positions itself.
        // Multi-digit, different precision and integer-width changes also
        // belong to the system transition, not a separate animation.
        return .native
    }
}

struct PowerWattFormat: Equatable {
    var separator = "."
    var revision = 0
}
