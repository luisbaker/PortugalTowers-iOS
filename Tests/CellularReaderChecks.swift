import Darwin

@main
struct CellularReaderChecks {
    static func main() {
        check64()
        check32()
        // Um Mac sem rede móvel devolve normalmente um dicionário vazio.
        precondition(CellularByteReader.read() != nil)
        print("OK — interfaces móveis de 64 e 32 bits, duplicados, alinhamento e mensagens truncadas")
    }

    static func check64() {
        func message(_ index: UInt16, _ type: UInt8, _ bytes: UInt64) -> [UInt8] {
            var value = if_msghdr2()
            value.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size)
            value.ifm_version = 5
            value.ifm_type = 0x12
            value.ifm_index = index
            value.ifm_data.ifi_type = type
            value.ifm_data.ifi_ibytes = bytes
            value.ifm_data.ifi_obytes = bytes / 2
            return withUnsafeBytes(of: value) { Array($0) }
        }
        func parse(_ bytes: [UInt8]) -> [Int: CellularBytes]? {
            bytes.withUnsafeBytes { CellularByteReader.parse64($0) }
        }
        let ethernet = message(2, UInt8(IFT_ETHER), 500)
        let mobile = message(7, UInt8(IFT_CELLULAR), 12_000_000_000)
        let otherMobile = message(8, UInt8(IFT_CELLULAR), 40)
        let unrelated: [UInt8] = [5, 0, 5, 12, 0]
        precondition(parse(ethernet) == [:])
        precondition(parse(ethernet + unrelated + mobile + mobile + otherMobile) == [
            7: CellularBytes(received: 12_000_000_000, sent: 6_000_000_000, is32Bit: false),
            8: CellularBytes(received: 40, sent: 20, is32Bit: false)
        ])
        precondition(parse(message(0, UInt8(IFT_CELLULAR), 19)) == nil)
        precondition(parse(unrelated) == nil)
        precondition(parse([0, 0, 5, 0x12]) == nil)
        precondition(parse([4, 0, 5, 0x12]) == nil)
        precondition(parse(mobile + [4, 0, 6, 12]) == nil)
        for n in 0..<mobile.count {
            precondition(parse(Array(mobile.prefix(n))) == nil)
        }
    }

    static func check32() {
        var link = sockaddr_dl()
        link.sdl_index = 9
        link.sdl_family = UInt8(AF_LINK)
        link.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
        var stats = if_data()
        stats.ifi_type = UInt8(IFT_CELLULAR)
        stats.ifi_ibytes = .max
        stats.ifi_obytes = 100
        withUnsafeMutablePointer(to: &link) { address in
            withUnsafeMutablePointer(to: &stats) { data in
                address.withMemoryRebound(to: sockaddr.self, capacity: 1) { socket in
                    var entry = ifaddrs()
                    entry.ifa_addr = socket
                    entry.ifa_data = UnsafeMutableRawPointer(data)
                    precondition(CellularByteReader.parse32(&entry) == [
                        9: CellularBytes(received: UInt64(UInt32.max), sent: 100, is32Bit: true)
                    ])
                    socket.pointee.sa_family = UInt8(AF_INET)
                    precondition(CellularByteReader.parse32(&entry) == nil)
                    socket.pointee.sa_family = UInt8(AF_LINK)
                    socket.pointee.sa_len = 2
                    precondition(CellularByteReader.parse32(&entry) == nil)
                    data.pointee.ifi_type = UInt8(IFT_ETHER)
                    precondition(CellularByteReader.parse32(&entry) == [:])
                }
            }
        }
    }
}
