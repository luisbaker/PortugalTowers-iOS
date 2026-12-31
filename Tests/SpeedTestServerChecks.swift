import Foundation

/// Executar com o ficheiro SpeedTestServers.swift. Não faz pedidos de rede.
@main
struct SpeedTestServerChecks {
    static func main() {
        let all = SpeedTestServers.all
        let menu = SpeedTestServers.menuServers
        precondition(all.count == 32 && all.first == SpeedTestServers.preferred)
        precondition(menu.count == all.count && Set(menu) == Set(all))
        precondition(Set(menu.map(\.host)).count == all.count)
        precondition(Set(menu.map(\.label)).count == all.count)
        precondition(menu.prefix(3).map(\.label) == ["LigaT Telecom - Lisboa", "NOS - Porto", "NOS - Lisboa"])

        let localities = [
            "Norte": ["Porto", "Vila Nova de Gaia", "Riba de Ave", "Vila Nova de Famalicão"],
            "Centro": ["Aveiro", "Coimbra", "Vila Nova de Paiva"],
            "Lisboa": ["Lisboa", "Oeiras", "Carnaxide"],
            "Península de Setúbal": ["Palmela 1", "Palmela 2"],
            "Algarve": ["Almancil", "Portimão"],
            "Madeira": ["Madeira", "Funchal"],
            "Açores": ["Ponta Delgada"]
        ]
        for server in menu {
            precondition(server.label == "\(server.operatorName) - \(server.city)")
            precondition(localities[server.region?.rawValue ?? ""]?.contains(server.city) == true, server.label)
            precondition(SpeedTestServers.chosen(tag: server.host, manualText: "") == server)
            precondition(server.downloadURL.host == server.host && server.uploadURL.host == server.host)
            precondition(server.downloadURL.port == 8080 && server.uploadURL.port == 8080)
            precondition(server.downloadURL.scheme == "https" && server.uploadURL.scheme == "https")
            precondition(server.downloadURL.path == "/download" && server.uploadURL.path == "/upload")
            let size = server.host == "speedtest-pcs1.meo.pt" ? 38_872_001 : 25_000_000
            precondition(server.downloadURL.query == "size=\(size)" && server.uploadURL.query == nil)
        }

        // Uma seleção já guardada continua a identificar o mesmo servidor.
        for (host, expected) in [
            ("speedtest-ls1.ligat.cloud", "LigaT Telecom - Lisboa"),
            ("porto.speedtest.net.zon.pt.prod.hosts.ooklaserver.net", "NOS - Porto"),
            ("lisboa.speedtest.net.zon.pt.prod.hosts.ooklaserver.net", "NOS - Lisboa"),
            ("speedtest-pd1.meo.pt", "MEO - Ponta Delgada"),
            ("speedtest-ga1.meo.pt", "MEO - Vila Nova de Gaia"),
            ("speedtest.digi.pt", "DIGI - Lisboa")
        ] {
            precondition(SpeedTestServers.chosen(tag: host, manualText: "")?.label == expected)
        }

        precondition(SpeedTestServers.chosen(tag: "", manualText: "example.com") == nil)
        precondition(SpeedTestServers.chosen(tag: SpeedTestServers.manualTag, manualText: "") == nil)
        let manual = SpeedTestServers.chosen(tag: SpeedTestServers.manualTag, manualText: " example.com:8090 ")
        precondition(manual?.region == nil && manual?.label == "Manual - example.com")
        precondition(manual?.uploadURL.absoluteString == "https://example.com:8090/upload")
        for invalid in ["https://example.com:70000", "example.com:0", "https://user:pass@example.com"] {
            precondition(SpeedTestServer(custom: invalid) == nil)
        }
        print("OK — \(menu.count) servidores, nomes completos, 7 zonas, escolha guardada, automático e URL manual")
    }
}
