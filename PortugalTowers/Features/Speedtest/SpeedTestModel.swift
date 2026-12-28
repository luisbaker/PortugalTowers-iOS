import CoreLocation
import Foundation
import Observation
import os

/// Estado e fluxo do teste de velocidade — o `SpeedtestController` do Android em SwiftUI.
///
/// Regras que não se podem perder:
/// - Um teste que começa na rede móvel tem de acabar na rede móvel. O `CellularGuard` vigia a
///   ligação do princípio ao fim; se passar para Wi-Fi, VPN ou cair, o teste é **cancelado**, o que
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
    private(set) var phaseProgress = 0.0
    private(set) var pingMs: Double?
    private(set) var jitterMs: Double?
    private(set) var downloadMbps: Double?
    private(set) var uploadMbps: Double?
    private(set) var download: SpeedTestResult?
    private(set) var upload: SpeedTestResult?
    private(set) var liveSamples: [Double] = []
    private(set) var serverLabel: String?
    private(set) var ranOnWiFi = false
    private(set) var submission: Submission = .none
    /// O que o teste mediu e onde — para o cartão de partilha e o histórico.
    private(set) var testedOperator: Operator?
    private(set) var testedTechnology: String?
    private(set) var finishedAt: Date?

    /// Duração de cada fase (descarga e envio), como o seletor do Android.
    var durationSeconds = 15

    @ObservationIgnored private let stopFlag = StopFlag()
    @ObservationIgnored private var runTask: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.bakertelekom.portugaltowers", category: "SpeedTest")
    private static let maxServerAttempts = 3

    /// Progresso total (latência, descarga e envio valem um terço cada).
    var overallProgress: Double {
        switch phase {
        case .idle, .aborted, .failed: 0
        case .ping: phaseProgress / 3
        case .download: (1 + phaseProgress) / 3
        case .upload: (2 + phaseProgress) / 3
        case .done: 1
        }
    }

    func stop() { stopFlag.set() }

    /// `locate` dá a posição no fim do teste, para o envio: o separador Velocidade passa a do
    /// `LocationService`; o modo carro passa a sua, que continua a atualizar com o ecrã bloqueado.
    func start(radio: RadioStatus, settings: AppSettings, locate: @escaping @MainActor () -> CLLocation?) {
        guard !phase.isRunning else { return }
        reset()
        stopFlag.reset()

        let onWiFi = radio.dataPath == .wifi
        ranOnWiFi = onWiFi
        let dataSim = radio.sims.first(where: \.carriesData)
        let op = dataSim.flatMap { settings.operatorFor(slot: $0.slot) }
        testedOperator = onWiFi ? nil : op
        testedTechnology = onWiFi ? "Wi-Fi" : dataSim?.technology.rawValue

        // Só na rede móvel há algo a proteger: começa a vigiar antes do primeiro byte.
        let cellularGuard: CellularGuard? = onWiFi ? nil : CellularGuard()
        cellularGuard?.start()
        let stopFlag = self.stopFlag
        let abortReason: @Sendable () -> CellularGuard.Reason? = {
            if stopFlag.isSet { return .stopped }
            return cellularGuard?.abortReason
        }

        phase = .ping
        runTask = Task {
            defer { cellularGuard?.stop() }
            let completed = await runServerAttempts(operatorName: onWiFi ? nil : op?.rawValue,
                                                    chosen: SpeedTestServers.server(host: settings.speedTestServerHost),
                                                    onWiFi: onWiFi, abortReason: abortReason)
            guard completed, let download, let upload else { return }
            finishedAt = .now
            SpeedTestHistory.shared.add(SpeedTestRecord(
                date: .now, downloadMbps: download.megabitsPerSecond, uploadMbps: upload.megabitsPerSecond,
                pingMs: pingMs ?? 0, operatorName: testedOperator?.rawValue, technology: testedTechnology,
                onWiFi: onWiFi, server: serverLabel))
            if onWiFi {
                submission = .skipped("Feito em Wi-Fi, por isso não vai para a comunidade.")
                return
            }
            await submit(download: download, upload: upload, technology: dataSim?.technology,
                         op: op, settings: settings, locate: locate)
        }
    }

    private func reset() {
        phase = .idle
        phaseProgress = 0
        pingMs = nil; jitterMs = nil
        downloadMbps = nil; uploadMbps = nil
        download = nil; upload = nil
        liveSamples = []
        serverLabel = nil
        submission = .none
        finishedAt = nil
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
            let extras = chosen == nil ? Array(candidates.dropFirst(index + 1)) : []
            let config = SpeedTestConfig.forSeconds(durationSeconds, server: server, extras: extras)
            let engine = SpeedTestEngine(config: config, onWiFi: onWiFi, abortReason: abortReason)
            serverLabel = extras.isEmpty ? server.label : "\(server.label) +\(extras.count)"
            pingMs = nil; downloadMbps = nil; uploadMbps = nil; liveSamples = []
            do {
                phase = .ping; phaseProgress = 0
                let ping = try await engine.ping(progress: progressHandler(for: .ping))
                pingMs = ping.roundTripMillis
                jitterMs = ping.jitterMillis

                phase = .download; phaseProgress = 0; liveSamples = []
                let download = try await engine.download(progress: progressHandler(for: .download),
                                                         sample: sampleHandler { $0.downloadMbps = $1 })
                self.download = download
                downloadMbps = download.megabitsPerSecond

                phase = .upload; phaseProgress = 0; liveSamples = []
                let upload = try await engine.upload(progress: progressHandler(for: .upload),
                                                     sample: sampleHandler { $0.uploadMbps = $1 })
                // A ligação pode ter mudado entre o último bloco e aqui: verificar antes de aceitar.
                if let reason = abortReason() { throw SpeedTestAborted(reason: reason) }
                self.upload = upload
                uploadMbps = upload.megabitsPerSecond
                phase = .done
                phaseProgress = 1
                return true
            } catch let aborted as SpeedTestAborted {
                // Não é falha do servidor: deitar fora tudo e parar.
                Self.log.notice("teste cancelado: \(aborted.reason.rawValue, privacy: .public)")
                download = nil; upload = nil
                downloadMbps = nil; uploadMbps = nil; pingMs = nil; liveSamples = []
                phase = .aborted(aborted.reason.rawValue)
                return false
            } catch {
                Self.log.error("servidor \(server.label, privacy: .public) falhou: \(String(describing: error), privacy: .public)")
                lastError = Self.describe(error)
                continue
            }
        }
        let detail = lastError.map { " (\($0))" } ?? ""
        if let chosen {
            phase = .failed("O servidor \(chosen.label) não respondeu\(detail). Escolhe outro servidor ou o modo automático.")
        } else {
            phase = .failed("Nenhum servidor respondeu\(detail). Tenta outra vez daqui a pouco.")
        }
        return false
    }

    /// Motivo curto da falha, para aparecer no ecrã e quem testa o poder dizer.
    private static func describe(_ error: Error) -> String {
        if let failure = error as? SpeedTestFailure { return failure.message }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return "sem resposta a tempo"
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return "não foi possível ligar ao servidor"
            case .notConnectedToInternet, .networkConnectionLost: return "sem ligação à internet"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: return "falha na ligação segura (TLS)"
            default: return urlError.localizedDescription
            }
        }
        return error.localizedDescription
    }

    private func progressHandler(for expected: Phase) -> @Sendable (Double) -> Void {
        { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.phase == expected else { return }
                self.phaseProgress = fraction
            }
        }
    }

    private func sampleHandler(_ apply: @escaping @MainActor (SpeedTestModel, Double) -> Void) -> @Sendable (Double) -> Void {
        { [weak self] value in
            Task { @MainActor in
                guard let self, self.phase.isRunning else { return }
                apply(self, value)
                self.liveSamples.append(value)
                if self.liveSamples.count > 120 { self.liveSamples.removeFirst() }
            }
        }
    }

    // MARK: Envio para a comunidade

    private func submit(download: SpeedTestResult, upload: SpeedTestResult, technology: RadioStatus.Technology?,
                        op: Operator?, settings: AppSettings, locate: @MainActor () -> CLLocation?) async {
        // Um resultado a 0 é um teste falhado, não uma medição.
        guard download.megabitsPerSecond > 0, upload.megabitsPerSecond > 0 else {
            submission = .skipped("O resultado ficou a zero e não foi enviado.")
            return
        }
        let tech: String
        switch technology {
        case .lte: tech = "4G"
        case .nr, .nrNSA: tech = "5G"
        default:
            submission = .skipped("Só os testes em 4G e 5G vão para a comunidade.")
            return
        }
        guard let op else {
            submission = .skipped("Escolhe o operador do cartão nas Definições para o teste ir para a comunidade.")
            return
        }
        guard let fix = locate() else {
            submission = .skipped("Sem localização, o teste não foi enviado.")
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
            if response.ranked == false {
                submission = .notRanked(Self.explain(response.reason))
            } else {
                submission = .ranked(response.operatorName)
            }
        } catch let error as CellularHTTPError where error == .cellularUnavailable {
            submission = .failed("Os dados móveis deixaram de estar disponíveis e o resultado não foi enviado.")
        } catch {
            submission = .failed("Não deu para enviar o resultado: \(error.localizedDescription)")
        }
    }

    private static func explain(_ reason: String?) -> String {
        switch reason {
        case "ip_not_mobile": "O servidor não reconheceu a ligação como rede móvel portuguesa (VPN, roaming ou Wi-Fi), por isso não conta para o ranking."
        case "operator_mismatch": "O operador escolhido não coincide com a rede por onde passou o teste. Confirma o operador do cartão nas Definições."
        case "ip_lookup_unavailable": "O servidor não conseguiu verificar a rede agora. O teste ficou guardado mas não conta para o ranking."
        default: "O teste ficou guardado mas não conta para o ranking."
        }
    }
}

/// Bandeira de paragem lida pelo motor em segundo plano.
nonisolated final class StopFlag: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: false)
    var isSet: Bool { storage.withLock { $0 } }
    func set() { storage.withLock { $0 = true } }
    func reset() { storage.withLock { $0 = false } }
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
