# Prompt 09 · Kiro · Palco da orquestra e Fase 3.4 (identidade visual)

Especificação dos passos rodados pelo `scripts/autopilot-noite.sh`. Cada passo é uma execução do Notchestra: o Kiro implementa e o Claude revisa, até 3 rodadas. Se um passo não for aprovado, o script para.

## O que faltou da Fase 4

O prompt 08 tinha 11 passos. A sessão da Fase 4 fez a partitura e a aprovação, mas não fez a saída ao vivo (passo 9 do prompt 08) nem o Palco (parte do passo 10). Os passos 1 e 2 abaixo fecham isso. A especificação completa está em `docs/ORQUESTRA.md`, seções "Tela" e "Saída ao vivo".

## Regras para todos os passos

- Antes de começar, leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md, este arquivo, o fim de docs/PROGRESSO.md e o git log.
- Faça só o passo pedido. Nada dos passos seguintes.
- Lógica testável fica no NotchestraCore, com testes. A UI só desenha e encaminha.
- Testes nunca chamam IA real. Uma chamada real curta é permitida para conferir formato de CLI, sempre com limite de tempo.
- `scripts/test.sh` e `scripts/build-app.sh` verdes no fim do passo.
- Snapshots do passo nos modos claro e escuro, gerados com `scripts/snapshots.sh`. Fase 4 em `docs/screens/fase-4/`, Fase 3.4 em `docs/screens/fase-3-4/`. Abra os PNGs e compare com o canvas indicado em `docs/design/canvas/` antes de terminar.
- Não altere `scripts/dev-agents.json` nem `scripts/autopilot-noite.sh`. O autopilot depende deles como estão.
- Não altere o agents.json do Breno em Application Support. Mudanças de configuração vão para `examples/agents.json`, e o que o Breno precisa copiar vai para o PROGRESSO.
- Nada travado por mais de 15 minutos.
- No fim, uma entrada curta em docs/PROGRESSO.md (feito, decisões, não verificado, o que conferir na tela) e commit de tudo, sem trailer de co-autoria. Não faça push.

## Passo 1 · Saída ao vivo

Seção "Saída ao vivo" do ORQUESTRA.md.

- Formato `stream-json` no `OutputSpec`. Cada linha do stdout é um evento JSON que vira uma linha de exibição tipada (texto, ferramenta, comando, erro). O resultado sai do último evento `result`, e `textPath`, `errorPath` e `permissionDenialsPath` valem para esse evento. Linha que não é JSON vira texto, sem quebrar a execução.
- Claude. `-p {prompt} --output-format stream-json --verbose`. Eventos `assistant` com blocos `text` e `tool_use` (nome da ferramenta e resumo do input, como `✎ Edit Sources/A.swift` e `$ swift test`), `user` com `tool_result` só quando for erro, `result` no fim. Confira com `claude --help` e uma chamada real curta.
- Entradas Claude de `examples/agents.json` passam para stream-json, mantendo os argumentos do ADR 0008.
- agy. Confira com `--help` se aceita stream-json. Se não aceitar, continua em json. Registre em `docs/decisoes/`.
- O terminal do detalhe da execução mostra as linhas formatadas, não o JSON cru. O texto bruto continua salvo no RunStore.
- Campos opcionais `role` e `why` no ScoreTask e no prompt do maestro. `role` aparece nos cartões da partitura e `why` no modo aprovação, junto do motivo do roteador.
- Agente falso que imprime um arquivo de eventos stream-json de exemplo em `Tests/Fixtures/`. Testes do parser com evento quebrado, sem `result` e com `is_error`.

## Passo 2 · Palco

Seção "Tela" do ORQUESTRA.md. Canvas `Palco.dc.html`.

- Seletor `Palco | Partitura` no cabeçalho da orquestra. Abre no Palco durante a execução e na Partitura no modo aprovação e no fim.
- Faixa do maestro no topo (estado do maestro, última linha, progresso, onda, tempo). O mascote ainda não existe; use um LED âmbar no lugar dele até o passo 6.
- Estantes. Grade de 2 a 3 colunas com um tile por tarefa ativa, na ordem precisa de decisão, rodando, revisando, esperando dependência.
- Tile com LED na cor do canal, rótulo `T3 · TESTES`, agente e modelo, pill de estado, tempo, últimas 10 a 14 linhas do log em SF Mono, medidor guiado pelas linhas por segundo, arquivos tocados com +/− e pips de rodada.
- Revisão no tile com dois LEDs e o log do revisor, com uma aba pequena para voltar ao executor.
- Estados do tile como no ORQUESTRA.md, incluindo a faixa "Concluídas" com um chip por tarefa.
- Clique ou Enter abre o detalhe da execução. Esc volta. ⌘1 a ⌘9 focam os tiles.
- Ilha com o ponteiro em cima mostra a última ação de cada agente ativo numa linha ("Claude T5 · $ swift test").
- No núcleo, com testes, ficam a ordem dos tiles, o buffer circular de linhas, a taxa de linhas por segundo, a última ação por agente e o limite de 10 atualizações por segundo.
- Demo com log ao vivo falso para os snapshots (palco rodando, revisando, decisão, concluídas).

## Passo 3 · Tokens e componentes (Fase 3.4)

Fonte única é `docs/design/MASTER.md`.

- Tema no app com todos os tokens de cor do MASTER, nos modos escuro e claro (console bege), tipografia (incluindo o rótulo serigrafado), raios, espaçamento e as quatro springs (`entrada`, `resposta`, `troca`, `cascata`) como constantes. "Reduzir movimento" troca tudo por fade de 150 ms.
- Componentes reutilizáveis. LED (aceso com brilho, apagado sem), medidor de canal vertical e horizontal (sobe em 80 ms, desce em 600 ms), barra de limite, pips de rodada, pill de estado, rótulo serigrafado, estilo de painel (brilho interno no escuro, sombra no claro).
- Cor de canal configurável. Campo opcional `color` (hex) no agents.json, com os padrões do MASTER por família ou executável. Seletor de cor na página Agentes.
- Troque as cores soltas do app pelos tokens, sem redesenhar telas ainda.
- Snapshot de uma galeria de componentes, claro e escuro.

## Passo 4 · Janela principal (Fase 3.4)

Canvas `Janela.dc.html`, `JanelaClaro.dc.html`, `Main.dc.html` e `Compositor.dc.html`.

- Aplique o MASTER na sidebar, lista de execuções, detalhe da execução (cabeçalho, linha do tempo de rodadas com pips, terminal, veredito, arquivos, avisos), diff, compositor, Agentes, Ajustes e sessões interativas.
- Modo claro console bege completo. O terminal continua escuro nos dois modos.
- Limites na sidebar com a barra de limite nova.
- Na execução de uma tarefa de orquestra, o caminho e "Abrir pasta" apontam hoje para o worktree, que é apagado no fim. Mostre a pasta do projeto e o branch da tarefa.
- Snapshots de todas essas telas em `docs/screens/fase-3-4/`, claro e escuro, comparados com o canvas.

## Passo 5 · Orquestra no visual novo (Fase 3.4)

Canvas `Palco.dc.html`.

- Palco, Partitura, modo aprovação e painel de decisões com os componentes do passo 3. Tiles e cartões com a borda na cor do canal quando o agente trabalha.
- Snapshots do palco e da partitura nos estados principais, claro e escuro.

## Passo 6 · Mascote e ilha (Fase 3.4)

Seções "Mascote" e "Ilha no notch" do MASTER. Canvas `Notch.dc.html`.

- Mascote maestro em `Shape` ou `Canvas` do SwiftUI, sem imagem, com os cinco estados da tabela do MASTER. A batuta oscila no ritmo da saída do agente, nunca em loop fixo. Parado, fica parado. Com "Reduzir movimento", estático.
- O nome ainda não foi definido. Use "Maestro" numa constante única.
- Ilha nos seis estados do canvas, com o mascote no lugar do LED provisório.
- Mascote também na faixa do maestro do Palco e nos estados vazios (lista vazia, orquestras vazia, palco sem tarefas).
- Estado do mascote derivado do estado da execução no núcleo, com testes.
- Snapshots do mascote em cada estado e da ilha nos seis estados.

## Passo 7 · Movimento (Fase 3.4)

Seções "Teses" e "Movimento" do MASTER.

- Painéis e folhas com `entrada`, crescendo de onde foram chamados. Ilha crescendo do notch.
- Hover com escala 1.02 e borda acesa, seleção e pressionar com `resposta`.
- Troca de execução com `troca`, deslizando na direção da navegação.
- Listas, rodadas e critérios em `cascata` de 30 ms.
- Medidores reagindo como VU à taxa de linhas do agente.
- Nenhuma animação em loop em coisa parada. Toda animação interrompível. "Reduzir movimento" respeitado em todas.
- A curva do medidor (subida e queda) testada no núcleo.
- Snapshots não mostram movimento. Liste no PROGRESSO o que o Breno precisa ver na tela, animação por animação.
