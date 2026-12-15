import XCTest
@testable import HarmoniQ

final class CountsTests: XCTestCase {

    private let bell: Counts = ["00": 512, "11": 512]

    func testTotalsAndProbabilities() {
        XCTAssertEqual(bell.total, 1024)
        XCTAssertEqual(bell.probability(of: "00"), 0.5, accuracy: 1e-9)
        XCTAssertEqual(bell.probability(of: "01"), 0, accuracy: 1e-9)
        XCTAssertEqual(bell.width, 2)
    }

    func testMostLikelyAndRanking() {
        let counts: Counts = ["00": 10, "11": 90]
        XCTAssertEqual(counts.mostLikely, "11")
        let ranked = counts.ranked
        XCTAssertEqual(ranked.first?.outcome, "11")
        XCTAssertEqual(ranked.first?.probability ?? 0, 0.9, accuracy: 1e-9)
    }

    func testBitAccess() {
        XCTAssertEqual(bell.bit(0, of: "01"), 0)
        XCTAssertEqual(bell.bit(1, of: "01"), 1)
        XCTAssertNil(bell.bit(5, of: "01"))
    }

    func testMarginal() {
        let counts: Counts = ["000": 50, "011": 30, "101": 20]
        let marginal = counts.marginal(keeping: [0])
        XCTAssertEqual(marginal.values["0"], 80)
        XCTAssertEqual(marginal.values["1"], 20)
    }

    func testExpectationZ() {
        // Todo en |0> para el primer bit salvo 20 de 100.
        let counts: Counts = ["00": 80, "10": 20]
        XCTAssertEqual(counts.expectationZ(bit: 0), 0.6, accuracy: 1e-9)
        XCTAssertEqual(counts.expectationZ(bit: 1), 1.0, accuracy: 1e-9)
    }

    func testParity() {
        // 00 y 11 tienen paridad par, por eso +1.
        XCTAssertEqual(bell.parity, 1.0, accuracy: 1e-9)
        let odd: Counts = ["01": 100]
        XCTAssertEqual(odd.parity, -1.0, accuracy: 1e-9)
    }

    func testEntropy() {
        // Dos resultados equiprobables equivalen a 1 bit de entropía.
        XCTAssertEqual(bell.entropy, 1.0, accuracy: 1e-9)
        let certain: Counts = ["00": 1000]
        XCTAssertEqual(certain.entropy, 0, accuracy: 1e-9)
    }

    func testHistogramIncludesOutcomes() {
        let text = bell.histogram(width: 10)
        XCTAssertTrue(text.contains("00"))
        XCTAssertTrue(text.contains("50.0%"))
    }

    func testEmptyCountsAreSafe() {
        let empty = Counts([:])
        XCTAssertEqual(empty.total, 0)
        XCTAssertTrue(empty.probabilities.isEmpty)
        XCTAssertNil(empty.mostLikely)
        XCTAssertEqual(empty.entropy, 0)
        XCTAssertEqual(empty.parity, 0)
    }
}
