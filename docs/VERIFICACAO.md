# Verificar uma versão no iPhone

Lista para testar à mão antes de enviar uma versão para a App Store.

## Rede e operador

- Em **Rede**, confirmar o operador de cada cartão SIM. Escolher «Automático» deve mostrar o operador detetado, entre parênteses.
- Trocar de cartão de dados (por exemplo, ativar outro eSIM) e confirmar que o operador detetado muda.

## Mapa

- Com o mapa afastado, as antenas próximas juntam-se numa bolha com o número. Tocar numa bolha aproxima o mapa.
- Com o mapa perto, cada antena tem o seu ícone. As antenas partilhadas têm o anel dividido pelas cores dos operadores.
- Abrir a **Legenda** na vertical e na horizontal.

## Modo carro

- Abrir o modo carro em **Rede**: aparecem as antenas do operador de dados, as mudanças de tecnologia, o percurso e a atividade em direto.
- As antenas partilhadas aparecem a roxo; o contorno verde marca a antena provável.
- Sair do modo carro termina a sessão de GPS e as medições iniciadas durante a viagem.

## Velocidade

- Escolher um servidor da lista ou o automático.
- Numa série, escolher de 1 a 999 testes, com uma pausa até 5 minutos. Confirmar a duração e o consumo de dados antes de começar.
- Parar durante a pausa guarda os testes já concluídos.
- Um teste em Wi-Fi fica só no iPhone e não vai para a comunidade.

## Definições

- Verificar o tema e a atualização da base offline. A app verifica a base quando volta ao primeiro plano e não a transfere durante um teste.

## Widgets

- Os três widgets mostram os mesmos dados que a app.
- No widget de velocidade, no iOS 27, manter premido e escolher **Editar widget** para configurar a série. Confirmar no widget antes de começar uma série ou um teste em Wi-Fi. No iOS 26 há só testes rápidos, de uma ou duas repetições. O sistema pode interromper um teste em segundo plano.
- No widget de proximidade, autorizar a localização para os widgets e tocar em **Atualizar**. O tamanho grande mostra até cinco antenas, por distância. A extensão guarda os identificadores das antenas e as distâncias, nunca as coordenadas do iPhone.

## Línguas

- Mudar a língua da app em *Definições › Portugal Towers › Idioma*, ou no Xcode em *Run › Options › App Language*.
- Em árabe, o ecrã fica espelhado (da direita para a esquerda); a bússola e o velocímetro devem continuar legíveis.

## Testes no Mac

- Correr `bash Tests/verificar.sh` na raiz do projeto. Os testes não enviam nada para a comunidade.
