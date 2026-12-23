# Portugal Towers — iOS

App nativa para iPhone (SwiftUI, iOS 26, Liquid Glass), irmã da app Android na raiz deste repositório.
Usa o mesmo backend: https://portugaltowers.eu (ver a secção "Portugal Towers API" no `CLAUDE.md` da raiz).

## Abrir e compilar

1. Abrir `ios/PortugalTowers.xcodeproj` no Xcode 26 (num Mac com macOS 15.6 ou mais recente).
2. Alvo PortugalTowers › Signing & Capabilities › Team: escolher a conta Apple (uma conta gratuita chega
   para instalar no próprio iPhone). Se o identificador `com.bakertelekom.portugaltowers` já estiver
   ocupado noutra equipa, mudar o Bundle Identifier para um próprio.
3. (Opcional) Copiar `Config/Secrets.xcconfig.example` para `Config/Secrets.xcconfig` e preencher `PT_APP_SECRET`
   com o mesmo valor de `pt.appSecret` do Android. Sem ele a app compila, mas os envios assinados dão 401.
4. Escolher um iPhone (Simulador ou ligado por cabo, com iOS 26) e carregar em ▶︎.

O `project.pbxproj` foi refeito à mão em dezembro de 2026 (o original perdeu-se), com as definições lidas
da build `build-ios/PortugalTowers.ipa`: iOS 26.0, iPhone e iPad, versão 0.1.0 (1), Swift com isolamento
`MainActor` por omissão.

Os ficheiros da pasta `PortugalTowers/` são incluídos automaticamente (grupo sincronizado do Xcode 16+):
basta criar o ficheiro na pasta certa, sem mexer no projeto.

## O que o iOS não permite

A Apple não dá às apps acesso aos dados de rádio: **sem RSRP/RSRQ/SNR, PCI, TAC, CI nem eNB/gNB**,
e o nome do operador deixou de ser fiável desde o iOS 16. O que há:

| Android | iOS |
|---|---|
| Célula servidora real (NetMonster) | Antena **provável**: a mais próxima do operador escolhido para o SIM |
| Sinal em dBm | Tecnologia por SIM (4G / 5G NSA / 5G SA) via `CTTelephonyNetworkInfo` |
| Operador lido do SIM | Escolhido pelo utilizador nas Definições |
| Registo de células em segundo plano / Modo carro com mastro ligado | Não é possível |

Por isso a app iOS foca-se no mapa de antenas, na ficha de cada antena (células confirmadas, fotografias),
nas antenas próximas com distância e direção (bússola), na comunidade e no teste de velocidade.

## Estrutura

```
PortugalTowers/
  App/        entrada, separadores, preferências (UserDefaults)
  Theme/      paleta da especificação de design, operadores (cores, MNC, logótipos)
  API/        modelos, cliente URLSession, assinatura HMAC
  Location/   posição (CLLocationUpdate) e bússola
  Radio/      tecnologia por SIM e tipo de ligação (Wi-Fi / rede móvel)
  Features/   Rede, Mapa, Antena, Comunidade, Velocidade, Definições
```

Concorrência: Swift 6 com isolamento por omissão no `MainActor`; modelos e cliente da API são `nonisolated`.

## Próximos passos

- Motor do teste de velocidade (porta de `speedtest/SpeedTestClient` para URLSession) e envio assinado para `POST /api/speedtests`.
- Base de dados offline `GET /database/268.pto` (SwiftData) para pesquisa por CID/eNB.
- Fotografar com a câmara (hoje só galeria).
- Modo carro 3D com MapKit (`.realistic`, câmara inclinada) e antenas próximas.
