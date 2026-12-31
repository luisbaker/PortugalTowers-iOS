<p align="center">
  <img src="PortugalTowers/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Ícone da Portugal Towers">
</p>

<h1 align="center">Portugal Towers para iPhone</h1>

<p align="center">
  Antenas de rede móvel em Portugal, teste de velocidade e modo carro, em SwiftUI para o iOS 26.<br>
  Versão 0.2.0 (15) · <a href="https://portugaltowers.eu">portugaltowers.eu</a>
</p>

<p align="center">
  <a href="https://github.com/luisbaker/PortugalTowers-iOS/actions/workflows/ios.yml"><img src="https://github.com/luisbaker/PortugalTowers-iOS/actions/workflows/ios.yml/badge.svg" alt="Estado do GitHub Actions"></a>
  <img src="https://img.shields.io/badge/iOS-26%2B-0A84FF" alt="iOS 26 ou mais recente">
  <img src="https://img.shields.io/badge/l%C3%ADnguas-8-34C759" alt="8 línguas">
</p>

Desenvolvimento original de Luis Baker. Integração e melhorias das compilações 13 a 15 por Gustavo Encarnação.

## O que faz

- **Rede** — a antena provável de cada SIM, com distância e direção (bússola), e as antenas à volta.
- **Mapa** — todas as antenas confirmadas da comunidade, por operador e tecnologia, incluindo as partilhadas.
- **Comunidade** — ranking de operadores (nacional e por região), melhores testes, contribuidores e fotografias.
- **Velocidade** — teste com o protocolo Ookla em 32 servidores portugueses, em série ou isolado, com envio para o ranking.
- **Modo carro** — antena provável, trocas de tecnologia (5G SA ↔ 5G NSA ↔ 4G) e speedtest, com Live Activity na Dynamic Island.
- **Widgets** — último teste, antenas próximas e série de testes.

## Capturas

As capturas são tiradas automaticamente no Simulador a cada alteração, em português, inglês e francês:
**[ver todas no ramo `capturas`](https://github.com/luisbaker/PortugalTowers-iOS/tree/capturas)**.

> Ainda não há capturas: o Mac do GitHub só tem o Xcode 26 e a app precisa do Xcode 27 para compilar.
> Aparecem aqui sozinhas na primeira alteração depois de o GitHub o instalar.

<p align="center">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/1-rede.png" width="19%" alt="Rede">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/2-mapa.png" width="19%" alt="Mapa">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/3-comunidade.png" width="19%" alt="Comunidade">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/4-velocidade.png" width="19%" alt="Velocidade">
  <img src="https://raw.githubusercontent.com/luisbaker/PortugalTowers-iOS/capturas/pt-PT/5-definicoes.png" width="19%" alt="Definições">
</p>

## Testes automáticos (GitHub Actions)

O ficheiro `.github/workflows/ios.yml` tem dois trabalhos, que correm em paralelo a cada push e pull request:

| Trabalho | Onde | Duração | O que verifica |
|---|---|---|---|
| `servidores` | Linux | ~15 s | Cada servidor de speedtest (DNS, porta 8080, certificado TLS, descarga e envio), os logótipos dos operadores e as traduções. Também se pode correr à mão em Actions › Run workflow. |
| `ios` | macOS | ~1 min | `Tests/verificar.sh`, compilação para o Simulador e capturas dos cinco ecrãs em três línguas, publicadas no ramo `capturas`. A compilação e as capturas só correm quando o GitHub tiver o Xcode 27 (a app usa APIs do iOS 27); até lá ficam com um aviso. |

A compilação no GitHub é feita sem assinatura e sem o segredo, por isso não envia nada para a comunidade.
Os servidores vêm da [lista oficial da Ookla](https://www.speedtest.net/api/js/servers?engine=js&search=Portugal&limit=100);
para os testar à mão, correr `python3 .github/scripts/verificar_servidores.py`.

## Abrir e compilar

1. Abrir `PortugalTowers.xcodeproj` no Xcode 27 com o SDK do iOS 27. O destino mínimo é iOS 26.
2. Em Signing & Capabilities, confirmar a equipa da app e da extensão `PortugalTowersWidgets`. Os dois alvos usam o mesmo App Group `group.com.bakertelekom.portugaltowers`.
3. Para os envios assinados, usar o ficheiro local `Config/Secrets.xcconfig` conforme o exemplo. Nunca incluir esse ficheiro no Git.
4. Selecionar o iPhone ou o simulador e executar.

## Verificar a versão no iPhone

- Em Rede, confirmar o operador de cada SIM. Abrir o carro para ver as torres do operador de dados, as mudanças de tecnologia, o percurso e a atividade em direto. Sair termina a sessão GPS e as medições iniciadas na viagem.
- No Mapa e no Modo carro, abrir a Legenda na vertical e na horizontal. No Mapa as torres partilhadas têm várias cores. No Modo carro aparecem a roxo e o contorno verde indica uma estimativa.
- No carro e em Velocidade, escolher um servidor ou usar o automático. Na série automática, escrever de 1 a 999 medições com pausa até 5 minutos. Verificar a duração e o consumo de dados antes de começar. Parar durante a pausa conserva os resultados completos. Um servidor manual ou uma medição Wi-Fi só produz um registo local.
- Em Definições, verificar o tema e a atualização da base offline. A app verifica a base quando regressa ao primeiro plano e evita transferências concorrentes durante uma medição.
- Os três widgets partilham resumos com a app. Em Velocidade, no iOS 27, manter premido e escolher Editar widget para configurar a série. Confirmar no widget antes de começar uma série ou um teste Wi-Fi. O iOS 26 usa medições rápidas, de uma ou duas repetições. O sistema pode interromper a execução em segundo plano.
- No widget de proximidade, autorizar a localização para os widgets e tocar em Atualizar. O tamanho grande mostra até cinco torres por distância. A extensão guarda identificadores das torres e distâncias, sem guardar coordenadas do iPhone. A hora da leitura permite distinguir dados recentes de uma consulta falhada.
- Para executar os oito testes locais e a verificação das traduções no Mac, correr `bash Tests/verificar.sh` na raiz do projeto. Estes testes não enviam resultados para a comunidade.
- Para ver outra língua, mudar a língua da app em Definições › Portugal Towers › Idioma, ou a do iPhone. No esquema do Xcode, Run › Options › App Language também serve. Em árabe, confirmar que o ecrã fica espelhado (da direita para a esquerda) e que a bússola e o velocímetro continuam legíveis.

## Línguas

A app está em oito línguas, as mais faladas do mundo: inglês (`en-GB`), chinês simplificado (`zh-Hans`),
hindi (`hi`), espanhol (`es`), árabe (`ar`), francês (`fr-FR`), bengali (`bn`) e português (`pt-PT`).
Não há seletor de língua dentro da app: segue a língua escolhida para a app nas Definições do iPhone
(Definições › Portugal Towers › Idioma), ou a do sistema. Se a língua do iPhone não estiver na lista,
a app abre em inglês (`en-GB` é a língua de base do projeto). O português do Brasil usa `pt-PT`, o inglês dos
EUA usa `en-GB`, o francês do Canadá usa `fr-FR` e todas as variantes de espanhol usam `es`.

As traduções estão em três catálogos (String Catalogs):

| Ficheiro | Conteúdo |
|---|---|
| `PortugalTowers/Localizable.xcstrings` | textos da app e de `WidgetShared/` |
| `PortugalTowersWidgets/Localizable.xcstrings` | textos dos widgets, das atividades em direto e de `WidgetShared/` |
| `PortugalTowers/InfoPlist.xcstrings` | nome da app e mensagens dos pedidos de autorização |

`WidgetShared/` é compilado nos dois alvos, por isso os seus textos têm de estar nos dois catálogos.
Não pôr um catálogo dentro de `WidgetShared/`: ficaria duplicado nos dois alvos.

**As chaves são o texto português que está no código**, por exemplo `"Sem ligação à internet."`.
Assim os testes de `Tests/verificar.sh`, que correm sem catálogo, continuam a ver o português.
Cada chave tem um valor explícito nas oito línguas, `pt-PT` incluído. Quando o texto português precisa de
mudar, muda-se no código e no catálogo ao mesmo tempo, porque a chave muda.

### Acrescentar ou mudar um texto

1. No SwiftUI, `Text("…")`, `Button("…")`, `Label("…", systemImage:)`, `.navigationTitle("…")` e outros com
   literal já são traduzíveis. Um texto guardado numa `String` tem de usar `String(localized: "…")`. Um parâmetro
   de uma vista que recebe texto para mostrar deve ser `LocalizedStringKey` (ou `LocalizedStringResource`), nunca
   `String`. Para texto que não se traduz (números, identificadores, unidades), usar `Text(verbatim:)`.
2. Nunca construir frases com pedaços: `"\(n) de \(total) concluídos."` é uma chave, não três. As línguas
   mudam a ordem das palavras.
3. Números, datas, distâncias e percentagens passam pelos formatadores do sistema (`.formatted()`,
   `Measurement`, `Duration`, `.percent`) para usarem os algarismos e separadores de cada língua.
4. Acrescentar a chave aos catálogos certos, com as oito línguas. No Xcode basta abrir o catálogo depois de
   compilar: as chaves novas aparecem com o estado *New*. Os marcadores seguem o tipo interpolado:
   `Int` → `%lld`, `Double` → `%lf`, `String` ou valor formatado → `%@`; um `%` literal numa chave com
   interpolação escreve-se `%%`.
5. Contagens pequenas (`"\(n) células"`) levam variações de plural. As categorias exigidas são as do CLDR:
   `one`/`other` em inglês, hindi e bengali; só `other` em chinês; `one`/`many`/`other` em espanhol, francês e
   português; `zero`/`one`/`two`/`few`/`many`/`other` em árabe. Números grandes já formatados (`%@`) não levam plural.
6. Correr `python3 Tests/verificar_traducoes.py` (também corre no fim de `Tests/verificar.sh`). Falha se uma chave
   não estiver traduzida nas oito línguas, se estiver em estado *New*, se uma chave estiver repetida, se os
   marcadores de uma tradução não corresponderem aos da chave, se faltar uma categoria de plural, ou se um texto
   do código que parece visível não estiver no catálogo do seu alvo. Textos técnicos que não passam por tradução
   ficam em `Tests/traducoes-excecoes.txt`. Com `--listar` mostra cada texto do código e o catálogo onde está.
   Corre em qualquer sistema com Python 3, sem Xcode.

### Glossário

| pt-PT | en-GB | Nota |
|---|---|---|
| antena, torre | mast | o mastro físico; «célula» é *cell* |
| operador | carrier | |
| cartão (SIM) | SIM | |
| teste de velocidade | speed test | em francês *test de débit* |
| ranking | ranking | em francês *classement* |
| Definições | Settings | nome da app de definições do iPhone em cada língua |
| Mbps, ms, km, PCI, TAC, eNB, gNB, 4G, 5G SA/NSA | iguais | não se traduzem |

Ficam sempre em português, de propósito: os nomes das regiões NUTS 3 e das cidades dos servidores (são nomes de
lugares e identificadores da API) e os textos que chegam do servidor (período do ranking, mensagens de erro da API).

As traduções em inglês, francês, espanhol, chinês, hindi, árabe e bengali foram escritas sem revisão de um falante
nativo. Antes de uma versão pública, pedir a alguém que as leia no iPhone.

## O que o iOS não permite

A Apple não dá às apps acesso aos dados de rádio: **sem RSRP/RSRQ/SNR, PCI, TAC, CI nem eNB/gNB**,
e o nome do operador deixou de ser fiável desde o iOS 16. O que há:

| Android | iOS |
|---|---|
| Célula servidora real (NetMonster) | Antena **provável** do operador escolhido para o SIM, dando prioridade à tecnologia atual e à distância |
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
PortugalTowersWidgets/   widgets, atualização de antenas e atividades em direto
WidgetShared/            modelos e ações comuns à app e à extensão
Tests/                   verificações de rede, servidor, GPS, base offline, séries e widgets
```
