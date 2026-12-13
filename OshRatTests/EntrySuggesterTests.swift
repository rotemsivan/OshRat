import Testing
import Foundation
import SwiftData
@testable import OshRat

/// Smart logging: what "תנועה חדשה" offers from the user's own history.
@MainActor
struct EntrySuggesterTests {

    private static func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: UserProfile.self, Account.self, Holding.self, Category.self,
                Transaction.self, TransactionAttachment.self, BudgetItem.self,
                Goal.self, FXRateSnapshot.self, UserProgress.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private static let calendar = EntrySuggester.calendar

    /// 2027-01-03 is a Sunday.
    private static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Inserts a row and returns its precedent. Callers pass rows newest first
    /// to the suggester, as the sheet's fetch does.
    private static func row(
        _ title: String, _ amount: Decimal, at date: Date,
        kind: TransactionKind = .expense, category: Category? = nil, account: Account? = nil,
        currency: String = "ILS", hasTime: Bool = true, in context: ModelContext
    ) -> Transaction {
        let tx = Transaction(amount: amount, kind: kind, date: date, title: title, currencyCode: currency,
                             category: category, account: account, hasTimeOfDay: hasTime)
        context.insert(tx)
        return tx
    }

    private static func precedents(_ rows: [Transaction]) -> [EntryPrecedent] {
        rows.sorted { $0.date > $1.date }.compactMap { EntryPrecedent($0) }
    }

    // MARK: - Matching a title

    @Test func matchingIgnoresFinalLettersAndNiqqud() throws {
        let context = try Self.makeContext()
        let rows = [Self.row("קַפֶה ומאפין", 18, at: Self.at(1, 9), in: context)]
        let match = EntrySuggester.match(title: "קפה ומאפינ", kind: .expense, in: Self.precedents(rows))
        #expect(match?.title == "קַפֶה ומאפין")
        #expect(EntrySuggester.match(title: "קפה", kind: .expense, in: Self.precedents(rows)) == nil)
    }

    @Test func theNewestRowsCategoryAndAccountWin() throws {
        let context = try Self.makeContext()
        let oldCategory = Category(name: "אוכל בחוץ", kind: .expense)
        let newCategory = Category(name: "בילויים", kind: .expense)
        let oldAccount = Account(name: "עו״ש", type: .current)
        let newAccount = Account(name: "ביט", type: .digitalWallet)
        [oldCategory, newCategory].forEach(context.insert)
        [oldAccount, newAccount].forEach(context.insert)
        let rows = [
            Self.row("קפה", 15, at: Self.at(1, 9), category: oldCategory, account: oldAccount, in: context),
            Self.row("קפה", 16, at: Self.at(2, 9), category: newCategory, account: newAccount, in: context),
        ]
        let match = try #require(EntrySuggester.match(title: "קפה", kind: .expense, in: Self.precedents(rows)))
        #expect(match.categoryID == newCategory.persistentModelID)
        #expect(match.accountID == newAccount.persistentModelID)
        #expect(match.count == 2)
    }

    @Test func aNewestRowWithoutACategoryFallsBackToAnOlderOne() throws {
        let context = try Self.makeContext()
        let category = Category(name: "אוכל בחוץ", kind: .expense)
        context.insert(category)
        let rows = [
            Self.row("קפה", 15, at: Self.at(1, 9), category: category, in: context),
            Self.row("קפה", 15, at: Self.at(2, 9), in: context),
        ]
        let match = EntrySuggester.match(title: "קפה", kind: .expense, in: Self.precedents(rows))
        #expect(match?.categoryID == category.persistentModelID)
    }

    @Test func incomeAndExpenseWithOneTitleAreKeptApart() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("החזר", 100, at: Self.at(1, 9), kind: .income, in: context),
            Self.row("החזר", 30, at: Self.at(2, 9), kind: .expense, in: context),
        ]
        let match = EntrySuggester.match(title: "החזר", kind: .income, in: Self.precedents(rows))
        #expect(match?.usualAmount == 100)
        #expect(match?.kind == .income)
    }

    // MARK: - The usual amount

    @Test func theMostCommonRecentAmountBeatsTheLatest() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("קפה", 18, at: Self.at(1, 9), in: context),
            Self.row("קפה", 18, at: Self.at(2, 9), in: context),
            Self.row("קפה", 24, at: Self.at(3, 9), in: context),
        ]
        let match = EntrySuggester.match(title: "קפה", kind: .expense, in: Self.precedents(rows))
        #expect(match?.usualAmount == 18)
    }

    @Test func withNoRepeatTheLatestAmountIsUsed() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("דלק", 250, at: Self.at(1, 9), in: context),
            Self.row("דלק", 310, at: Self.at(4, 9), in: context),
        ]
        let match = EntrySuggester.match(title: "דלק", kind: .expense, in: Self.precedents(rows))
        #expect(match?.usualAmount == 310)
    }

    @Test func onlyTheNewestFiveAmountsCount() throws {
        let context = try Self.makeContext()
        // 12 three times long ago, then five different amounts since.
        var rows = (1...3).map { Self.row("קפה", 12, at: Self.at($0, 9), in: context) }
        rows += [20, 21, 22, 23, 24].enumerated().map { index, amount in
            Self.row("קפה", Decimal(amount), at: Self.at(10 + index, 9), in: context)
        }
        let match = EntrySuggester.match(title: "קפה", kind: .expense, in: Self.precedents(rows))
        #expect(match?.usualAmount == 24)
    }

    @Test func anAmountInAnotherCurrencyIsADifferentAmount() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("Netflix", 10, at: Self.at(1, 9), currency: "USD", in: context),
            Self.row("Netflix", 10, at: Self.at(2, 9), currency: "USD", in: context),
            Self.row("Netflix", 10, at: Self.at(3, 9), currency: "ILS", in: context),
        ]
        let match = EntrySuggester.match(title: "netflix", kind: .expense, in: Self.precedents(rows))
        #expect(match?.usualAmount == 10)
        #expect(match?.currencyCode == "USD")
    }

    // MARK: - Rows that make poor examples

    @Test func transfersCorrectionsDeletedAndBudgetRowsAreLeftOut() throws {
        let context = try Self.makeContext()
        let account = Account(name: "עו״ש", type: .current)
        context.insert(account)
        let transfer = Self.row("קפה", 1, at: Self.at(1, 9), in: context)
        transfer.destinationAmount = 1
        let deleted = Self.row("קפה", 2, at: Self.at(2, 9), in: context)
        deleted.deletedAt = Self.at(2, 10)
        let fromBudget = Self.row("קפה", 3, at: Self.at(3, 9), in: context)
        fromBudget.budgetOccurrenceDate = Self.at(3, 0)
        let correction = Self.row(Transaction.manualBalanceEditTitle, 4, at: Self.at(4, 9), in: context)

        #expect(Self.precedents([transfer, deleted, fromBudget, correction]).isEmpty)
    }

    // MARK: - A title never logged

    @Test func anUnseenShopGetsTheMerchantHintCategory() {
        #expect(EntrySuggester.guessedCategoryName(forTitle: "שופרסל דיל", kind: .expense) == "כלכלת בית")
        #expect(EntrySuggester.guessedCategoryName(forTitle: "שופרסל דיל", kind: .income) == nil)
        #expect(EntrySuggester.guessedCategoryName(forTitle: "משהו אחר", kind: .expense) == nil)
    }

    // MARK: - Autocomplete

    @Test func completionsRankFrequentAndRecentTitlesFirst() throws {
        let context = try Self.makeContext()
        let now = Self.at(31, 12)
        var rows = (1...4).map { Self.row("קפה הפוך", 14, at: Self.at($0 + 20, 9), in: context) }
        rows.append(Self.row("קפה שחור", 10, at: Self.at(30, 9), in: context))
        rows.append(Self.row("בוקר קפה", 60, at: Self.at(29, 13), in: context))
        rows.append(Self.row("סופר", 200, at: Self.at(30, 18), in: context))

        let titles = EntrySuggester.completions(prefix: "קפ", kind: .expense, in: Self.precedents(rows), now: now)
            .map { $0.title }
        // A word inside a title counts too ("בוקר קפה"); "סופר" doesn't match.
        #expect(titles.first == "קפה הפוך")
        #expect(Set(titles) == ["קפה הפוך", "קפה שחור", "בוקר קפה"])
    }

    @Test func aTitleTypedInFullIsNotOfferedBack() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("קפה", 14, at: Self.at(1, 9), in: context),
            Self.row("קפה הפוך", 14, at: Self.at(2, 9), in: context),
        ]
        let titles = EntrySuggester.completions(prefix: "קפה", kind: .expense, in: Self.precedents(rows), now: Self.at(3, 9))
            .map { $0.title }
        #expect(titles == ["קפה הפוך"])
    }

    @Test func oneLetterOffersNothing() throws {
        let context = try Self.makeContext()
        let rows = [Self.row("קפה", 14, at: Self.at(1, 9), in: context)]
        #expect(EntrySuggester.completions(prefix: "ק", kind: .expense, in: Self.precedents(rows)).isEmpty)
    }

    // MARK: - Likely now

    /// Coffee around 9:00 on three working days, asked on a working day.
    @Test func aHabitAroundThisTimeIsOffered() throws {
        let context = try Self.makeContext()
        // Mon 4th, Tue 12th, Wed 20th (all Sun–Thu); asked Sunday 31st, 9:30.
        let rows = [
            Self.row("קפה", 14, at: Self.at(4, 9), in: context),
            Self.row("קפה", 14, at: Self.at(12, 8, 45), in: context),
            Self.row("קפה", 16, at: Self.at(20, 10, 15), in: context),
        ]
        let offered = EntrySuggester.likelyNow(at: Self.at(31, 9, 30), in: Self.precedents(rows))
        #expect(offered.map { $0.title } == ["קפה"])
        #expect(offered.first?.usualAmount == 14)
    }

    @Test func twoDaysAreNotAHabit() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("קפה", 14, at: Self.at(4, 9), in: context),
            Self.row("קפה", 14, at: Self.at(4, 9, 30), in: context),
            Self.row("קפה", 14, at: Self.at(12, 9), in: context),
        ]
        #expect(EntrySuggester.likelyNow(at: Self.at(31, 9), in: Self.precedents(rows)).isEmpty)
    }

    @Test func rowsFarFromThisTimeOfDayDontCount() throws {
        let context = try Self.makeContext()
        let rows = [
            Self.row("קפה", 14, at: Self.at(4, 9), in: context),
            Self.row("קפה", 14, at: Self.at(12, 9), in: context),
            Self.row("קפה", 14, at: Self.at(20, 13), in: context),
        ]
        #expect(EntrySuggester.likelyNow(at: Self.at(31, 9), in: Self.precedents(rows)).isEmpty)
    }

    @Test func rowsWithoutATimeOfDayDontCount() throws {
        let context = try Self.makeContext()
        let rows = [4, 12, 20].map { Self.row("קפה", 14, at: Self.at($0, 9), hasTime: false, in: context) }
        #expect(EntrySuggester.likelyNow(at: Self.at(31, 9), in: Self.precedents(rows)).isEmpty)
    }

    @Test func somethingAlreadyLoggedTodayIsntOfferedAgain() throws {
        let context = try Self.makeContext()
        let rows = [4, 12, 20, 31].map { Self.row("קפה", 14, at: Self.at($0, 8), in: context) }
        #expect(EntrySuggester.likelyNow(at: Self.at(31, 9), in: Self.precedents(rows)).isEmpty)
    }

    @Test func aWeekendHabitNeedsTheSameWeekday() throws {
        let context = try Self.makeContext()
        // Saturdays 9th, 16th, 23rd at 10:00.
        let rows = [9, 16, 23].map { Self.row("מאפייה", 40, at: Self.at($0, 10), in: context) }
        let precedents = Self.precedents(rows)
        #expect(EntrySuggester.likelyNow(at: Self.at(30, 10), in: precedents).map { $0.title } == ["מאפייה"]) // Saturday
        #expect(EntrySuggester.likelyNow(at: Self.at(29, 10), in: precedents).isEmpty) // Friday
        #expect(EntrySuggester.likelyNow(at: Self.at(31, 10), in: precedents).isEmpty) // Sunday
    }

    @Test func onlyTheLastEightWeeksCount() throws {
        let context = try Self.makeContext()
        // Three working-day mornings in January, asked in mid-April.
        let rows = [4, 12, 20].map { Self.row("קפה", 14, at: Self.at($0, 9), in: context) }
        #expect(EntrySuggester.likelyNow(at: Self.at(18, 9, month: 4), in: Self.precedents(rows)).isEmpty)
    }
}
