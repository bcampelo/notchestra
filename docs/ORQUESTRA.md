# Orquestra (Fase 4)

Você dá um pedido grande. O maestro divide em tarefas, escolhe o melhor agente e modelo para cada uma, você aprova o plano, as tarefas rodam em paralelo com revisão automática e, no fim, o maestro confere o resultado inteiro contra o pedido.

## Fluxo

```
pedido ─► maestro planeja ─► roteador escolhe agentes ─► você aprova (janela ou ilha)
                                                              │
        ┌─────────────────────────────────────────────────────┘
        ▼
  agendador ─► tarefas sem dependência rodam em paralelo, cada uma em seu worktree
        │        cada tarefa = review-loop (executor + revisor diferente)
        ▼
  merge de cada tarefa aprovada no branch de integração, na ordem das dependências
        ▼
  revisão final do maestro sobre o diff inteiro ─► aprovado, ou nova onda de correções
```

## Conceitos

- **Partitura (`Score`).** O plano. Lista de tarefas com `id`, `title`, `description`, `criteria`, `dependsOn`, `kind` (code, tests, ui, docs, research, refactor), `complexity` (1 a 3), arquivos prováveis, executor e revisor atribuídos e o motivo da escolha.
- **Maestro.** Um agente de planejamento, por padrão Claude Opus. Recebe o pedido, a árvore do projeto e o README/AGENTS.md e devolve a partitura num bloco `<<<NOTCHESTRA_SCORE ... NOTCHESTRA_SCORE>>>`, com nova tentativa se o formato vier errado, igual ao veredito. Para cada tarefa o maestro também escreve `role` (rótulo curto do músico, como "Testes", "UI" ou "API"), sugere o agente já com o modelo (`claude-sonnet`, `gemini-flash`) em `agent` e explica a escolha numa frase em `why`. Os três campos são opcionais e aparecem no palco e no modo aprovação.
- **Roteador.** Decide executor e revisor de cada tarefa. Usa a sugestão do maestro, mas quem decide é a política em `routing.json`, editável pelo usuário. Regras.
  - Por `kind` e `complexity`, uma lista de agentes em ordem de preferência.
  - Revisor sempre diferente do executor, de preferência de outra família de modelo.
  - Pula agente não instalado, que falhou no último teste ou com cota acima do limite (dados da Fase 3.3).
  - Limite de execuções simultâneas por agente.
  - Toda decisão guarda o motivo em texto, que aparece na tela.
- **Variantes de modelo.** O agents.json passa a ter entradas por modelo, por exemplo `claude-opus`, `claude-sonnet` e `claude-haiku` (mesmo executável com `--model`). Para Kiro e agy, usar a flag de modelo da CLI se existir. Conferir com `--help`.
- **Aprovação do plano.** Um `ApprovalRequest` genérico no núcleo, respondido por qualquer canal. Agora pela janela e pela ilha. Na Fase 3.5 entram Discord e celular sem mudar o núcleo. Antes de aprovar dá para trocar agente, editar texto e critérios, remover ou adicionar tarefa.

## Execução em paralelo

- Branch de integração `notchestra/orq-<id>` criado a partir do commit atual.
- Cada tarefa roda num `git worktree` próprio, num branch `notchestra/orq-<id>/t<n>` criado a partir da integração no momento em que a tarefa começa. Dependências já mescladas estão incluídas.
- Dentro do worktree roda o review-loop que já existe.
- Tarefa aprovada é mesclada na integração. Conflito de merge vira uma tarefa de "resolver conflito" para um agente forte. Se ela também falhar, a orquestra pausa e pede decisão.
- Máximo de tarefas simultâneas configurável (padrão 3), respeitando o limite por agente.
- Worktrees são removidos ao fim. O usuário recebe o branch de integração para revisar e mesclar no main. A orquestra nunca toca no main.

## Falhas

- Tarefa sem aprovação após o máximo de rodadas pausa só aquela parte do grafo e pede decisão: tentar de novo com outro agente, pular ou cancelar tudo. As outras tarefas independentes continuam.
- Cancelar para tudo, mata os agentes e mantém os branches para inspeção.

## Revisão final

O maestro recebe o pedido original e o diff completo da integração e devolve um veredito. Se reprovar, as issues viram uma nova onda de tarefas (no máximo 2 ondas extras). Depois disso, termina como "sem aprovação" e pede decisão.

## Tela

A orquestra tem duas vistas no mesmo cabeçalho, com um seletor `Palco | Partitura`. Durante a execução abre no Palco. No modo aprovação abre na Partitura.

### Palco (padrão durante a execução)

Ver cada agente trabalhando ao mesmo tempo, como músicos no palco.

- **Faixa do maestro.** No topo. Mascote no estado atual (planejando, regendo, revisão final), última linha do maestro, progresso `4/7`, onda, tempo, quanto de cota esta orquestra já gastou por agente. Pausar e Cancelar ficam no cabeçalho, ao lado do seletor.
- **Estantes.** Grade com um tile por tarefa ativa. Ordem: precisa de decisão, rodando, revisando, esperando dependência. De 2 a 3 colunas conforme a largura.
- **Tile.** Cabeçalho com LED na cor do canal, rótulo serigrafado `T3 · TESTES`, agente e modelo (`claude-sonnet`), pill de estado (`EXECUTANDO`, `REVISANDO`, `R2/3`) e tempo. Corpo com as últimas 10 a 14 linhas do log ao vivo em SF Mono, já formatadas (texto do agente, `✎ Edit caminho`, `$ comando`, erro em vermelho). Rodapé com medidor de canal guiado pelas linhas por segundo, arquivos tocados com +/− e pips de rodada.
- **Revisão.** Quando o revisor entra, o tile mostra os dois LEDs (executor e revisor) e o log troca para o revisor. Uma aba pequena no tile volta para o log do executor.
- **Estados do tile.** Esperando dependência (esmaecido, "espera T1"). Precisa de decisão (contorno âmbar com os botões Outro agente, Pular e Ver). Falhou (contorno vermelho). Aprovado e mesclado (contorno verde por 2 s, depois desce para a faixa "Concluídas" no rodapé, com um chip por tarefa).
- **Abrir.** Clique ou Enter no tile expande para o detalhe da execução que já existe (terminal com abas, diff, veredito), crescendo a partir do tile com o spring `entrada`. Esc volta ao palco. ⌘1 a ⌘9 focam os tiles.
- **Desempenho.** Cada tile guarda só as últimas linhas num buffer circular. A UI atualiza no máximo 10 vezes por segundo. O log completo continua no RunStore.

### Partitura

- Grafo de cartões em colunas por profundidade de dependência, com linhas ligando as tarefas. Cada cartão mostra título, `role`, agente (cor do canal, LED), modelo, rodada, estado e veredito. Clique abre o detalhe da execução.
- **Modo aprovação.** A mesma partitura editável, com o `why` do maestro e o motivo do roteador em cada cartão, e o botão Aprovar.

### Ilha

"Plano pronto · 7 tarefas" com Aprovar e Ver. Durante a execução, a ilha compacta mostra um LED por agente ativo (até 4) e `4/7`. No hover, a lista dos agentes ativos com a última ação de cada um em uma linha ("Claude T5 · $ swift test"). No fim, o resultado.

## Saída ao vivo

Hoje `claude` e `agy` rodam com `--output-format json`, que só imprime no fim. Sem mudar isso o palco fica vazio enquanto eles trabalham.

- Novo formato de saída `stream-json` no `OutputSpec`. Cada linha do stdout é um evento JSON. O núcleo transforma cada evento numa linha de exibição com tipo (texto, ferramenta, comando, erro). O resultado final sai do último evento do tipo `result`, e `textPath`, `errorPath` e `permissionDenialsPath` valem para esse evento.
- **Claude.** `-p {prompt} --output-format stream-json --verbose` (no modo `-p` o stream exige `--verbose`). Eventos `assistant` com blocos `text` e `tool_use` (nome da ferramenta e um resumo do input), `user` com `tool_result` (mostrar só quando der erro) e `result` no fim.
- **agy.** Conferir com `--help` se aceita `stream-json`. Se não aceitar, continua em `json` e o tile mostra "sem log ao vivo" com o tempo correndo. Registrar em `docs/decisoes/`.
- **Codex.** O texto do `codex exec` já sai aos poucos. `--json` (eventos em JSONL) fica como melhoria.
- **Kiro.** O texto já sai aos poucos.
- Testes com um agente falso que imprime um arquivo de eventos `stream-json` de exemplo em `Tests/Fixtures/`.

## Depois

- O maestro pedir uma tarefa nova no meio da execução ("Maestro quer adicionar T8 · Testes de integração · claude-haiku"), como um `ApprovalRequest` com Aprovar e Negar. Hoje tarefas novas só entram nas ondas de correção.
