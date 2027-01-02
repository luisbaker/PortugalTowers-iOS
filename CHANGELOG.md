# Changelog — Portugal Towers iOS

## 0.4.0 (compilação 35)

Melhorias de Gustavo Encarnação.

- Na ficha da antena, escolhe o operador e a estação. A bússola mostra os setores com direção conhecida. Toca num setor para filtrar as células ou no centro para voltar a ver todas.
- No mapa da ficha, os números acompanham os contornos das células ao arrastar e ampliar. Toca num número para realçar a célula sem mover o mapa. A lista permite ver cada contorno isoladamente.
- Os contornos ligam os pontos registados pela comunidade. A distância apresentada vai da antena ao ponto mais afastado do contorno. Não representa um limite de cobertura.
- A bússola de orientação acompanha a rotação do iPhone de forma mais suave. Os filtros do mapa ocupam menos espaço e podes ampliar as fotografias da antena.
- Antes do teste de velocidade, consulta a duração prevista e, quando há histórico comparável, o consumo estimado. No fim, vê a duração e os dados transferidos durante o teste.
- No Modo carro, a tecnologia da rede fica centrada no cartão, em ambas as orientações do iPhone.

## 0.4.0 (compilação 34)

Melhorias de Gustavo Encarnação.

- Na Comunidade, toca num dos downloads mais rápidos da semana ou numa das últimas células confirmadas para abrir a ficha da torre associada. Também funciona nas listas completas.
- Na ficha, podes arrastar o mapa, aproximar, afastar e abrir em ecrã inteiro. Só vês a antena que escolheste e podes voltar a centrá-la com um toque.
- Em Itinerário, escolhe Waze, Google Maps ou Apple Maps para obter o percurso até à antena.
- No Modo carro, podes arrastar o mapa para explorar as antenas do teu operador noutras zonas. A antena provável e o trajeto continuam a acompanhar a tua posição.
- No iPhone, em Modo carro → CarPlay, a lista de destinos mostra todas as antenas do teu operador num raio de 4 km, com a distância a cada uma.
- A app guarda o número de testes, o intervalo e a tua escolha sobre usar o widget com o iPhone bloqueado. A autorização só está ativa durante o Modo carro. Os testes começam quando os pedes.
- O mapa reutiliza as antenas já carregadas ao mudar de zona e dá prioridade às que estão visíveis.

## 0.4.0 (compilação 33)

Melhorias de Gustavo Encarnação.

- O mapa prepara as antenas e os setores da zona visível em segundo plano. Ao arrastar ou alterar o zoom, a app cancela o trabalho da zona anterior.
- A ficha da antena mantém-se aberta se o marcador sair do ecrã. As fotografias da comunidade são carregadas em miniatura à medida que aparecem no ecrã.
- Podes escolher várias fotografias na Galeria ou em Ficheiros, acrescentar imagens da câmara e rever a seleção antes de enviar.
- Se a ligação falhar durante o envio, podes retomar na mesma ficha. As fotografias que o servidor já confirmou saem da lista.

## 0.4.0 (compilação 32)

Melhorias de Gustavo Encarnação.

- Quando o iOS avisa que a app vai terminar, o Portugal Towers retira as suas atividades da Dynamic Island e do ecrã bloqueado. Se o sistema fechar a app sem aviso, o cartão da rede pode continuar visível. Nesse caso, toca em **Parar** no próprio cartão.

## 0.4.0 (compilação 31)

Melhorias de Gustavo Encarnação.

- A ficha da antena permite tirar uma fotografia na app, escolher uma da galeria ou abrir uma imagem dos Ficheiros. Podes rever a imagem antes de a enviar.
- No Modo carro, podes escolher uma antena para abrir o percurso no Mapas e configurar os testes do widget de velocidade para a viagem. A autorização para testar com o iPhone bloqueado termina ao sair do Modo carro.
- A rede na Dynamic Island e no ecrã bloqueado pode ser desligada com o botão Parar. As mudanças de cartão atualizam o operador apresentado.
- O mapa mostra os totais de quatro algarismos numa linha e apresenta os setores LTE de acordo com os filtros. As moradas das antenas vizinhas têm mais espaço.
- A ficha da antena combina as células do servidor e da base offline sem repetir os identificadores 4G. As distâncias acompanham o GPS durante a atualização da lista.
- O teste de velocidade deteta mudanças de ligação e de cartão, rejeita envios incompletos e mantém a posição da medição para o cartão de partilha. Em Wi-Fi, o cartão dá mais espaço aos gráficos.
- A Comunidade recupera melhor de falhas de ligação e distingue a localidade do distrito na classificação regional.
- Os acertos do consumo de dados preservam o tráfego registado pela app. A estimativa por SIM evita atribuir a um cartão o tráfego de outro.

## 0.3.0 (compilação 21)

Melhorias de Gustavo Encarnação.

- Em Dados móveis, cada um dos 12 ciclos mostra uma estimativa para o SIM 1 e o SIM 2. Com um único SIM, a estimativa inclui as pausas entre leituras compatíveis do mesmo cartão. O consumo que não é possível distinguir fica em «Por atribuir». O histórico, o plafond e os avisos mantêm o total dos dois cartões.
- As Definições explicam como escolher a rede de cada SIM e indicam que a amigo usa a rede da Vodafone.
- O contador de Dados móveis fica disponível apenas nas Definições.
- Os pedidos móveis da própria app ajudam a confirmar o consumo mínimo de cada cartão, sem voltar a somar os dados já contabilizados pelo iPhone.
- O cartão de partilha do teste de velocidade deixa mais espaço entre os títulos das medições.

## 0.3.0 (compilação 17)

Integração de Gustavo Encarnação sobre a versão 0.3.0 de Luis Baker.

- O contador de dados móveis mantém o histórico local dos últimos 12 ciclos, os acertos da operadora, o dia de renovação e os avisos por GB ou percentagem. Está disponível nas oito línguas da app.
- A Dynamic Island acompanha a identificação do operador mesmo quando o cartão de dados muda sem mudar de tecnologia. A app reutiliza a atividade ao reabrir.
- O modo Automático continua a distinguir as escolhas manuais das leituras da rede. Uma resposta tardia de outro cartão deixa de poder substituir a identificação atual.
- O mapa pede os setores ao aproximar e permite repetir um pedido que tenha falhado sem voltar a descarregar as antenas da mesma zona.

## 0.3.0 (compilação 16)

### Novidades

- **Imagem de partilha nova**, escura: download e upload com a curva do teste e uma barra de gradiente até 2 Gbps; a antena provável com bússola, distância, morada e bandas; latência, variação e pico; local com o distrito («Marco de Canaveses, distrito do Porto»), data, iPhone e servidor.
- **Texto de partilha** que segue com a imagem (e «Copiar texto» no menu): velocidades, operador e rede, local e hashtags.
- **Mapa**: estilo normal por omissão (era híbrido); afastado, mostra todas as antenas do país em bolhas em vez de pedir para aproximar; setores de cada antena (`GET /api/setores`) em traços na cor do operador com um ponto na ponta, tracejados quando estimados; ícone com anel grosso, dividido em cima e em baixo nas antenas partilhadas.
- **Rede na Dynamic Island** (Definições › Dynamic Island, desligada de origem): ao sair da app, a ilha mostra o operador e a rede, sem som nem vibração. Atualiza com as mudanças significativas de local; uma troca só aparece depois de se manter 30 s; fica em pausa no Modo carro. Pede a localização «Sempre» só quando se liga.
- **Modo carro** com Liquid Glass a sério e o logótipo do operador na barra de cima.
- Cor da app passa de terracota a azul.

### Correções

- Teste de velocidade: os testes em 5G NSA iam para a comunidade como 5G, e o servidor podia contá-los como 5G SA. Agora vão como 4G, tal como no Android; só o 5G SA vai como 5G.
- Operador do SIM: escolher «Automático» depois de um operador manual não funcionava, a app voltava sempre ao operador escolhido à mão.
- Teste de velocidade: a imagem de partilha podia mostrar o endereço do servidor e «Manual». A opção de escrever um servidor à mão saiu; só ficam os servidores da lista da app.
- Mapa: abria em satélite e, afastado, não mostrava antenas («Aproxima para ver as antenas»). Os setores só apareciam muito perto.
- Modo carro: os cartões tinham um véu branco por cima do vidro e o operador aparecia em texto em vez do logótipo.
- Imagem de partilha: o pico de download partia-se em duas linhas e o endereço do site ficava por cima do servidor.
- Português: várias expressões corrigidas (ver Traduções).

### Traduções

- A app e os widgets estão em oito línguas: inglês, chinês simplificado, hindi, espanhol, árabe, francês, bengali e português. A língua segue a escolhida nas Definições do iPhone; sem correspondência, a app abre em inglês.
- Distâncias, alturas, velocidades, percentagens, datas e pausas usam os formatos de cada língua.
- Correções ao português: «Ajustes» passa a «Definições», «Direções»/«Obter direções» passam a «Itinerário»/«Obter itinerário», «Não deu para enviar» passa a «Não foi possível enviar», «Ativa o GPS para widgets» passa a «Ativa a localização para os widgets», «speedtests» passa a «testes de velocidade» e «foto» passa a «fotografia» no pedido de acesso à câmara.
- `Tests/verificar_traducoes.py` verifica os catálogos e corre no fim de `Tests/verificar.sh`.

### Por verificar num iPhone verdadeiro

A compilação e os testes passam no GitHub Actions (Xcode 26.6, Simulador iOS 26.5), e as capturas
foram vistas, mas o Simulador não tem rede móvel nem Dynamic Island a sério. Antes de enviar:

- Ligar «Mostrar a rede na Dynamic Island», sair da app e andar uns quilómetros: a ilha deve mostrar o operador e a rede e mudar ao trocar de 4G para 5G.
- Fazer um teste em rede móvel e partilhar: a imagem deve trazer a antena e as curvas, e o texto deve ir junto (WhatsApp, Mensagens, X).
- No mapa, aproximar até ~3 km: devem aparecer os traços dos setores.
- Compilar no Xcode 27 (o CI usa o 26.6 com as ações do iOS 27 substituídas por versões vazias).

## 0.2.0 (compilação 15)

Alterações de Gustavo Encarnação.

- Podes escrever o número de testes de velocidade, de 1 a 999, em Velocidade, no Modo carro e na configuração do widget no iOS 27.
- A app mostra a duração estimada, inclui as pausas entre medições e avisa sobre o consumo de dados e bateria em séries longas.
- O histórico local guarda até 999 resultados.

## 0.2.0 (compilação 14)

Alterações de Gustavo Encarnação.

- Nova legenda no Mapa e no Modo carro. No Mapa, cada cor identifica um operador e as torres partilhadas combinam várias cores. No Modo carro, as torres partilhadas aparecem a roxo e o contorno verde indica a antena provável, estimada por GPS e pela tecnologia de rede.
- O pedido de acesso à localização explica como funciona o Modo carro e quando os testes móveis enviam a localização para o mapa da comunidade.

## 0.2.0 (compilação 13) — validação local

Alterações de Gustavo Encarnação.

- Modo carro com bússola separada dos cartões em ambas as orientações, servidor e séries com número e intervalo configuráveis.
- Rede e widgets com torres próximas do operador, por distância. O widget grande mostra até cinco torres.
- Testes no widget, cancelamento da série inteira, repetição, resultados durante as pausas, cartões para partilhar e guardar nas Fotografias.
- Lista de 31 servidores com operador, localidade e zona. Ajustes à deteção de mudanças de rede e aos erros de transferência.
- Tema aplicado à janela, logótipos compactos e atualização da base offline ao abrir a app ou por pedido.

## 0.2.0 (build 2) — dezembro de 2026

### Novidades (texto para o campo "Novidades nesta versão" da App Store)

- Novo Modo carro: mapa a seguir o carro, com o trajeto e as antenas à volta. Mostra a antena provável
  do teu operador, com a distância e a direção, a tecnologia da rede em grande e cada troca entre
  5G SA, 5G NSA e 4G.
- Dynamic Island e ecrã bloqueado: no Modo carro, a tecnologia, a última troca de rede, a antena
  provável e o teste de velocidade ao vivo aparecem na Dynamic Island, também com o ecrã bloqueado.
- Testes de velocidade em série no Modo carro, com intervalo à escolha.
- Teste de velocidade: agora podes escolher o servidor (automático ou um servidor da lista, agrupada
  por operador).
- Correção: o teste de velocidade era cancelado logo no início na rede móvel.
- Correção: vários servidores de teste falhavam por causa do certificado; a lista é agora a mesma da
  app Android.
- Quando o teste falha, a mensagem diz o motivo.

### Notas para a revisão da Apple (App Review Information › Notes)

> The app uses the "location" background mode only in Car Mode (Network tab › car button), and only while
> Car Mode is on. It holds a CLBackgroundActivitySession with When-In-Use authorization so that, with
> the screen locked, the Live Activity keeps showing the nearest mobile-network tower of the user's
> operator (distance and direction) and the current network technology (4G / 5G NSA / 5G SA). Leaving
> Car Mode ends the session, the location updates and the Live Activity. No location is collected in
> the background otherwise. A speed test result (with the phone's position) is sent to
> portugaltowers.eu only for tests on 4G/5G, to build the community coverage and regional rankings.

### Para quem compila

- Escolher a Team nos **dois** alvos: `PortugalTowers` e `PortugalTowersWidgets` (nova extensão da
  Live Activity, Bundle ID `com.bakertelekom.portugaltowers.widgets`).
- Nova capacidade: Background Modes › Location updates (já está no `Config/Info.plist`).
- `Config/Secrets.xcconfig` com `PT_APP_SECRET`: sem ele a app compila, mas os testes de velocidade
  não são enviados para o site (erro 401).
- Antes de cada novo envio para a App Store, subir o Build (`CURRENT_PROJECT_VERSION`) nos dois alvos.

## 0.1.0 (build 1)

- Primeira versão: antenas próximas, mapa, ficha de cada antena, comunidade, teste de velocidade.
