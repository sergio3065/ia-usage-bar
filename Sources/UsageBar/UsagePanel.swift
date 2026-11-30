import AppKit
import SwiftUI
import UsageCore

struct UsagePanel: View {
    let service: Service
    @ObservedObject var dashboard: Dashboard

    var body: some View {
        let reading = dashboard.reading(for: service)
        let weekly = reading?.weekly
        let budget = dashboard.budget(for: service)

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(nsImage: ServiceLogo.image(for: service, size: 15))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.rawValue)
                        .font(.title3.bold())
                    if let email = dashboard.email(for: service), !email.isEmpty {
                        Text(verbatim: email)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                Spacer()
                Button {
                    if service == .codex { dashboard.refreshCodex() } else { dashboard.refreshClaude() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Atualizar cotas")
                .accessibilityLabel("Atualizar")
                .disabled(service == .codex ? dashboard.refreshing : dashboard.refreshingClaude)
            }

            quotaRow(title: "Cota semanal", quota: weekly, windowMinutes: Quota.weeklyWindowMinutes,
                     unavailable: weeklyUnavailable(reading))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Orçamento de hoje").fontWeight(.medium)
                    Spacer()
                    if let weekly, let budget {
                        Text(Format.points(budget.remaining(using: weekly)) + " restantes")
                            .fontWeight(.semibold).monospacedDigit()
                    } else {
                        Text("—").foregroundStyle(.secondary)
                    }
                }
                if let weekly, let budget {
                    UsageTrack(fraction: budget.fraction(using: weekly),
                               idealFraction: budget.idealRemainingFraction(at: dashboard.now, calendar: .current))
                    Text("\(Format.points(budget.spent(using: weekly))) usados de \(Format.points(budget.allowance)) da cota semanal")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Estimativa a partir da primeira leitura do dia.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let short = reading?.short {
                quotaRow(title: Format.shortTitle(reading?.shortMinutes), quota: short,
                         windowMinutes: reading?.shortMinutes, unavailable: "")
            }

            Divider()
            if let at = reading?.time {
                Text("Última leitura em \(Format.date(at))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if service == .codex, let status = dashboard.codexStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            if service == .claude {
                claudeSetup
            }
            HStack {
                Spacer()
                Button("Sair") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 314)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var claudeSetup: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let status = dashboard.claudeStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            } else if dashboard.reading(for: .claude) == nil {
                Text(dashboard.claudeConfigured
                     ? "Aguardando uma resposta em uma sessão compatível do Claude Code."
                     : "Use uma versão atualizada do Claude Code no terminal e conecte a linha de status.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !dashboard.claudeConfigured {
                HStack {
                    Button("Configurar Claude Code") { dashboard.configureClaude() }
                    Button("Copiar comando") { dashboard.copyClaudeCommand() }
                }
            }
        }
    }

    private func weeklyUnavailable(_ reading: Reading?) -> String {
        if let reading, reading.time < dashboard.now, reading.weekly == nil {
            return "Aguardando uma leitura da janela semanal."
        }
        return "Cota semanal indisponível."
    }

    private func quotaRow(title: String, quota: Quota?, windowMinutes: Int?, unavailable: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                if let quota {
                    Text(Format.percent(quota.remaining) + " restantes")
                        .fontWeight(.semibold).monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            if let quota {
                let ideal = windowMinutes.flatMap {
                    quota.idealRemainingFraction(at: dashboard.now, windowMinutes: $0)
                }
                UsageTrack(fraction: quota.remaining / 100, idealFraction: ideal)
                Text("\(Format.percent(quota.used)) usados · Renova em \(Format.date(quota.reset))")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(unavailable).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct UsageTrack: View {
    let fraction: Double
    var idealFraction: Double?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.20))
                Capsule().fill(fraction > 0.2 ? Color.green : Color.orange)
                    .frame(width: geometry.size.width * fraction)
                if let idealFraction {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 2.5, height: 10)
                        .padding(1)
                        .background(.black.opacity(0.4), in: Capsule())
                        .position(x: geometry.size.width * idealFraction, y: geometry.size.height / 2)
                }
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityHidden(idealFraction == nil)
        .accessibilityLabel(idealFraction.map { "Saldo ideal \(Format.percent($0 * 100))" } ?? "")
        .help(idealFraction.map { "Saldo ideal: \(Format.percent($0 * 100))" } ?? "")
    }
}
