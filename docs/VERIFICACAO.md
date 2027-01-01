# Verificar uma versão no iPhone

Lista para testar à mão antes de enviar uma versão para a App Store.

## Rede e operador

- Em **Rede**, confirmar o operador de cada cartão SIM. Escolher «Automático» deve mostrar o operador detetado, entre parênteses.
- Trocar de cartão de dados (por exemplo, ativar outro eSIM) e confirmar que o operador detetado muda.
- Com dois cartões, mudar de operador durante a pausa de uma série. Verificar que o widget de antenas acompanha a seleção e que uma linha de dados desconhecida nunca é atribuída automaticamente ao SIM 1.
- Puxar a lista para atualizar enquanto a posição GPS muda alguns metros. Confirmar que a pesquisa termina e as distâncias correspondem à posição mais recente.
- Retirar a permissão de localização durante uma pesquisa. Confirmar que a lista, o widget e a classificação regional deixam de apresentar a posição anterior. Voltar a autorizar e conferir as novas distâncias.

## Rede na Dynamic Island

- Ativar **Definições → Mostrar a rede na Dynamic Island** e sair da app. Manter a Dynamic Island premida, tocar em **Parar** e confirmar que a atividade desaparece.
- Reabrir a app e confirmar nas Definições que a opção está desligada. Sair novamente e confirmar que a atividade não reaparece.
- Repetir com **Parar** no ecrã bloqueado e, em separado, com a opção de dispensar a atividade do iOS. Verificar que o acompanhamento da rede termina em ambos os casos.
- Com a opção ligada, entrar e sair do Modo carro. Confirmar que a atividade da viagem substitui temporariamente a da rede e que a preferência se mantém ligada.
- Com a atividade visível, voltar à app e arrastar o cartão do Portugal Towers para cima no seletor de apps. Verificar a Dynamic Island e o ecrã bloqueado sem reabrir a app. Repetir a partir do Modo carro.
- Repetir após deixar a app em segundo plano durante pelo menos 20 segundos. O iOS pode terminar o processo sem aviso. Se a atividade de rede ficar visível, tocar em **Parar** sem abrir a app, confirmar que desaparece e que a preferência fica desligada na próxima abertura.

## Mapa

- Com o mapa afastado, as antenas próximas juntam-se numa bolha com o número. Tocar numa bolha aproxima o mapa.
- Com o mapa perto, cada antena tem o seu ícone. As antenas partilhadas têm o anel dividido pelas cores dos operadores.
- Abrir a **Legenda** na vertical e na horizontal.
- Aproximar uma área com setores LTE e filtrar só por 5G. Verificar que os traços desaparecem. Voltar a incluir o 4G e confirmar que regressam.
- Com a base offline atualizada, abrir a torre 5103. Comparar as células com a ficha do servidor e confirmar que os identificadores locais de 4G não aparecem em duplicado.

## Comunidade

- Abrir a Comunidade, sair antes de terminar o carregamento e voltar. Confirmar que as secções acabam de carregar e que uma falha parcial permite consultar as restantes.
- Comparar o total de torres no mapa com a contagem do widget. Uma torre com células de dois operadores só deve contar uma vez no total nacional.

## Fotografias de antenas

- Abrir a ficha de uma antena a partir da Rede e do Mapa. Confirmar que **Fotografar** e **Adicionar** mostram **Fotografia via app**, **Galeria** e **Ficheiros**.
- Num iPhone, permitir o acesso à câmara e tirar uma fotografia. Cancelar a captura e a pré-visualização em separado. Confirmar que nada é enviado.
- Recusar o acesso à câmara e confirmar que é possível abrir as Definições ou continuar com as outras duas opções.
- Selecionar uma imagem da Galeria e outra de Ficheiros, incluindo uma do iCloud Drive. Verificar a orientação e o número da antena. Cancelar e voltar a escolher a mesma fotografia.
- Usar uma imagem de teste num ambiente de testes. Confirmar que o envio só começa ao tocar em **Enviar fotografia**, que se pode repetir após falha e que a fotografia enviada fica a aguardar aprovação.

## Modo carro

- Abrir o modo carro em **Rede**: aparecem as antenas do operador de dados, as mudanças de tecnologia, o percurso e a atividade em direto.
- As antenas partilhadas aparecem a roxo; o contorno verde marca a antena provável.
- Sair do modo carro termina a sessão de GPS e as medições iniciadas durante a viagem.

## CarPlay

Fazer os testes que exigem interação com o carro estacionado. Em andamento, pedir a um passageiro que observe o painel.

- Para testar no Mac com o Xcode 27, ligar o iPhone desbloqueado por USB. Abrir **Xcode → Open Developer Tool → Device Hub**, selecionar o iPhone e escolher **Device → CarPlay Simulator**. Aguardar o estado **Connected**.
- No iPhone, em **Definições → Geral → CarPlay → o teu carro → Widgets**, procurar **Portugal Towers** e adicionar **Velocidade** e **Antenas próximas**. A interação no CarPlay exige ecrã tátil.
- Abrir **Rede → Modo carro**. Verificar no painel do CarPlay a rede móvel e, quando há GPS e dados do operador, a distância à antena provável.
- Em **Modo carro → CarPlay**, selecionar uma antena do operador. Confirmar que o Mapas da Apple abre o itinerário para esse destino. Uma mudança da antena provável deve manter o destino escolhido.
- Com o iPhone bloqueado e sem autorização para a viagem, verificar que o widget não inicia um teste sem autenticação. Ativar **Testes com o iPhone bloqueado** antes da partida. Um teste pode gastar dados móveis.
- Com o carro parado, escolher no iPhone **Número de testes**, **Intervalo** e **Servidor**. No widget pequeno **Velocidade**, verificar se × percorre 1, 2, 3, 5 e 10 e se o temporizador percorre 15, 30, 60, 120 e 300 segundos. A pausa só se aplica às séries. Mudar um valor deve atualizar o iPhone sem iniciar testes.
- Com a autorização ativa, iniciar um teste pelo widget, observar o progresso e confirmar o resultado na app. Numa série, verificar a confirmação e usar **Parar**. A viagem deve continuar ativa.
- Sair do Modo carro e voltar a entrar. A autorização deve estar desligada, e uma confirmação da viagem anterior deve ser inválida.
- A configuração de desenvolvimento PT_CARPLAY inclui a pré-visualização do mapa e dos controlos estacionários. Requer um perfil de navegação CarPlay autorizado pela Apple para correr no iPhone. Para gerar a configuração local, executar `python3 Tools/CarPlay/preparar.py` antes de compilar. A versão do TestFlight usa a configuração normal, com os widgets e as atividades em direto.

## Velocidade

- Escolher um servidor da lista ou o automático.
- Numa série, escolher de 1 a 999 testes, com uma pausa até 5 minutos. Confirmar a duração e o consumo de dados antes de começar.
- Parar durante a pausa guarda os testes já concluídos.
- Um teste em Wi-Fi fica só no iPhone e não vai para a comunidade.
- Abrir a confirmação de um teste em Wi-Fi e desligar o Wi-Fi antes de aceitar. Verificar que a app não começa a consumir dados móveis sem uma nova escolha.
- No fim de um teste, mudar de local antes de abrir o cartão de partilha. A antena provável deve corresponder ao local da medição.

## Definições

- Verificar o tema e a atualização da base offline. A app verifica a base quando volta ao primeiro plano e não a transfere durante um teste.
- Em **Dados móveis**, fazer um acerto e depois retirá-lo. Confirmar que o consumo registado pela app se mantém e que o aviso respeita o total final do ciclo.

## Widgets

- Os três widgets mostram os mesmos dados que a app.
- No widget de velocidade, no iOS 27, manter premido e escolher **Editar widget** para configurar a série. Confirmar no widget antes de começar uma série ou um teste em Wi-Fi. No iOS 26 há só testes rápidos, de uma ou duas repetições. O sistema pode interromper um teste em segundo plano.
- No widget de proximidade, autorizar a localização para os widgets e tocar em **Atualizar**. O tamanho grande mostra até cinco antenas, por distância. A extensão guarda os identificadores das antenas e as distâncias, nunca as coordenadas do iPhone.

## Línguas

- Mudar a língua da app em *Definições › Portugal Towers › Idioma*, ou no Xcode em *Run › Options › App Language*.
- Em árabe, o ecrã fica espelhado (da direita para a esquerda); a bússola e o velocímetro devem continuar legíveis.

## Testes no Mac

- Correr `bash Tests/verificar.sh` na raiz do projeto. Os testes não enviam nada para a comunidade.
- Para verificar também a leitura dos serviços públicos, correr `PT_TEST_PUBLIC_API=1 bash Tests/verificar.sh`. A consulta do mapa usa uma área fixa em Lisboa. Os envios de resultados continuam simulados.
