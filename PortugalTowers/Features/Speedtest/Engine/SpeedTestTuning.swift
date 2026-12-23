import Foundation

/// Parâmetros de medição do `SpeedTestEngine` — os mesmos valores do `SpeedTestTuning.kt` do
/// Android (vindos do motor em produção na app CellularFR). Quatro coisas aqui são essenciais e
/// fáceis de desfazer sem querer:
///
/// - **O valor reportado é bytes acumulados a dividir pelo tempo acumulado** depois do aquecimento,
///   não a média das amostras por intervalo (essa atrasa-se na subida do TCP e subestima ligações rápidas).
/// - **Um único aquecimento** proporcional à duração ([warmupFraction], com mínimo e máximo).
/// - **O número de ligações vem do RTT medido** ([concurrency(onWiFi:pingMs:)]), só na descarga.
/// - **O envio só conta quando o servidor aceitou o POST inteiro.**
///
/// A diferença para o Android: no iOS não se consegue pedir SO_RCVBUF antes de ligar com o
/// URLSession — o kernel do iOS ajusta o buffer de receção sozinho, por isso fica de fora.
nonisolated enum SpeedTestTuning {
    // MARK: Amostragem

    /// Intervalo entre amostras do contador agregado (~3,5 atualizações por segundo).
    static let sampleInterval: Duration = .milliseconds(280)
    /// Peso do intervalo mais recente na média exponencial do ecrã durante o aquecimento.
    static let displayAlphaWarmup = 0.30
    /// … e depois do aquecimento.
    static let displayAlphaSteady = 0.55
    /// O pico é o débito mais alto **mantido durante um segundo**, não o maior intervalo isolado.
    static let peakWindowNanos: UInt64 = 1_000_000_000

    // MARK: Aquecimento

    static let warmupFraction = 0.25
    static let warmupMinMillis: Int64 = 1_200
    static let warmupMaxMillis: Int64 = 3_000

    // MARK: Ligações

    static let maxConcurrency = 12
    /// Intervalo entre o arranque de cada ligação, para não arrancarem todas em rajada.
    static let workerStaggerMillis: UInt64 = 80
    static let workerMaxConsecutiveFailures = 3
    static let workerRetryBackoffMillis: UInt64 = 100

    /// Ligações a abrir na descarga, a partir do RTT: capacidade em trânsito para 2 Gbit/s ao RTT
    /// medido. Um alvo de dimensionamento, não um resultado prometido.
    static func concurrency(onWiFi: Bool, pingMs: Double) -> Int {
        let rtt = pingMs.isFinite ? min(max(pingMs, 0), 2_000) : 60
        let inFlightBytes = 2_000_000_000.0 / 8 * rtt / 1_000
        let streams = Int((inFlightBytes / Double(assumedReceiveBufferBytes)).rounded(.up)) + 2
        return min(max(streams, onWiFi ? 8 : 6), maxConcurrency)
    }

    /// O valor de SO_RCVBUF que o Android pede (4 MiB). No iOS só serve para o cálculo acima.
    static let assumedReceiveBufferBytes = 4 * 1024 * 1024

    // MARK: Envio

    /// Cerca de meio segundo por POST aceite, por ligação. Começa pequeno para ligações lentas
    /// conseguirem medir; cresce no máximo 4× de cada vez.
    static func nextUploadChunkBytes(bytes: Int64, elapsedNanos: UInt64) -> Int64 {
        let target = Double(bytes) * 500_000_000.0 / Double(max(elapsedNanos, 1))
        return min(max(Int64(target), minUploadChunkBytes), min(maxUploadChunkBytes, bytes * 4))
    }

    static let minUploadChunkBytes: Int64 = 16 * 1024
    static let maxUploadChunkBytes: Int64 = 16 * 1024 * 1024

    // MARK: Latência

    /// Amostras de RTT; a primeira é sempre descartada (leva o DNS e a rota).
    static let pingSamples = 5
    static let pingTimeout: Duration = .milliseconds(800)
    static let pingTotalBudgetMillis: UInt64 = 3_500
    static let pingSampleGapMillis: UInt64 = 15

    // MARK: Ligação

    static let connectTimeout: TimeInterval = 6
    static let requestTimeout: TimeInterval = 30
    /// Uma fase que fica este tempo sem um único byte falha em vez de esperar.
    static let noDataTimeoutNanos: UInt64 = 6_000_000_000
    /// Tempo máximo à espera do primeiro byte antes de dar o servidor como inutilizável.
    static let firstByteTimeoutNanos: UInt64 = 20_000_000_000
    static let firstBytePollMillis: UInt64 = 20
    /// Pausa entre a descarga e o envio, para o envio não medir as filas da descarga a esvaziar.
    static let phaseTransitionDelay: Duration = .milliseconds(500)
    static let minSuccessfulConnections = 1
}
