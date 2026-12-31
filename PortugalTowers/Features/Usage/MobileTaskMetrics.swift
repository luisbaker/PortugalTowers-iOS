#if os(iOS) && !PT_WIDGET
import Foundation

/// Conta cada transação HTTP uma vez, incluindo pedidos interrompidos que já transferiram dados.
/// A sessão do teste tem um delegado próprio e encaminha apenas as métricas finais para aqui.
nonisolated final class MobileTaskMetrics: NSObject, URLSessionTaskDelegate {
    static let shared = MobileTaskMetrics()

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        Self.record(metrics)
    }

    static func record(_ metrics: URLSessionTaskMetrics) {
        for item in metrics.transactionMetrics {
            // Uma ligação multipath pode usar também Wi-Fi sem discriminar os bytes por interface.
            guard item.resourceFetchType == .networkLoad, item.isCellular, !item.isMultipath else { continue }
            // Usar o tamanho transmitido, antes de descomprimir a resposta.
            let bytes = max(0, item.countOfRequestHeaderBytesSent)
                + max(0, item.countOfRequestBodyBytesSent)
                + max(0, item.countOfResponseHeaderBytesReceived)
                + max(0, item.countOfResponseBodyBytesReceived)
            guard bytes > 0 else { continue }
            let started = item.requestStartDate ?? item.fetchStartDate ?? metrics.taskInterval.start
            let ended = item.responseEndDate ?? metrics.taskInterval.end
            MobileTraffic.record(bytes: bytes, started: started, ended: ended)
        }
    }
}
#endif
