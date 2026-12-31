#if os(macOS)
import Foundation
import SwiftUI

nonisolated extension Color {
    init(hex: UInt32) { self = .clear }
}

// Substitutos mínimos para exercitar no Mac as preferências e o detetor real sem fazer pedidos.
final class RadioStatus {
    struct SimLine {
        let id: String
        let slot: Int
        let carriesData: Bool
    }
    enum DataPath { case wifi, cellular, none }
    var dataPath: DataPath = .cellular
    var sims = [SimLine(id: "MEO", slot: 1, carriesData: false), SimLine(id: "SIM-B", slot: 2, carriesData: true)]
}

final class APIClient {
    static let shared = APIClient()
    private(set) var requests = 0
    var reply: Operator? = .vodafone
    var mobile = true
    var offline = false
    var pause = false
    var waiting: CheckedContinuation<Void, Never>?

    func whoamiOverCellular() async throws -> NetworkIdentity {
        requests += 1
        if offline { throw URLError(.notConnectedToInternet) }
        let name = reply?.rawValue
        if pause {
            precondition(waiting == nil)
            await withCheckedContinuation { waiting = $0 }
        }
        return NetworkIdentity(operatorName: name, mobile: mobile, asn: nil, asnName: nil, country: "PT")
    }
}

@main
struct OperatorDetectionChecks {
    static func main() async {
        let suite = "PortugalTowers.OperatorTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var slots = SIMSlots(defaults: defaults)
        precondition(slots.update(["A", "B"]).map(\.slot) == [1, 2])
        precondition(slots.singleToken == nil)
        precondition(slots.update(["B"]).first?.slot == 2)
        let token = slots.singleToken
        precondition(token != nil)
        slots = SIMSlots(defaults: defaults)
        precondition(slots.update(["B"]).first?.slot == 2)
        precondition(slots.singleToken == token)
        precondition(slots.update([]).isEmpty)
        precondition(slots.singleToken == nil)
        _ = slots.update(["B"])
        precondition(slots.singleToken != token)
        precondition(slots.update(["B", "C"]).map(\.id) == ["C", "B"])
        precondition(slots.singleToken == nil)
        defaults.set(["1": "MEO", "2": "NOS"], forKey: "simOperators")
        defaults.set(["2": "NOS"], forKey: "detectedOperators")
        let settings = AppSettings(defaults: defaults)
        let detector = OperatorDetector()
        let radio = RadioStatus()
        let client = APIClient.shared
        func detect() async { await detector.detect(radio: radio, settings: settings) }
        func request() -> OperatorDetector.Request? { .init(radio: radio, settings: settings) }

        // Cartão NOS escolhido à mão. A deteção de outro operador nunca muda essa preferência.
        await detect()
        precondition(request() == nil && client.requests == 0)
        precondition(settings.operatorFor(slot: 2) == .nos)
        // Seleção Automático com dados Vodafone após a troca de cartão.
        settings.setOperator(nil, slot: 2)
        precondition(settings.operatorFor(slot: 2) == nil)
        let original = request()
        await detect()
        precondition(settings.operatorFor(slot: 2) == .vodafone && settings.manualOperator(slot: 2) == nil)
        precondition(settings.operatorFor(slot: 1) == .meo && client.requests == 1)
        await detector.detect(radio: radio, settings: settings, ifNeeded: true)
        precondition(client.requests == 1)
        let restored = AppSettings(defaults: defaults)
        precondition(restored.operatorFor(slot: 1) == .meo && restored.operatorFor(slot: 2) == nil)
        precondition(defaults.dictionary(forKey: "detectedOperators") == nil)
        // Mudar o operador manual e voltar rapidamente a Automático deve forçar nova pesquisa.
        settings.setOperator(.nos, slot: 2)
        precondition(settings.operatorFor(slot: 2) == .nos)
        settings.setOperator(nil, slot: 2)
        precondition(request() != original && settings.operatorFor(slot: 2) == nil)
        await detect()
        precondition(client.requests == 2 && settings.operatorFor(slot: 2) == .vodafone)
        // Wi-Fi não é prova do operador móvel. Resultados de IP fixo e falhas não reciclam o anterior.
        let mobileRequest = request()
        radio.dataPath = .wifi
        precondition(request() != mobileRequest)
        client.mobile = false
        await detect()
        precondition(detector.state == .unrecognized && settings.operatorFor(slot: 2) == nil)
        client.mobile = true
        client.offline = true
        await detect()
        precondition(detector.state == .unavailable && settings.operatorFor(slot: 2) == nil)
        client.offline = false
        await detect()
        precondition(settings.operatorFor(slot: 2) == .vodafone)
        // Duas chamadas simultâneas e uma troca de eSIM na mesma posição durante a resposta.
        let start = client.requests
        client.pause = true
        client.reply = .nos
        let old = Task { await detect() }
        while client.waiting == nil { await Task.yield() }
        var joined = false
        let duplicate = Task {
            joined = true
            await detect()
        }
        while !joined { await Task.yield() }
        precondition(client.requests == start + 1)
        let beforeSwap = request()
        radio.sims[1] = .init(id: "SIM-C", slot: 2, carriesData: true)
        precondition(request() != beforeSwap)
        client.reply = .vodafone
        client.pause = false
        joined = false
        let fresh = Task {
            joined = true
            await detect()
        }
        while !joined { await Task.yield() }
        client.waiting?.resume()
        client.waiting = nil
        await old.value
        await duplicate.value
        await fresh.value
        precondition(client.requests == start + 2 && settings.operatorFor(slot: 2) == .vodafone)
        // A → B → A com a mesma ligação e na mesma posição entre consultas do detetor.
        let beforeReturn = request()
        settings.dataServiceDidChange()
        settings.dataServiceDidChange()
        precondition(request() != beforeReturn)
        precondition(settings.operatorFor(slot: 2) == nil && settings.manualOperator(slot: 1) == .meo)
        client.pause = true
        let beforeInterruption = Task { await detect() }
        while client.waiting == nil { await Task.yield() }
        settings.dataServiceDidChange()
        settings.dataServiceDidChange()
        client.waiting?.resume()
        client.waiting = nil
        await beforeInterruption.value
        precondition(settings.operatorFor(slot: 2) == nil && detector.state == .idle)
        client.pause = false
        await detector.detect(radio: radio, settings: settings, ifNeeded: true)
        precondition(settings.operatorFor(slot: 2) == .vodafone)
        // A resposta em trânsito não pode anular uma escolha manual nem reaparecer no outro SIM.
        client.pause = true
        let late = Task { await detect() }
        while client.waiting == nil { await Task.yield() }
        settings.setOperator(.digi, slot: 2)
        client.waiting?.resume()
        await late.value
        precondition(settings.operatorFor(slot: 2) == .digi && detector.state == .idle)
        settings.setOperator(nil, slot: 2)
        radio.sims = [.init(id: "MEO", slot: 1, carriesData: true)]
        await detect()
        precondition(settings.operatorFor(slot: 1) == .meo && settings.operatorFor(slot: 2) == nil)
        print("OK — Automático, MEO/NOS para Vodafone, Wi-Fi, reinício, falhas, troca de SIM e respostas atrasadas")
    }
}
#endif
