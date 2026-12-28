# Portugal Towers — iOS

App nativa para iPhone (SwiftUI, iOS 26, Liquid Glass), irmã da app Android na raiz deste repositório.
Usa o mesmo backend: https://portugaltowers.eu (ver a secção "Portugal Towers API" no `CLAUDE.md` da raiz).

## Abrir e compilar

1. Abrir `ios/PortugalTowers.xcodeproj` no Xcode 26 (num Mac com macOS 15.6 ou mais recente).
2. Signing & Capabilities › Team: escolher a conta Apple **nos dois alvos**, `PortugalTowers` (a app) e
   `PortugalTowersWidgets` (a Live Activity do modo carro). Uma conta gratuita chega para instalar no
   próprio iPhone. Se `com.bakertelekom.portugaltowers` já estiver ocupado noutra equipa, mudar o Bundle
   Identifier da app para um próprio e o da extensão para o mesmo seguido de `.widgets`.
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
| Registo de células em segundo plano | Não é possível |
| Modo carro com o mastro ligado | Modo carro com a antena **provável**, trocas de tecnologia (5G SA ↔ 5G NSA ↔ 4G), speedtest manual ou em série e Live Activity na Dynamic Island |

Por isso a app iOS foca-se no mapa de antenas, na ficha de cada antena (células confirmadas, fotografias),
nas antenas próximas com distância e direção (bússola), na comunidade, no teste de velocidade e no modo carro.

O modo carro é a única parte que usa a localização em segundo plano (`CLBackgroundActivitySession`, com a
autorização "Durante a utilização"), e só enquanto está ligado: é isso que deixa a Dynamic Island continuar
a mostrar a tecnologia e a antena com o ecrã bloqueado.

## Estrutura

```
PortugalTowers/
  App/        entrada, separadores, preferências (UserDefaults)
  Theme/      paleta da especificação de design, operadores (cores, MNC, logótipos)
  API/        modelos, cliente URLSession, assinatura HMAC
  Location/   posição (CLLocationUpdate) e bússola
  Radio/      tecnologia por SIM e tipo de ligação (Wi-Fi / rede móvel)
  Features/   Rede, Mapa, Antena, Comunidade, Velocidade, Modo carro, Definições
PortugalTowersWidgets/   extensão: a Live Activity do modo carro (Dynamic Island e ecrã bloqueado)
LiveActivityShared/      compilado nos dois alvos: os dados que a app envia para a Live Activity
```

Concorrência: Swift 6 com isolamento por omissão no `MainActor`; modelos e cliente da API são `nonisolated`.

## Próximos passos

- Base de dados offline `GET /database/268.pto` (SwiftData) para pesquisa por CID/eNB.
- Fotografar com a câmara (hoje só galeria).
- Live Activity também no separador Velocidade e no envio de fotografias.
