import Foundation
import os

/// Métricas da própria app. Não guardar URLs, conteúdo dos pedidos ou identificadores de serviço.
nonisolated enum MobileTraffic {
    struct Transfer: Sendable {
        let bytes: Int64
        let slot: Int
        let started: Date
        let ended: Date

        func apply(to history: inout UsageHistory) {
            let calendar = history.calendar
            // Uma transação pode atravessar a meia-noite, inclusivamente no dia da renovação.
            if calendar.isDate(started, inSameDayAs: ended) || ended == started {
                history.recordApp(bytes: bytes, slot: slot, at: started)
                return
            }
            guard let midnight = calendar.dateInterval(of: .day, for: started)?.end else { return }
            let fraction = midnight.timeIntervalSince(started) / ended.timeIntervalSince(started)
            let before = min(bytes, Int64(Double(bytes) * fraction))
            history.recordApp(bytes: before, slot: slot, at: started)
            history.recordApp(bytes: bytes - before, slot: slot, at: midnight)
        }
    }

    private struct Buffer: Sendable {
        var id: String?
        var slot: Int?
        var since = Date.distantFuture
        var pending: [Transfer] = []
    }
    private static let buffer = OSAllocatedUnfairLock(initialState: Buffer())

    static func observe(id: String?, slot: Int?, at now: Date = .now) {
        buffer.withLock { state in
            guard id != state.id || slot != state.slot else { return }
            state.id = id
            state.slot = slot
            state.since = now
        }
    }

    static func reset(at now: Date = .now) {
        buffer.withLock { state in
            state.pending.removeAll(keepingCapacity: true)
            state.since = now
        }
    }

    /// O delegado chama uma vez por transação celular, fora da fila principal.
    static func record(bytes: Int64, started: Date, ended: Date) {
        guard bytes > 0, bytes < (1 << 53), ended >= started, ended.timeIntervalSince(started) <= 86400 else { return }
        buffer.withLock { state in
            guard state.id?.isEmpty == false, let slot = state.slot, (1...2).contains(slot),
                  started >= state.since else { return }
            state.pending.append(Transfer(bytes: bytes, slot: slot, started: started, ended: ended))
        }
    }

    static func drain() -> [Transfer] {
        buffer.withLock { state in
            defer { state.pending = [] }
            return state.pending
        }
    }
}
