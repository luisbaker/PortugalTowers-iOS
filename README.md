# Portugal Towers para iOS

Versão 0.2.0 (15). Desenvolvimento original de Luis Baker. Integração e melhorias das compilações 13 a 15 por Gustavo Encarnação.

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
- Para executar os oito testes locais no Mac, correr `bash Tests/verificar.sh` na raiz do projeto. Estes testes não enviam resultados para a comunidade.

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
