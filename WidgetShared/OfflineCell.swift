/// Identificadores da base 268.pto. A app e o widget devem contar os mesmos mastros.
nonisolated struct OfflineCell {
    let node: Int
    let cid: Int
    let enb: Int?

    init?(_ fields: [Substring]) {
        guard fields.count >= 12, let node = Int(fields[11]), node > 0, Int(fields[1]) == 268,
              let rawID = Int(fields[3]), rawID >= 0 else { return nil }
        self.node = node
        enb = Int(fields[5])
        switch fields[0] {
        case "4G":
            guard rawID < (1 << 28) else { return nil }
            // O CI da base LTE é local. A API já envia o ECI completo.
            if rawID <= 255 {
                guard let enb, (0..<(1 << 20)).contains(enb) else { return nil }
                cid = (enb << 8) | rawID
            } else {
                cid = rawID
            }
        case "5G":
            // O ficheiro contém o NCI mesmo quando a coluna do gNB traz «XXX».
            guard rawID < (1 << 36) else { return nil }
            cid = rawID
        default: return nil
        }
    }
}
