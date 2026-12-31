import Darwin

nonisolated struct CellularBytes: Codable, Equatable, Sendable {
    let received: UInt64
    let sent: UInt64
    let is32Bit: Bool
}

/// Contadores acumulados do iPhone por interface. O índice não identifica um SIM.
nonisolated enum CellularByteReader {
    /// nil indica uma falha de leitura. Uma lista vazia indica ausência de interfaces móveis.
    static func read() -> [Int: CellularBytes]? {
        read64() ?? read32()
    }

    private static func read64() -> [Int: CellularBytes]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        let count = UInt32(mib.count)
        // A lista pode crescer entre a consulta do tamanho e a leitura.
        for _ in 0..<2 {
            var size = 0
            guard sysctl(&mib, count, nil, &size, nil, 0) == 0,
                  (1...1_048_576).contains(size) else { return nil }
            var bytes = [UInt8](repeating: 0, count: size)
            let result = bytes.withUnsafeMutableBytes {
                sysctl(&mib, count, $0.baseAddress, &size, nil, 0)
            }
            if result != 0, errno == ENOMEM { continue }
            guard result == 0, size > 0, size <= bytes.count else { return nil }
            return bytes.withUnsafeBytes { parse64(UnsafeRawBufferPointer(rebasing: $0[..<size])) }
        }
        return nil
    }

    static func parse64(_ data: UnsafeRawBufferPointer) -> [Int: CellularBytes]? {
        // Cabeçalho comum das mensagens de encaminhamento BSD. O SDK iOS expõe
        // if_msghdr2, mas as constantes de net/route.h só existem no SDK macOS.
        let rtmVersion: UInt8 = 5
        let rtmIfInfo2: UInt8 = 0x12
        var counters: [Int: CellularBytes] = [:]
        var foundInterface = false
        var offset = 0
        while offset < data.count {
            let remaining = data.count - offset
            guard remaining >= 4 else { return nil }
            let length = Int(data.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4, length <= remaining, data[offset + 2] == rtmVersion else { return nil }
            if data[offset + 3] == rtmIfInfo2 {
                guard length >= MemoryLayout<if_msghdr2>.size else { return nil }
                let info = data.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard info.ifm_index != 0 else { return nil }
                foundInterface = true
                let stats = info.ifm_data
                if stats.ifi_type == IFT_CELLULAR {
                    counters[Int(info.ifm_index)] = CellularBytes(
                        received: stats.ifi_ibytes, sent: stats.ifi_obytes, is32Bit: false
                    )
                }
            }
            offset += length
        }
        return foundInterface ? counters : nil
    }

    private static func read32() -> [Int: CellularBytes]? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let head = first else { return nil }
        defer { freeifaddrs(head) }
        return parse32(head)
    }

    static func parse32(_ head: UnsafeMutablePointer<ifaddrs>) -> [Int: CellularBytes]? {
        guard let indexOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_index) else { return nil }
        var counters: [Int: CellularBytes] = [:]
        var current: UnsafeMutablePointer<ifaddrs>? = head
        var foundInterface = false
        while let node = current {
            let entry = node.pointee
            current = entry.ifa_next
            // Uma entrada de ligação por interface, independentemente dos endereços IPv4 e IPv6.
            guard let address = entry.ifa_addr, address.pointee.sa_family == AF_LINK,
                  let data = entry.ifa_data else { continue }
            let stats = data.loadUnaligned(as: if_data.self)
            foundInterface = true
            guard stats.ifi_type == IFT_CELLULAR else { continue }
            // O tamanho real de sockaddr_dl é variável. Basta ler o índice no próprio registo.
            guard Int(address.pointee.sa_len) >= indexOffset + MemoryLayout<UInt16>.size else { return nil }
            let index = UnsafeRawPointer(address).loadUnaligned(fromByteOffset: indexOffset, as: UInt16.self)
            guard index > 0 else { return nil }
            counters[Int(index)] = CellularBytes(
                received: UInt64(stats.ifi_ibytes), sent: UInt64(stats.ifi_obytes), is32Bit: true
            )
        }
        return foundInterface ? counters : nil
    }
}
