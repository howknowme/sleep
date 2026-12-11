import Testing
@testable import Nocturne

@Suite("Fart counter")
struct FartStatsTests {
    @Test("No farts reads as impeccable")
    func none() {
        #expect(FartStats(tonight: 0, earlier: [3, 4]).verdict == .zero)
    }

    @Test("First counted night has nothing to compare with")
    func firstNight() {
        #expect(FartStats(tonight: 2, earlier: []).verdict == .firstNight)
    }

    @Test("Beating every earlier night is a record")
    func record() {
        let stats = FartStats(tonight: 6, earlier: [1, 5, 2])
        #expect(stats.verdict == .newRecord)
        #expect(stats.record == 5)
    }

    @Test("Compared with the average")
    func comparedWithAverage() {
        #expect(FartStats(tonight: 4, earlier: [2, 2, 5]).verdict == .more)
        #expect(FartStats(tonight: 3, earlier: [3, 3, 3]).verdict == .usual)
        #expect(FartStats(tonight: 1, earlier: [3, 4, 5]).verdict == .fewer)
    }
}
