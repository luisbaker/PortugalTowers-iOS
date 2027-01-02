import CoreLocation
import Foundation
import Observation
import os

/// Estado e fluxo do teste de velocidade — o `SpeedtestController` do Android em SwiftUI.
///
/// Regras que não se podem perder:
/// - Um teste que começa na rede móvel tem de acabar na rede móvel. O `CellularGuard` vigia a
///   ligação do princípio ao fim; se passar para Wi-Fi, o teste é **cancelado**, o que
///   foi medido é deitado fora e nada é enviado. Não se tenta outro servidor (mediria o mesmo Wi-Fi).
/// - Um teste feito em Wi-Fi corre na mesma, mas nunca é enviado para a comunidade.
/// - O resultado é enviado pela rede móvel (`CellularHTTP`): é o servidor que decide o operador
///   pelo IP e se o teste conta para o ranking.
@Observable
final class SpeedTestModel {
    enum Phase: Equatable {
        case idle, ping, download, upload, done
        case aborted(String)
        case failed(String)

        var isRunning: Bool { self == .ping || self == .download || self == .upload }
    }

    enum Submission: Equatable {
        case none, sending
        case ranked(String?)                 // operador detetado pelo servidor
        case notRanked(String)               // motivo, em português
        case skipped(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var phaseProgress = 0.0 { didSet { reportProgress() } }
    private(set) var pingMs: Double?
    private(set) var jitterMs: Double?
    private(set) var downloadMbps: Double?
    private(set) var uploadMbps: Double?
    private(set) var download: SpeedTestResult?
    private(set) var upload: SpeedTestResult?
    private(set) var liveSamples: [Double] = []
    /// Todas as amostras de cada fase do último teste, para as curvas da imagem de partilha.
    private(set) var downloadSamples: [Double] = []
    private(set) var uploadSamples: [Double] = []
    private(set) var serverLabel: String?
    private(set) var ranOnWiFi = false
    private(set) var submission: Submission = .none
    /// O que o teste mediu e onde — para o cartão de partilha e o histórico.
    private(set) var testedOperator: Operator?
    private(set) var testedTechnology: String?
    private(set) var finishedAt: Date?
    /// Posição da medição para o envio e o cartão. Não é gravada no histórico.
    private(set) var finishedLocation: CLLocation?

    /// Duração de cada fase (descarga e envio), como o seletor do Android.
    var durationSeconds = 15

    private(set) var plan = SpeedTestPlan.single
    private(set) var currentTest = 1
    private(set) var completedTests = 0
    private(set) var secondsUntilNext: Int?
    private(set) var nextTestAt: Date?
    private(set) var isBusy = false
    private(set) var runID = UUID()
    // Um contador por medição, partilhado entre servidores. Ler só quando o ecrã precisa
    // de atualizar os totais, sem publicar cada bloco de dados na interface.
    private var traffic = SpeedTestTraffic()
    private var previousBytes: Int64 = 0
    private var runStart = ContinuousClock.now
    private var runEnd: ContinuousClock.Instant?
    private var finalBytes: Int64?

    var transferredBytes: Int64 { finalBytes ?? (previousBytes + traffic.bytes) }
    var elapsedSeconds: Double { Self.seconds(from: runStart, until: runEnd ?? .now) }

    private static func seconds(from start: ContinuousClock.Instant, until end: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: end).components
        return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
    }

    private func freezeTotals(at instant: ContinuousClock.Instant) {
        guard runEnd == nil else { return }
        runEnd = instant
        finalBytes = previousBytes + traffic.bytes
    }

    private var inCar = false
    private(set) var stoppedAfterResult: String?
    let background = SpeedTestBackground.shared
    @ObservationIgnored private var networkGuard: CellularGuard?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var attemptID = UUID()
    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "SpeedTest")
    private static let maxServerAttempts = 3

    var overallProgress: Double {
        switch phase {
        case .idle, .aborted, .failed: 0
        case .ping: phaseProgress / 3
        case .download: (1 + phaseProgress) / 3
        case .upload: (2 + phaseProgress) / 3
        case .done: 1
        }
    }

    private func reportProgress() {
        let stage: SpeedTestPanel.Stage
        switch phase {
        case .ping: stage = .ping
        case .download: stage = .download
        case .upload: stage = .upload
        case .done: stage = .result
        default: return
        }
        let display = SpeedTestPanel(stage, test: currentTest, plan: plan, ping: pingMs,
                                     download: downloadMbps, upload: uploadMbps, waiting: secondsUntilNext)
        background.update(test: currentTest, fraction: overallProgress, waiting: secondsUntilNext, display: display)
        if isBusy && !inCar { NetworkWatch.shared.publishSpeed(carPlayReading) }
    }

    func enteredBackground() {
        guard isBusy else { return }
        if inCar {
            let status = AppServices.location.authorization
            if status != .authorizedWhenInUse && status != .authorizedAlways { cancel(.foregroundRequired) }
        } else if background.state != .running { cancel(.foregroundRequired) }
    }

    func stop() { cancel(.stopped) }

    func expireWidgetTest() { cancel(.backgroundExpired) }

    func waitForCompletion() async { await runTask?.value }

    private func cancel(_ reason: CellularGuard.Reason) {
        networkGuard?.cancel(reason)
        runTask?.cancel()
    }

    func start(radio: RadioStatus, settings: AppSettings, location: LocationService,
               plan: SpeedTestPlan = .single, intent: Progress? = nil,
               carLocation: (() -> CLLocation?)? = nil, onResult: (() -> Void)? = nil,
               onFinish: (() -> Void)? = nil,
               onPanel: (@MainActor (String, String) -> Void)? = nil) {
        guard !isBusy, radio.dataPath != .none else { return }
        runID = UUID()
        runStart = .now
        runEnd = nil
        finalBytes = nil
        previousBytes = 0
        traffic = SpeedTestTraffic()
        inCar = carLocation != nil
        let onWiFi = radio.dataPath == .wifi
        let firstSIM = radio.sims.first(where: \.carriesData)?.id
        let chosen = SpeedTestServers.chosen(tag: settings.speedTestServerHost)
        let monitor = CellularGuard()
        networkGuard = monitor
        monitor.start(onWiFi: onWiFi)
        self.plan = plan
        if !onWiFi {
            radio.onDataService = { [weak self] id in
                guard let self, self.completedTests < plan.count,
                      CellularGuard.changedSIM(from: firstSIM, to: id) else { return }
                // Preservar o envio de uma medição já concluída. Numa série, impedir a seguinte.
                if self.submission == .sending {
                    monitor.cancel(.changedSIM)
                } else {
                    self.cancel(.changedSIM)
                }
            }
            UsageStore.shared.startSpeedSampling()
        }
        currentTest = 1
        completedTests = 0
        stoppedAfterResult = nil
        isBusy = true
        reset()
        ranOnWiFi = onWiFi
        phase = .ping
        if !inCar { NetworkWatch.shared.publishSpeed(carPlayReading) }
        background.begin(plan, inCar: inCar, intent: intent, onPanel: onPanel) { [weak self] in self?.cancel(.backgroundExpired) }

        runTask = Task {
            defer {
                freezeTotals(at: .now)
                if let reason = monitor.abortReason {
                    if finishedAt != nil {
                        stoppedAfterResult = reason == .stopped ? String(localized: "Série interrompida.") : reason.message
                    } else {
                        reset()
                        phase = .aborted(reason.message)
                    }
                }
                monitor.stop()
                if !onWiFi {
                    radio.onDataService = nil
                    UsageStore.shared.stopSpeedSampling()
                }
                background.finish(success: completedTests == plan.count && monitor.abortReason == nil)
                networkGuard = nil
                secondsUntilNext = nil
                nextTestAt = nil
                if !inCar { NetworkWatch.shared.publishSpeed(carPlayReading, finished: true) }
                inCar = false
                isBusy = false
                runTask = nil
                onFinish?()
            }

            // O widget pode iniciar a app sem passar pela vista Rede.
            if !onWiFi, firstSIM != nil {
                await AppServices.operatorDetector.detect(radio: radio, settings: settings, ifNeeded: true)
            }
            for number in 1...plan.count {
                guard monitor.abortReason == nil else { return }
                let dataSim = radio.sims.first(where: \.carriesData)
                guard onWiFi || firstSIM == dataSim?.id else { monitor.cancel(.changedSIM); return }
                let detection = OperatorDetector.Request(radio: radio, settings: settings)
                let op = dataSim.flatMap { settings.operatorFor(slot: $0.slot) }
                let testStart = number == 1 ? runStart : ContinuousClock.now
                if number > 1 {
                    previousBytes += traffic.bytes
                    traffic = SpeedTestTraffic()
                }
                currentTest = number
                reset()
                ranOnWiFi = onWiFi
                testedOperator = onWiFi ? nil : op
                testedTechnology = onWiFi ? "Wi-Fi" : dataSim?.technology.rawValue
                phase = .ping
                reportProgress()

                let completed = await runServerAttempts(operatorName: onWiFi ? nil : op?.rawValue,
                                                        chosen: chosen, onWiFi: onWiFi,
                                                        abortReason: { monitor.abortReason })
                guard completed, monitor.abortReason == nil, let download, let upload else { return }
                guard onWiFi || firstSIM == radio.sims.first(where: \.carriesData)?.id else {
                    monitor.cancel(.changedSIM)
                    return
                }
                let testEnd = ContinuousClock.now
                if number == plan.count { freezeTotals(at: testEnd) }
                let date = Date.now
                finishedAt = date
                finishedLocation = [carLocation?(), location.location].compactMap { $0 }.first {
                    $0.horizontalAccuracy >= 0 && CLLocationCoordinate2DIsValid($0.coordinate)
                        && abs($0.timestamp.timeIntervalSince(date)) <= 60
                }
                completedTests += 1
                let record = SpeedTestRecord(
                    date: date, downloadMbps: download.megabitsPerSecond, uploadMbps: upload.megabitsPerSecond,
                    pingMs: pingMs ?? 0, operatorName: testedOperator?.rawValue, technology: testedTechnology,
                    onWiFi: onWiFi, server: serverLabel, jitterMs: jitterMs, peakDownloadMbps: download.peakMbps,
                    elapsedSeconds: Self.seconds(from: testStart, until: testEnd), transferBytes: traffic.bytes,
                    secondsPerPhase: durationSeconds)
                SpeedTestHistory.shared.add(record)
                onResult?()
                if onWiFi {
                    submission = .skipped(String(localized: "Feito em Wi-Fi, por isso não vai para a comunidade."))
                } else {
                    await submit(download: download, upload: upload, technology: dataSim?.technology,
                                 op: op, slot: dataSim?.slot, settings: settings, radio: radio, detection: detection,
                                 fix: finishedLocation, recordID: record.id)
                }
                guard number < plan.count else { return }
                nextTestAt = plan.interval > 0 ? Date.now.addingTimeInterval(TimeInterval(plan.interval)) : nil
                for remaining in stride(from: plan.interval, through: 1, by: -1) {
                    guard monitor.abortReason == nil else { return }
                    secondsUntilNext = remaining
                    reportProgress()
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
                secondsUntilNext = nil
                nextTestAt = nil
            }
        }
    }

    private func reset() {
        phase = .idle
        phaseProgress = 0
        pingMs = nil; jitterMs = nil
        downloadMbps = nil; uploadMbps = nil
        download = nil; upload = nil
        liveSamples = []; downloadSamples = []; uploadSamples = []
        serverLabel = nil
        submission = .none
        finishedAt = nil
        finishedLocation = nil
    }

    // MARK: Tentativas por servidor

    /// Latência → descarga → envio em cada candidato, por ordem, até um completar tudo.
    /// O servidor de referência vai primeiro; os seguintes servem de extras para espalhar as ligações.
    /// Com um servidor escolhido pelo utilizador, testa só esse: sem extras nem alternativas.
    private func runServerAttempts(operatorName: String?, chosen: SpeedTestServer?, onWiFi: Bool,
                                   abortReason: @escaping @Sendable () -> CellularGuard.Reason?) async -> Bool {
        let candidates: [SpeedTestServer]
        if let chosen {
            candidates = [chosen]
        } else {
            var seen = Set<URL>()
            candidates = Array(([SpeedTestServers.preferred] + (await SpeedTestServers.ranked(for: operatorName)))
                .filter { seen.insert($0.downloadURL).inserted }
                .prefix(Self.maxServerAttempts))
        }
        var lastError: String?

        for (index, server) in candidates.enumerated() {
            guard abortReason() == nil else { return false }
            attemptID = UUID()
            let extras = chosen == nil ? Array(candidates.dropFirst(index + 1)) : []
            let config = SpeedTestConfig.forSeconds(durationSeconds, server: server, extras: extras)
            let engine = SpeedTestEngine(config: config, onWiFi: onWiFi, abortReason: abortReason, traffic: traffic)
            serverLabel = extras.isEmpty ? server.label : "\(server.label) +\(extras.count)"
            download = nil; upload = nil; jitterMs = nil
            pingMs = nil; downloadMbps = nil; uploadMbps = nil; liveSamples = []
            downloadSamples = []; uploadSamples = []
            do {
                phase = .ping; phaseProgress = 0
                let ping = try await engine.ping(progress: progressHandler(for: .ping))
                pingMs = ping.roundTripMillis
                jitterMs = ping.jitterMillis

                phase = .download; phaseProgress = 0; liveSamples = []
                let download = try await engine.download(progress: progressHandler(for: .download),
                                                         sample: sampleHandler(for: .download) { $0.downloadMbps = $1 })
                self.download = download
                downloadMbps = download.megabitsPerSecond

                phase = .upload; phaseProgress = 0; liveSamples = []
                let upload = try await engine.upload(progress: progressHandler(for: .upload),
                                                     sample: sampleHandler(for: .upload) { $0.uploadMbps = $1 })
                // A ligação pode ter mudado entre o último bloco e aqui: verificar antes de aceitar.
                if let reason = abortReason() { throw SpeedTestAborted(reason: reason) }
                self.upload = upload
                uploadMbps = upload.megabitsPerSecond
                phase = .done
                phaseProgress = 1
                return true
            } catch let aborted as SpeedTestAborted {
                // Não é falha do servidor: deitar fora tudo e parar.
                Self.log.notice("teste cancelado: \(String(describing: aborted.reason), privacy: .public)")
                download = nil; upload = nil
                downloadMbps = nil; uploadMbps = nil; pingMs = nil; liveSamples = []
                phase = .aborted(aborted.reason.message)
                return false
            } catch {
                guard abortReason() == nil else { return false }
                Self.log.error("servidor \(server.label, privacy: .public) falhou: \(String(describing: error), privacy: .public)")
                lastError = Self.describe(error)
                continue
            }
        }
        switch (chosen, lastError) {
        case let (chosen?, detail?):
            phase = .failed(String(localized: "O servidor \(chosen.label) não respondeu (\(detail)). Escolhe outro servidor ou o modo automático."))
        case let (chosen?, nil):
            phase = .failed(String(localized: "O servidor \(chosen.label) não respondeu. Escolhe outro servidor ou o modo automático."))
        case let (nil, detail?):
            phase = .failed(String(localized: "Nenhum servidor respondeu (\(detail)). Tenta outra vez daqui a pouco."))
        case (nil, nil):
            phase = .failed(String(localized: "Nenhum servidor respondeu. Tenta outra vez daqui a pouco."))
        }
        return false
    }

    /// Motivo curto da falha, para aparecer no ecrã e quem testa o poder dizer.
    private static func describe(_ error: Error) -> String {
        if let failure = error as? SpeedTestFailure { return failure.message }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return String(localized: "sem resposta a tempo")
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return String(localized: "não foi possível ligar ao servidor")
            case .notConnectedToInternet, .networkConnectionLost: return String(localized: "sem ligação à internet")
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: return String(localized: "falha na ligação segura (TLS)")
            default: return urlError.localizedDescription
            }
        }
        return error.localizedDescription
    }

    private func progressHandler(for expected: Phase) -> @Sendable (Double) -> Void {
        { [weak self, attemptID] fraction in
            Task { @MainActor [weak self] in
                guard let self, self.attemptID == attemptID, self.phase == expected else { return }
                self.phaseProgress = fraction
            }
        }
    }

    private func sampleHandler(for expected: Phase, _ apply: @escaping @MainActor (SpeedTestModel, Double) -> Void) -> @Sendable (Double) -> Void {
        { [weak self, attemptID] value in
            Task { @MainActor [weak self] in
                guard let self, self.attemptID == attemptID, self.phase == expected else { return }
                apply(self, value)
                self.reportProgress()
                self.liveSamples.append(value)
                if self.liveSamples.count > 120 { self.liveSamples.removeFirst() }
                if expected == .download { self.downloadSamples.append(value) } else { self.uploadSamples.append(value) }
            }
        }
    }

    // MARK: Envio para a comunidade

    private func submit(download: SpeedTestResult, upload: SpeedTestResult, technology: RadioStatus.Technology?,
                        op: Operator?, slot: Int?, settings: AppSettings, radio: RadioStatus,
                        detection: OperatorDetector.Request?, fix: CLLocation?, recordID: UUID) async {
        #if DEBUG
        // Os testes de interface no dispositivo validam o cartão sem publicar a posição.
        if UserDefaults.standard.bool(forKey: "ptLocalSpeedCheck") {
            submission = .skipped(String(localized: "O resultado ficou guardado no iPhone."))
            return
        }
        #endif
        // Um resultado a 0 é um teste falhado, não uma medição.
        guard download.megabitsPerSecond > 0, upload.megabitsPerSecond > 0 else {
            submission = .skipped(String(localized: "O resultado ficou a zero e não foi enviado."))
            return
        }
        let tech: String
        switch technology {
        // Para a comunidade, "5G" é só o 5G autónomo (SA). O 5G NSA assenta no 4G e vai como 4G,
        // tal como na app de Android; o ecrã e a imagem de partilha continuam a mostrar «5G NSA».
        case .lte, .nrNSA: tech = "4G"
        case .nr: tech = "5G"
        default:
            submission = .skipped(String(localized: "Só os testes em 4G e 5G vão para a comunidade."))
            return
        }
        guard let op else {
            submission = .skipped(String(localized: "Escolhe o operador do cartão nas Definições para o teste ir para a comunidade."))
            return
        }
        guard let fix, abs(fix.timestamp.timeIntervalSinceNow) <= 60 else {
            submission = .skipped(String(localized: "Sem localização recente. O resultado ficou guardado no iPhone."))
            return
        }

        submission = .sending
        let nickname = settings.nickname.trimmingCharacters(in: .whitespaces)
        let body = SpeedTestSubmission(
            technology: tech, mcc: 268, mnc: op.mnc,
            downloadMbps: download.megabitsPerSecond, uploadMbps: upload.megabitsPerSecond,
            lat: fix.coordinate.latitude, lon: fix.coordinate.longitude,
            deviceModel: DeviceInfo.modelIdentifier, appVersion: APIConfig.appVersion,
            nickname: nickname.isEmpty ? nil : String(nickname.prefix(40))
        )
        do {
            let response = try await APIClient().submitSpeedTest(body)
            // O servidor vê o operador pelo IP. Em Automático, isso corrige um operador detetado
            // antes que já não é o do cartão (troca de eSIM na mesma ranhura).
            let serverOp = response.operatorName.flatMap(Operator.init(apiName:))
            if let detection, detection == OperatorDetector.Request(radio: radio, settings: settings) {
                if let serverOp {
                    settings.setDetectedOperator(serverOp, slot: detection.slot)
                } else if response.reason == "operator_mismatch" {
                    await AppServices.operatorDetector.detect(radio: radio, settings: settings)
                }
                if serverOp != nil || response.reason == "operator_mismatch",
                   detection == OperatorDetector.Request(radio: radio, settings: settings),
                   let confirmed = settings.detectedOperator(slot: detection.slot), confirmed != testedOperator {
                    testedOperator = confirmed
                    SpeedTestHistory.shared.correctOperator(confirmed, for: recordID)
                }
            }
            if response.ranked == false {
                if response.reason == "operator_mismatch", let slot, settings.manualOperator(slot: slot) != nil {
                    submission = .notRanked(serverOp.map {
                        String(localized: "Escolheste \(op.rawValue), mas o teste passou pela rede \($0.rawValue). Muda o operador do cartão para «Automático» ou \($0.rawValue).")
                    } ?? Self.explain(response.reason))
                } else {
                    submission = .notRanked(Self.explain(response.reason))
                }
            } else {
                // Sem o campo ranked, a interface só pode confirmar a receção do resultado.
                submission = .ranked(response.ranked == true ? response.operatorName : nil)
            }
        } catch let error as CellularHTTPError where error == .cellularUnavailable {
            submission = .failed(String(localized: "Os dados móveis deixaram de estar disponíveis e o resultado não foi enviado."))
        } catch {
            submission = .failed(String(localized: "Não foi possível enviar o resultado: \(error.localizedDescription)"))
        }
    }

    private static func explain(_ reason: String?) -> String {
        switch reason {
        case "ip_not_mobile": String(localized: "O servidor não reconheceu a ligação como rede móvel portuguesa (VPN, roaming ou Wi-Fi), por isso não conta para o ranking.")
        case "operator_mismatch": String(localized: "O operador escolhido não coincide com a rede por onde passou o teste. Confirma o operador do cartão nas Definições.")
        case "ip_lookup_unavailable": String(localized: "O servidor não conseguiu verificar a rede agora. O teste ficou guardado mas não conta para o ranking.")
        default: String(localized: "O teste ficou guardado mas não conta para o ranking.")
        }
    }
}

nonisolated enum DeviceInfo {
    /// Identificador do modelo ("iPhone18,1"), como o Build.MODEL do Android.
    static let modelIdentifier: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { buffer in
            String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }()
}
