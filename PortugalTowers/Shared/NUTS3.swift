import Foundation
import MapKit

/// Região NUTS 3 (versão 2024, 26 regiões) a partir do concelho, para pôr no topo do ranking
/// a região de quem usa a app. Os nomes são os mesmos que `GET /api/ranking/regions` devolve.
nonisolated enum NUTS3 {
    private static let municipalities: [String: [String]] = [
        "Alto Minho": ["Arcos de Valdevez", "Caminha", "Melgaço", "Monção", "Paredes de Coura", "Ponte da Barca",
                       "Ponte de Lima", "Valença", "Viana do Castelo", "Vila Nova de Cerveira"],
        "Cávado": ["Amares", "Barcelos", "Braga", "Esposende", "Terras de Bouro", "Vila Verde"],
        "Ave": ["Cabeceiras de Basto", "Fafe", "Guimarães", "Mondim de Basto", "Póvoa de Lanhoso", "Vieira do Minho",
                "Vila Nova de Famalicão", "Vizela"],
        "Área Metropolitana do Porto": ["Arouca", "Espinho", "Gondomar", "Maia", "Matosinhos", "Oliveira de Azeméis",
                                        "Paredes", "Porto", "Póvoa de Varzim", "Santa Maria da Feira", "Santo Tirso",
                                        "São João da Madeira", "Trofa", "Vale de Cambra", "Valongo", "Vila do Conde",
                                        "Vila Nova de Gaia"],
        "Alto Tâmega e Barroso": ["Boticas", "Chaves", "Montalegre", "Ribeira de Pena", "Valpaços", "Vila Pouca de Aguiar"],
        "Tâmega e Sousa": ["Amarante", "Baião", "Castelo de Paiva", "Celorico de Basto", "Cinfães", "Felgueiras",
                           "Lousada", "Marco de Canaveses", "Paços de Ferreira", "Penafiel", "Resende"],
        "Douro": ["Alijó", "Armamar", "Carrazeda de Ansiães", "Freixo de Espada à Cinta", "Lamego", "Mesão Frio",
                  "Moimenta da Beira", "Murça", "Penedono", "Peso da Régua", "Sabrosa", "Santa Marta de Penaguião",
                  "São João da Pesqueira", "Sernancelhe", "Tabuaço", "Tarouca", "Torre de Moncorvo",
                  "Vila Nova de Foz Côa", "Vila Real"],
        "Terras de Trás-os-Montes": ["Alfândega da Fé", "Bragança", "Macedo de Cavaleiros", "Miranda do Douro",
                                     "Mirandela", "Mogadouro", "Vimioso", "Vinhais", "Vila Flor"],
        "Região de Aveiro": ["Águeda", "Albergaria-a-Velha", "Anadia", "Aveiro", "Estarreja", "Ílhavo", "Murtosa",
                             "Oliveira do Bairro", "Ovar", "Sever do Vouga", "Vagos"],
        "Região de Coimbra": ["Arganil", "Cantanhede", "Coimbra", "Condeixa-a-Nova", "Figueira da Foz", "Góis", "Lousã",
                              "Mealhada", "Mira", "Miranda do Corvo", "Montemor-o-Velho", "Mortágua",
                              "Oliveira do Hospital", "Pampilhosa da Serra", "Penacova", "Penela", "Soure", "Tábua",
                              "Vila Nova de Poiares"],
        "Região de Leiria": ["Alvaiázere", "Ansião", "Batalha", "Castanheira de Pera", "Figueiró dos Vinhos", "Leiria",
                             "Marinha Grande", "Pedrógão Grande", "Pombal", "Porto de Mós"],
        "Viseu Dão Lafões": ["Aguiar da Beira", "Carregal do Sal", "Castro Daire", "Mangualde", "Nelas",
                             "Oliveira de Frades", "Penalva do Castelo", "Santa Comba Dão", "São Pedro do Sul", "Sátão",
                             "Tondela", "Vila Nova de Paiva", "Viseu", "Vouzela"],
        "Beira Baixa": ["Castelo Branco", "Idanha-a-Nova", "Oleiros", "Penamacor", "Proença-a-Nova", "Vila Velha de Ródão"],
        "Médio Tejo": ["Abrantes", "Alcanena", "Constância", "Entroncamento", "Ferreira do Zêzere", "Mação", "Ourém",
                       "Sardoal", "Sertã", "Tomar", "Torres Novas", "Vila de Rei", "Vila Nova da Barquinha"],
        "Beiras e Serra da Estrela": ["Almeida", "Belmonte", "Celorico da Beira", "Covilhã", "Figueira de Castelo Rodrigo",
                                      "Fornos de Algodres", "Fundão", "Gouveia", "Guarda", "Manteigas", "Mêda", "Pinhel",
                                      "Sabugal", "Seia", "Trancoso"],
        "Oeste": ["Alcobaça", "Alenquer", "Arruda dos Vinhos", "Bombarral", "Cadaval", "Caldas da Rainha", "Lourinhã",
                  "Nazaré", "Óbidos", "Peniche", "Sobral de Monte Agraço", "Torres Vedras"],
        "Grande Lisboa": ["Amadora", "Cascais", "Lisboa", "Loures", "Mafra", "Odivelas", "Oeiras", "Sintra",
                          "Vila Franca de Xira"],
        "Península de Setúbal": ["Alcochete", "Almada", "Barreiro", "Moita", "Montijo", "Palmela", "Seixal", "Sesimbra",
                                 "Setúbal"],
        "Lezíria do Tejo": ["Almeirim", "Alpiarça", "Azambuja", "Benavente", "Cartaxo", "Chamusca", "Coruche", "Golegã",
                            "Rio Maior", "Salvaterra de Magos", "Santarém"],
        "Alentejo Litoral": ["Alcácer do Sal", "Grândola", "Odemira", "Santiago do Cacém", "Sines"],
        "Baixo Alentejo": ["Aljustrel", "Almodôvar", "Alvito", "Barrancos", "Beja", "Castro Verde", "Cuba",
                           "Ferreira do Alentejo", "Mértola", "Moura", "Ourique", "Serpa", "Vidigueira"],
        "Alto Alentejo": ["Alter do Chão", "Arronches", "Avis", "Campo Maior", "Castelo de Vide", "Crato", "Elvas",
                          "Fronteira", "Gavião", "Marvão", "Monforte", "Nisa", "Ponte de Sor", "Portalegre", "Sousel"],
        "Alentejo Central": ["Alandroal", "Arraiolos", "Borba", "Estremoz", "Évora", "Montemor-o-Novo", "Mora", "Mourão",
                             "Portel", "Redondo", "Reguengos de Monsaraz", "Vendas Novas", "Viana do Alentejo",
                             "Vila Viçosa"],
        "Algarve": ["Albufeira", "Alcoutim", "Aljezur", "Castro Marim", "Faro", "Lagoa", "Lagos", "Loulé", "Monchique",
                    "Olhão", "Portimão", "São Brás de Alportel", "Silves", "Tavira", "Vila do Bispo",
                    "Vila Real de Santo António"],
    ]

    private static let index: [String: String] = {
        var map: [String: String] = [:]
        for (region, names) in municipalities {
            for name in names { map[fold(name)] = region }
        }
        return map
    }()

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_PT"))
            .replacingOccurrences(of: "-", with: " ")
    }

    /// Região de um concelho do continente (nil se o nome não for de um concelho).
    static func region(forMunicipality name: String) -> String? { index[fold(name)] }

    /// O distrito pode ter o nome de um concelho de outra NUTS 3. Por exemplo,
    /// Vila Nova de Milfontes fica no distrito de Beja e no concelho de Odemira.
    static func mainlandRegion(city: String?, address: String?) -> String? {
        func resolve(_ locality: String) -> String? {
            let name = locality.trimmingCharacters(in: .whitespacesAndNewlines)
            if fold(name) == fold("Vila Nova de Milfontes") { return region(forMunicipality: "Odemira") }
            return region(forMunicipality: name)
        }
        // A linha do código postal costuma incluir o concelho ou a localidade.
        // Nunca procurar por nomes soltos na rua nem usar a capital do distrito.
        if let address,
           let match = address.firstMatch(of: #/\b[0-9]{4}-[0-9]{3}[ \t]+([^,\r\n]+)/#),
           let region = resolve(String(match.1)) { return region }
        return city.flatMap(resolve)
    }

    /// As ilhas resolvem-se pela posição: Lagoa e Calheta existem no continente e nas ilhas.
    static func islandRegion(lat: Double, lon: Double) -> String? {
        if (-31.5 ... -24.9).contains(lon) && lat > 36 && lat < 40.5 { return "Região Autónoma dos Açores" }
        if lon < -15 && lon > -17.5 && lat > 32 && lat < 33.5 { return "Região Autónoma da Madeira" }
        return nil
    }

    /// Região de um ponto: ilhas pela posição, continente pelo concelho que a geocodificação inversa devolve.
    @concurrent
    static func region(lat: Double, lon: Double) async -> String? {
        if let island = islandRegion(lat: lat, lon: lon) { return island }
        guard (36.9 ... 42.2).contains(lat), (-9.6 ... -6.1).contains(lon) else { return nil }
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: lat, longitude: lon)),
              let item = try? await request.mapItems.first else { return nil }
        if let country = item.addressRepresentations?.region, country.identifier != "PT" { return nil }
        return mainlandRegion(city: item.addressRepresentations?.cityName, address: item.address?.fullAddress)
    }
}
