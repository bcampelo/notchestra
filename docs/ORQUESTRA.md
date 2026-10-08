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
- **Maestro.** Um agente de planejamento, por padrão Claude Opus. Recebe o pedido, a árvore do projeto e o README/AGENTS.md e devolve a partitura num bloco `<<<NOTCHESTRA_SCORE ... NOTCHESTRA_SCORE>>>`, com nova tentativa se o formato vier errado, igual ao veredito.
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

- **Partitura.** Grafo de cartões em colunas por profundidade de dependência, com linhas ligando as tarefas. Cada cartão mostra título, agente (cor do canal, LED), modelo, rodada, estado e veredito. Clique abre o detalhe da execução que já existe (terminal, diff, veredito).
- **Modo aprovação.** A mesma partitura editável, com o motivo de cada escolha do roteador e o botão Aprovar.
- **Cabeçalho.** Pedido, progresso (`4/7`), tarefas rodando agora, tempo, cota usada, Pausar e Cancelar.
- **Ilha.** "Plano pronto · 7 tarefas" com Aprovar e Ver. Durante a execução, "Orquestra 4/7 · Kiro T3 · Claude T5". No fim, o resultado.
