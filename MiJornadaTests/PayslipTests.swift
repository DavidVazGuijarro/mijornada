import XCTest
@testable import MiJornada

final class PayslipTests: XCTestCase {
    private let sample = """
    NÓMINA  PERIODO: 01/12/2026 al 31/12/2026
    Salario base 1.500,00
    Plus nocturnidad 140,00 horas 1,80 252,00
    TOTAL DEVENGADO 1.752,00
    Contingencias comunes 1.752,00 4,70 % 82,34
    Desempleo 1.752,00 1,55 % 27,16
    Formación profesional 1.752,00 0,10 % 1,75
    MEI 1.752,00 0,15 % 2,63
    IRPF 1.752,00 12,00 % 210,24
    TOTAL A DEDUCIR 324,12
    LÍQUIDO A PERCIBIR 1.427,88
    """

    func testParsesMainFigures() {
        let draft = PayslipParser.parse(sample)
        XCTAssertEqual(draft.year, 2026)
        XCTAssertEqual(draft.month, 12)
        XCTAssertEqual(draft.gross, 1_752.00, accuracy: 0.001)
        XCTAssertEqual(draft.totalDeductions, 324.12, accuracy: 0.001)
        XCTAssertEqual(draft.net, 1_427.88, accuracy: 0.001)
        XCTAssertEqual(draft.baseCC, 1_752.00, accuracy: 0.001)
        XCTAssertEqual(draft.ssCC, 82.34, accuracy: 0.001)
        XCTAssertEqual(draft.pctCC, 4.70, accuracy: 0.001)
        XCTAssertEqual(draft.ssMEI, 2.63, accuracy: 0.001)
        XCTAssertEqual(draft.irpfPercent, 12.0, accuracy: 0.001)
        XCTAssertEqual(draft.nightQty, 140, accuracy: 0.001)
        XCTAssertEqual(draft.nightAmount, 252, accuracy: 0.001)
    }

    func testAccountsAddUp() {
        let draft = PayslipParser.parse(sample)
        let findings = PayslipChecks.run(draft, temporaryContract: false, app: AppMonthFigures())
        XCTAssertFalse(findings.contains { $0.level == .warning })
    }

    func testDetectsWrongUnemploymentRateForTemporaryContract() {
        var draft = PayslipParser.parse(sample)
        draft.pctUnemployment = 1.55
        let findings = PayslipChecks.run(draft, temporaryContract: true, app: AppMonthFigures())
        XCTAssertTrue(findings.contains { $0.level == .warning })
    }

    func testDetectsBrokenNetPay() {
        var draft = PayslipParser.parse(sample)
        draft.net = 1_500
        let findings = PayslipChecks.run(draft, temporaryContract: false, app: AppMonthFigures())
        XCTAssertTrue(findings.contains { $0.level == .warning })
    }

    func testNightHoursWithoutPremiumWarns() {
        var draft = PayslipParser.parse(sample)
        draft.nightAmount = 0
        draft.nightQty = 0
        let app = AppMonthFigures(nightHours: 140, nightsWorked: 20, overtimeHours: 0, workedHours: 160)
        let findings = PayslipChecks.run(draft, temporaryContract: false, app: app)
        XCTAssertTrue(findings.contains { $0.level == .warning })
    }

    func testSpanishNumberParsing() {
        let draft = PayslipParser.parse("TOTAL DEVENGADO 12.345,67\nLÍQUIDO A PERCIBIR 9.876,54")
        XCTAssertEqual(draft.gross, 12_345.67, accuracy: 0.001)
        XCTAssertEqual(draft.net, 9_876.54, accuracy: 0.001)
    }
}
