import Foundation
@testable import KalicoCore
import Testing

struct SearchRulesTests {
    private func place(_ kind: SearchRules.Place.Kind, _ name: String, isOn: Bool = true) -> SearchRules.Place {
        SearchRules.Place(id: "\(kind.rawValue):\(name)", kind: kind, name: name, isOn: isOn)
    }

    private func rules(_ terms: [String], _ places: [SearchRules.Place]? = nil) -> SearchRules {
        SearchRules(terms: terms, places: places ?? [place(.remote, "Brazil")], monthlySalary: [])
    }

    @Test(arguments: [
        (SearchRules.Place.Kind.remote, "Brazil", "Remoto no Brasil"),
        (.remote, "Worldwide", "Remoto no mundo"),
        (.remote, "Europe", "Remoto na Europa"),
        (.remote, "United States", "Remoto nos EUA"),
        (.remote, "Portugal", "Remoto em Portugal"),
        (.onsite, "Curitiba", "Presencial em Curitiba"),
        (.onsite, "Brazil", "Presencial no Brasil"),
        (.onsite, "Ireland", "Presencial na Irlanda"),
        (.onsite, "United Kingdom", "Presencial no Reino Unido"),
    ])
    func aPlaceIsNamedInPortuguese(_ kind: SearchRules.Place.Kind, _ name: String, _ title: String) {
        #expect(place(kind, name).title == title)
    }

    @Test(arguments: [
        ("BRL", "R$", "reais"), ("USD", "US$", "dólares"), ("EUR", "€", "euros"), ("CHF", "CHF", "CHF"),
        ("AUD", "AU$", "dólares australianos"), ("CAD", "CA$", "dólares canadenses"),
    ])
    func aSalaryShowsItsCurrency(_ currency: String, _ symbol: String, _ name: String) {
        let salary = SearchRules.Salary(currency: currency, amount: 5000)

        #expect(salary.symbol == symbol)
        #expect(salary.name == name)
    }

    @Test func aPayThatDecidesLessThanItSeemsSaysSo() {
        let pay = SearchRules.Salary(currency: "USD", amount: 6000)
        #expect(pay.note == nil)

        let preference = SearchRules.Salary(currency: "USD", amount: 6000, onsite: 16667, isRequired: false)
        #expect(preference.note
            == "É só uma preferência: vaga que paga menos também entra. Presencial: US$ 16.667.")
        #expect(SearchRules.Salary(currency: "USD", amount: 0, isRequired: false).note == nil)
    }

    @Test func aPlaceThatAsksForMoreSaysSoWhileItIsOn() {
        var brazil = place(.remote, "Brazil")
        var sanFrancisco = place(.onsite, "San Francisco")
        #expect(rules(["Swift"], [brazil, sanFrancisco]).placesNote == nil)

        (brazil.largeCompaniesOnly, sanFrancisco.needsVisa) = (true, true)
        #expect(rules(["Swift"], [brazil, sanFrancisco]).placesNote
            == "Remoto no Brasil só vale para as empresas da sua lista. "
            + "Presencial em San Francisco só vale com patrocínio de visto.")

        brazil.isOn = false
        #expect(rules(["Swift"], [brazil, sanFrancisco]).placesNote
            == "Presencial em San Francisco só vale com patrocínio de visto.")
    }

    @Test func aNewTermIsKeptOnceAndWithoutSpaces() {
        var rules = rules(["Swift"])
        rules.add("  visionOS ")
        rules.add("swift")
        rules.add(" ")
        #expect(rules.terms == ["Swift", "visionOS"])

        rules.add("iOS, macOS,, ios")
        #expect(rules.terms == ["Swift", "visionOS", "iOS", "macOS"])
    }

    @Test func aSearchNeedsATermAndAPlace() {
        #expect(rules(["Swift"]).gap == nil)
        #expect(rules([]).gap == .terms)
        #expect(rules(["Swift"], [place(.remote, "Brazil", isOn: false)]).gap == .places)
        #expect(rules(["Swift"], []).gap == .places)
    }

    @Test(arguments: [
        ("10.000", 10000), ("10000", 10000), ("5.0", 50), ("", 0), ("0", 0),
    ])
    func aTypedSalaryIsRead(_ typed: String, _ amount: Int) {
        #expect(MoneyText(typed)?.amount == amount)
    }

    @Test(arguments: ["10,5", "R$ 10", "-1", "123456789012"])
    func whatIsNotASalaryIsRefused(_ typed: String) {
        #expect(MoneyText(typed) == nil)
    }

    @Test func aSalaryIsWrittenLikeInBrazil() {
        #expect([0, 900, 5000, 13000, 1_250_000].map(MoneyText.text) == ["", "900", "5.000", "13.000", "1.250.000"])
    }
}
