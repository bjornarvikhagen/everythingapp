import Testing
@testable import EverythingApp

@Suite("Formatters")
struct FormatterTests {
    @Test func raceClock() {
        #expect(Fmt.clock(1475) == "24:35")
        #expect(Fmt.clock(6312) == "1:45:12")
    }

    @Test func pace() {
        #expect(Fmt.pace(360) == "6:00 /km")
        #expect(Fmt.pace(296) == "4:56 /km")
    }

    @Test func amountsDoNotWrap() {
        let nbsp = "\u{00A0}"
        let text = Fmt.keepingNumbersTogether("up NOK 84 482 today, down to 82.1 kg, +1,04 %")
        #expect(text.contains("NOK\(nbsp)84\(nbsp)482"))
        #expect(text.contains("82.1\(nbsp)kg"))
        #expect(text.contains("1,04\(nbsp)%"))
        #expect(text.contains("up NOK"))  // ordinary words keep ordinary spaces
    }
}
