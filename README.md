<p align="center">
  <img src="PortugalTowers/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Ícone da Portugal Towers">
</p>

<h1 align="center">Portugal Towers para iPhone</h1>

<p align="center">
  As antenas de rede móvel de Portugal, o teste de velocidade e o modo carro, numa app nativa para iPhone.<br>
  Versão 0.3.0 (16) · <a href="https://portugaltowers.eu">portugaltowers.eu</a>
</p>

<p align="center">
  <a href="https://github.com/luisbaker/PortugalTowers-iOS/actions/workflows/ios.yml"><img src="https://github.com/luisbaker/PortugalTowers-iOS/actions/workflows/ios.yml/badge.svg" alt="Estado da compilação"></a>
  <img src="https://img.shields.io/badge/iOS-26%2B-0A84FF" alt="iOS 26 ou mais recente">
  <img src="https://img.shields.io/badge/l%C3%ADnguas-8-34C759" alt="8 línguas">
</p>

## Funcionalidades

- **Rede** — a antena provável de cada cartão SIM, com a distância e a direção na bússola, e as antenas à volta.
- **Mapa** — as antenas confirmadas pela comunidade, por operador e tecnologia, agrupadas quando o mapa está afastado.
- **Comunidade** — classificação dos operadores (nacional e por região), melhores testes, contribuidores e fotografias.
- **Velocidade** — teste com o protocolo da Ookla em 32 servidores portugueses, isolado ou em série, com envio para a classificação.
- **Modo carro** — antena provável, mudanças de tecnologia (5G SA, 5G NSA, 4G) e teste de velocidade, com atividade em direto na Dynamic Island.
- **Widgets** — último teste, antenas próximas e série de testes.

## Capturas de ecrã

Tiradas automaticamente no Simulador a cada alteração, em português, inglês e francês.
[Ver todas](https://github.com/luisbaker/PortugalTowers-iOS/tree/capturas).

<p align="center">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/1-rede.png" width="19%" alt="Rede">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/2-mapa.png" width="19%" alt="Mapa">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/3-comunidade.png" width="19%" alt="Comunidade">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/4-velocidade.png" width="19%" alt="Velocidade">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/5-definicoes.png" width="19%" alt="Definições">
</p>

## Compilar

1. Abrir `PortugalTowers.xcodeproj` no Xcode 27. A app funciona a partir do iOS 26.
2. Em *Signing & Capabilities*, escolher a equipa da app e da extensão `PortugalTowersWidgets`. As duas usam o App Group `group.com.bakertelekom.portugaltowers`.
3. Para enviar resultados para a comunidade, criar o ficheiro local `Config/Secrets.xcconfig` a partir do exemplo. Este ficheiro nunca vai para o Git.
4. Escolher um iPhone ou o Simulador e executar.

Para testar a versão no iPhone antes de a enviar para a App Store, seguir [docs/VERIFICACAO.md](docs/VERIFICACAO.md).

## Testes

- `bash Tests/verificar.sh` — testes do motor de velocidade, dos servidores, da base offline, das séries, dos widgets e das traduções. Corre no Mac, sem enviar nada para a comunidade.
- `python3 .github/scripts/verificar_servidores.py` — liga-se a cada servidor de teste de velocidade (DNS, porta 8080, certificado, descarga e envio). Corre em qualquer computador com Python 3.

A cada alteração no GitHub, um Mac compila a app, corre os testes e atualiza as capturas de ecrã
(`.github/workflows/ios.yml`). Esta compilação não tem assinatura nem o segredo, por isso não envia nada.

## Línguas

Português de Portugal, inglês, francês, espanhol, chinês simplificado, hindi, árabe e bengali. A app segue a
língua do iPhone, ou a escolhida em *Definições › Portugal Towers › Idioma*. Para acrescentar ou mudar um texto,
ver [docs/TRADUCOES.md](docs/TRADUCOES.md).

## O que o iOS não permite

A Apple não dá às apps acesso aos dados de rádio: **sem RSRP/RSRQ/SNR, PCI, TAC, CI nem eNB/gNB**,
e o nome do operador deixou de ser fiável desde o iOS 16. O que há:

| Android | iOS |
|---|---|
| Célula servidora real (NetMonster) | Antena **provável** do operador escolhido para o SIM, dando prioridade à tecnologia atual e à distância |
| Sinal em dBm | Tecnologia por SIM (4G / 5G NSA / 5G SA) via `CTTelephonyNetworkInfo` |
| Operador lido do SIM | Detetado pela rede móvel ou escolhido nas Definições |
| Registo de células em segundo plano | Não é possível |
| Modo carro com o mastro ligado | Modo carro com a antena **provável**, mudanças de tecnologia (5G SA ↔ 5G NSA ↔ 4G), teste de velocidade isolado ou em série e atividade em direto na Dynamic Island |

Por isso a app iOS foca-se no mapa de antenas, na ficha de cada antena (células confirmadas, fotografias),
nas antenas próximas com distância e direção (bússola), na comunidade, no teste de velocidade e no modo carro.

O modo carro é a única parte que usa a localização em segundo plano (`CLBackgroundActivitySession`, com a
autorização "Durante a utilização"), e só enquanto está ligado: é isso que deixa a Dynamic Island continuar
a mostrar a tecnologia e a antena com o ecrã bloqueado.

## Estrutura

```
PortugalTowers/
  App/        entrada, separadores, preferências (UserDefaults)
  Theme/      cores, operadores (MNC, logótipos)
  API/        modelos, cliente URLSession, assinatura HMAC
  Location/   posição (CLLocationUpdate) e bússola
  Radio/      tecnologia por SIM e tipo de ligação (Wi-Fi / rede móvel)
  Features/   Rede, Mapa, Antena, Comunidade, Velocidade, Modo carro, Definições
PortugalTowersWidgets/   widgets, atualização de antenas e atividades em direto
WidgetShared/            modelos e ações comuns à app e à extensão
Tests/                   testes de rede, servidores, GPS, base offline, séries, widgets e traduções
.github/                 compilação automática, capturas e teste dos servidores
```

## Créditos

Desenvolvimento original de Luis Baker. Integração e melhorias das compilações 13 a 15 por Gustavo Encarnação.
Os dados das antenas vêm da comunidade do [portugaltowers.eu](https://portugaltowers.eu).
