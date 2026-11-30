import AppKit
import SwiftUI
import UsageCore

enum Service: String, CaseIterable {
    case codex = "Codex"
    case claude = "Claude Code"
}

final class Dashboard: ObservableObject {
    @Published private(set) var codex = (try? LocalData.read(ProviderState.self, from: LocalData.codexReading)) ?? ProviderState()
    @Published private(set) var claude = (try? LocalData.read(ProviderState.self, from: LocalData.claudeReading)) ?? ProviderState()
    @Published private(set) var now = Date()
    @Published private(set) var refreshing = false
    @Published private(set) var refreshingClaude = false
    @Published private(set) var codexStatus: String?
    @Published private(set) var claudeStatus: String?
    @Published private(set) var codexEmail: String?
    @Published private(set) var claudeEmail: String?
    @Published private(set) var claudeConfigured = (try? ClaudeStatusLine.configuration()) == .active

    var iconsChanged: (() -> Void)?
    private var refreshTimer: Timer?
    private var displayTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func start() {
        refreshCodex()
        refreshClaude()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshCodex()
            self?.refreshClaude()
        }
        refreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.tick()
            self?.refreshCodex()
            self?.refreshClaude()
        }
    }

    deinit {
        refreshTimer?.invalidate()
        displayTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    func tick() {
        now = Date()
        if let state = try? LocalData.read(ProviderState.self, from: LocalData.claudeReading), state != claude {
            claude = state
            if state.reading?.weekly != nil { claudeStatus = nil }
        }
        iconsChanged?()
    }

    func refreshCodex() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try CodexClient.read() }
            DispatchQueue.main.async { [weak self = self] in
                guard let self else { return }
                self.refreshing = false
                self.codexEmail = try? result.get().email
                switch result.flatMap({ $0.reading }) {
                case .success(let reading):
                    self.codex.accept(reading, calendar: .current)
                    do {
                        try LocalData.write(self.codex, to: LocalData.codexReading)
                        self.codexStatus = reading.weekly == nil && reading.short == nil
                            ? "A conta não informou cotas disponíveis." : nil
                    } catch {
                        self.codexStatus = "A última leitura não pôde ser salva neste Mac."
                    }
                case .failure(CodexClient.Failure.missingExecutable):
                    self.codexStatus = "Executável do Codex não encontrado."
                case .failure:
                    self.codexStatus = "Falha ao atualizar. Confira a conexão e o login no Codex."
                }
                self.tick()
            }
        }
    }

    func refreshClaude() {
        guard !refreshingClaude else { return }
        refreshingClaude = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let email = try? ClaudeClient.accountEmail()
            let result = Result { try ClaudeClient.refresh() }
            DispatchQueue.main.async { [weak self = self] in
                guard let self else { return }
                self.refreshingClaude = false
                self.claudeEmail = email
                switch result {
                case .success(let state):
                    self.claude = state
                    self.claudeStatus = nil
                case .failure(ClaudeClient.Failure.missingExecutable):
                    if self.reading(for: .claude)?.weekly == nil {
                        self.claudeStatus = "Instale o Claude Code para terminal para consultar a cota."
                    }
                case .failure(ClaudeClient.Failure.unsupportedVersion):
                    if self.reading(for: .claude)?.weekly == nil {
                        self.claudeStatus = "Atualize o Claude Code para a versão 2.1.326 ou posterior."
                    }
                case .failure:
                    self.claudeStatus = "A consulta /usage não retornou cotas. Confira o login no Claude Code."
                }
                self.tick()
            }
        }
    }

    func configureClaude() {
        do {
            switch try ClaudeStatusLine.configure() {
            case .active:
                claudeConfigured = true
                claudeStatus = nil
            case .existing:
                claudeStatus = "Já existe uma linha de status ou o app mudou de pasta. O comando de integração pode ser copiado para uso na sua configuração."
            case .absent:
                break
            }
        } catch {
            claudeStatus = "Não foi possível editar ~/.claude/settings.json. O comando de integração pode ser copiado."
        }
    }

    func copyClaudeCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ClaudeStatusLine.command, forType: .string)
        claudeStatus = "Comando copiado."
    }

    func reading(for service: Service) -> Reading? {
        let state = service == .codex ? codex : claude
        return state.reading?.droppingExpired(at: now)
    }

    func email(for service: Service) -> String? {
        service == .codex ? codexEmail : claudeEmail
    }

    func budget(for service: Service) -> DailyBudget? {
        let state = service == .codex ? codex : claude
        guard let quota = reading(for: service)?.weekly, let budget = state.budget,
              budget.applies(to: quota, now: now, calendar: .current) else { return nil }
        return budget
    }
}

final class UsageBarApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let dashboard = Dashboard()
    private var items: [Service: NSStatusItem] = [:]
    private var popovers: [Service: NSPopover] = [:]
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        for service in Service.allCases.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: RingIcon.diameter + 2)
            guard let button = item.button else { continue }
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.target = self
            button.action = service == .codex ? #selector(showCodex) : #selector(showClaude)
            items[service] = item

            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = false
            popover.delegate = self
            popover.contentViewController = NSHostingController(rootView: UsagePanel(service: service, dashboard: dashboard))
            popovers[service] = popover
        }
        dashboard.iconsChanged = { [weak self] in self?.refreshIcons() }
        refreshIcons()
        dashboard.start()
    }

    @objc private func showCodex() { toggle(.codex) }
    @objc private func showClaude() { toggle(.claude) }

    func applicationWillTerminate(_ notification: Notification) {
        stopMonitoringClicks()
    }

    func popoverDidClose(_ notification: Notification) {
        if !popovers.values.contains(where: \.isShown) { stopMonitoringClicks() }
    }

    private func toggle(_ service: Service) {
        guard let button = items[service]?.button, let popover = popovers[service] else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            for (other, window) in popovers where other != service { window.performClose(nil) }
            dashboard.tick()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if popover.isShown { startMonitoringClicks() }
        }
    }

    private func startMonitoringClicks() {
        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if localClickMonitor == nil {
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDown) { [weak self] event in
                let window = event.window
                // Finish dispatching the mouse event before closing its neighbouring popover.
                DispatchQueue.main.async { [weak self = self] in self?.closePanels(outside: window) }
                return event
            }
        }
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown) { [weak self] _ in
                self?.closePanels(outside: nil)
            }
        }
    }

    private func closePanels(outside window: NSWindow?) {
        if let window, items.values.contains(where: { $0.button?.window === window }) { return }
        for popover in popovers.values where popover.isShown {
            if let window, popover.contentViewController?.view.window === window { continue }
            popover.close()
        }
    }

    private func stopMonitoringClicks() {
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        localClickMonitor = nil
        globalClickMonitor = nil
    }

    private func refreshIcons() {
        for (service, item) in items {
            guard let button = item.button else { continue }
            let reading = dashboard.reading(for: service)
            let quota = reading?.weekly
            let weekly = quota.map { $0.remaining / 100 }
            let idealWeekly = quota?.idealRemainingFraction(at: dashboard.now, windowMinutes: Quota.weeklyWindowMinutes)
            let inner: Double?
            let idealInner: Double?
            let innerWindow: String
            if service == .codex {
                let fiveHours = 5 * 60
                let short = reading?.shortMinutes == fiveHours ? reading?.short : nil
                inner = short.map { $0.remaining / 100 }
                idealInner = short?.idealRemainingFraction(at: dashboard.now, windowMinutes: fiveHours)
                innerWindow = "da janela de 5 horas"
            } else {
                let budget = dashboard.budget(for: service)
                inner = quota.flatMap { budget?.fraction(using: $0) }
                idealInner = budget?.idealRemainingFraction(at: dashboard.now, calendar: .current)
                innerWindow = "do orçamento diário"
            }
            let label = [service.rawValue,
                         weekly.map { "\(Format.percent($0 * 100)) da semana disponível" } ?? "cota semanal indisponível",
                         idealWeekly.map { "\(Format.percent($0 * 100)) de saldo semanal ideal" },
                         inner.map { "\(Format.percent($0 * 100)) de saldo \(innerWindow)" } ?? "saldo \(innerWindow) indisponível",
                         idealInner.map { "\(Format.percent($0 * 100)) de saldo ideal \(innerWindow)" }]
                .compactMap { $0 }
                .joined(separator: ", ")
            button.image = RingIcon.make(service: service, weekly: weekly, inner: inner,
                                         idealWeekly: idealWeekly, idealInner: idealInner)
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
    }
}

enum Format {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "pt_BR")))
    }

    static func percent(_ value: Double) -> String { number(value) + "%" }
    static func points(_ value: Double) -> String { number(value) + " p.p." }
    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "pt_BR")))
    }

    static func shortTitle(_ minutes: Int?) -> String {
        guard let minutes else { return "Janela curta" }
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "Janela de \(minutes) min" }
        return remainder == 0 ? "Janela de \(hours) h" : "Janela de \(hours) h \(remainder) min"
    }
}
