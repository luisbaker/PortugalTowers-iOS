# Traduções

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

## Acrescentar ou mudar um texto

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

## Glossário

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
