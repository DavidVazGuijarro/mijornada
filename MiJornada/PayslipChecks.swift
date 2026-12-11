import Foundation

extension Fmt {
    static func euro(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR").locale(AppLocale.current))
    }

    static func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(AppLocale.current)) + " %"
    }
}

/// Tipos de cotización del trabajador (Seguridad Social).
struct SocialSecurityRates {
    let year: Int
    let commonContingencies = 4.70
    let unemploymentIndefinite = 1.55
    let unemploymentTemporary = 1.60
    let training = 0.10
    let mei: Double
    /// Base máxima mensual de cotización, si se conoce.
    let maxBase: Double?

    /// Tipos oficiales para 2025 y 2026. Para otros años no hay tabla.
    static func forYear(_ year: Int) -> SocialSecurityRates? {
        switch year {
        case 2026: return SocialSecurityRates(year: 2026, mei: 0.15, maxBase: 5101.20)
        case 2025: return SocialSecurityRates(year: 2025, mei: 0.13, maxBase: nil)
        default: return nil
        }
    }
}

struct PayslipFinding: Identifiable {
    enum Level { case ok, warning, info }

    let id = UUID()
    let level: Level
    let message: String
}

/// Cifras de la app para el mismo mes que la nómina.
struct AppMonthFigures {
    var nightHours = 0.0
    var nightsWorked = 0
    var overtimeHours = 0.0
    var workedHours = 0.0
    var hasData: Bool { workedHours > 0 }
}

enum PayslipChecks {
    static func run(_ slip: PayslipDraft, temporaryContract: Bool, app: AppMonthFigures) -> [PayslipFinding] {
        var findings: [PayslipFinding] = []

        // 1. Las cuentas cuadran
        if slip.gross > 0, slip.net > 0, slip.totalDeductions > 0 {
            let expected = slip.gross - slip.totalDeductions
            if abs(expected - slip.net) <= 0.02 {
                findings.append(.init(level: .ok, message: LF("Las cuentas cuadran: %@ − %@ = %@.", Fmt.euro(slip.gross), Fmt.euro(slip.totalDeductions), Fmt.euro(slip.net))))
            } else {
                findings.append(.init(level: .warning, message: LF("Las cuentas no cuadran: %@ − %@ da %@, pero el líquido es %@. Puede haber otros conceptos (anticipos, embargos) o un error de lectura.", Fmt.euro(slip.gross), Fmt.euro(slip.totalDeductions), Fmt.euro(expected), Fmt.euro(slip.net))))
            }
        }

        // 2. Cotizaciones a la Seguridad Social
        if let rates = SocialSecurityRates.forYear(slip.year) {
            findings += socialSecurity(slip, rates: rates, temporary: temporaryContract)
        } else if slip.year > 0 {
            findings.append(.init(level: .info, message: LF("No tengo la tabla de cotización de %lld, así que no compruebo los porcentajes.", slip.year)))
        }

        // 3. IRPF
        if slip.irpfPercent > 0, slip.irpf > 0, slip.gross > 0 {
            let expected = slip.gross * slip.irpfPercent / 100
            if abs(expected - slip.irpf) > max(1.5, slip.irpf * 0.02) {
                findings.append(.init(level: .info, message: LF("El IRPF del %@ sobre %@ sería %@, y la nómina descuenta %@. Puede deberse a que parte del devengo no tributa o a una base distinta.", Fmt.percent(slip.irpfPercent), Fmt.euro(slip.gross), Fmt.euro(expected), Fmt.euro(slip.irpf))))
            } else {
                findings.append(.init(level: .ok, message: LF("El IRPF (%@) es coherente con el total devengado.", Fmt.percent(slip.irpfPercent))))
            }
        }

        // 4. Comparación con las horas registradas en la app
        findings += compare(slip, app: app)

        if findings.isEmpty {
            findings.append(.init(level: .info, message: L("No he podido comprobar nada: faltan cifras. Revisa los datos leídos.")))
        }
        return findings
    }

    private static func socialSecurity(_ slip: PayslipDraft, rates: SocialSecurityRates, temporary: Bool) -> [PayslipFinding] {
        var findings: [PayslipFinding] = []
        let unemployment = temporary ? rates.unemploymentTemporary : rates.unemploymentIndefinite
        let otherUnemployment = temporary ? rates.unemploymentIndefinite : rates.unemploymentTemporary

        struct Item {
            let name: String
            let rate: Double
            let readRate: Double
            let amount: Double
            let alternative: Double?
        }
        let items = [
            Item(name: L("Contingencias comunes"), rate: rates.commonContingencies, readRate: slip.pctCC, amount: slip.ssCC, alternative: nil),
            Item(name: L("Desempleo"), rate: unemployment, readRate: slip.pctUnemployment, amount: slip.ssUnemployment, alternative: otherUnemployment),
            Item(name: L("Formación profesional"), rate: rates.training, readRate: slip.pctTraining, amount: slip.ssTraining, alternative: nil),
            Item(name: "MEI", rate: rates.mei, readRate: slip.pctMEI, amount: slip.ssMEI, alternative: nil)
        ]

        for item in items where item.amount > 0 {
            if item.readRate > 0, abs(item.readRate - item.rate) > 0.005 {
                if let alternative = item.alternative, abs(item.readRate - alternative) <= 0.005 {
                    findings.append(.init(level: .warning, message: LF("%@: la nómina aplica %@, que corresponde al otro tipo de contrato. Con tu contrato (%@) sería %@.", item.name, Fmt.percent(item.readRate), temporary ? L("temporal") : L("indefinido"), Fmt.percent(item.rate))))
                } else {
                    findings.append(.init(level: .warning, message: LF("%@: la nómina aplica %@ y el tipo del trabajador en %lld es %@.", item.name, Fmt.percent(item.readRate), rates.year, Fmt.percent(item.rate))))
                }
                continue
            }
            if slip.baseCC > 0 {
                let expected = slip.baseCC * item.rate / 100
                if abs(expected - item.amount) > 0.05 {
                    findings.append(.init(level: .warning, message: LF("%@: el %@ de %@ sería %@ y la nómina descuenta %@.", item.name, Fmt.percent(item.rate), Fmt.euro(slip.baseCC), Fmt.euro(expected), Fmt.euro(item.amount))))
                } else {
                    findings.append(.init(level: .ok, message: LF("%@ correcto: %@ (%@ de %@).", item.name, Fmt.euro(item.amount), Fmt.percent(item.rate), Fmt.euro(slip.baseCC))))
                }
            }
        }

        if let maxBase = rates.maxBase, slip.baseCC > maxBase + 0.01 {
            findings.append(.init(level: .warning, message: LF("La base de cotización (%@) supera la base máxima de %lld (%@ al mes).", Fmt.euro(slip.baseCC), rates.year, Fmt.euro(maxBase))))
        }

        let detailed = slip.ssCC + slip.ssUnemployment + slip.ssTraining + slip.ssMEI + slip.irpf
        if slip.totalDeductions > 0, detailed > slip.totalDeductions + 0.05 {
            findings.append(.init(level: .warning, message: LF("Las deducciones detalladas suman %@, más que el total a deducir (%@). Revisa los datos leídos.", Fmt.euro(detailed), Fmt.euro(slip.totalDeductions))))
        }
        return findings
    }

    private static func compare(_ slip: PayslipDraft, app: AppMonthFigures) -> [PayslipFinding] {
        guard app.hasData else {
            return [.init(level: .info, message: L("No hay fichajes de ese mes en la app, así que no se pueden comparar las horas."))]
        }
        var findings: [PayslipFinding] = []

        if app.nightHours > 0.01 {
            if slip.nightAmount > 0 {
                let matchesHours = abs(slip.nightQty - app.nightHours) <= 0.5
                let matchesNights = abs(slip.nightQty - Double(app.nightsWorked)) <= 0.5
                if slip.nightQty == 0 || matchesHours || matchesNights {
                    findings.append(.init(level: .ok, message: LF("Nocturnidad: la nómina la paga (%@) y tú registraste %@ nocturnas.", Fmt.euro(slip.nightAmount), Fmt.hm(app.nightHours * 3600))))
                } else {
                    findings.append(.init(level: .warning, message: LF("Nocturnidad: la nómina indica %@ y tus fichajes dan %@ nocturnas (%lld noches). Revisa si la unidad es horas o noches.", slip.nightQty.formatted(), Fmt.hm(app.nightHours * 3600), app.nightsWorked)))
                }
            } else {
                findings.append(.init(level: .warning, message: LF("Registraste %@ nocturnas y no veo ningún plus de nocturnidad en la nómina. Puede ir incluido en otro concepto o en tu convenio; consúltalo.", Fmt.hm(app.nightHours * 3600))))
            }
        }

        if app.overtimeHours > 0.25 {
            if slip.overtimeAmount > 0 {
                findings.append(.init(level: .ok, message: LF("Horas extra: la nómina paga %@ y tus fichajes muestran %@ de exceso diario.", Fmt.euro(slip.overtimeAmount), Fmt.hm(app.overtimeHours * 3600))))
            } else {
                findings.append(.init(level: .info, message: LF("Tus fichajes muestran %@ de exceso sobre tu jornada y la nómina no recoge horas extra. Pueden compensarse con descanso; consúltalo.", Fmt.hm(app.overtimeHours * 3600))))
            }
        } else if slip.overtimeAmount > 0 {
            findings.append(.init(level: .info, message: L("La nómina paga horas extra pero tus fichajes de ese mes no muestran exceso sobre tu jornada.")))
        }
        return findings
    }
}
