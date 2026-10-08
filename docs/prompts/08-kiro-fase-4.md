# Prompt 08 · Kiro · Fase 4 (orquestra)

Rodar depois de terminar a Fase 3.3. Sessão nova com `kiro-cli chat --trust-all-tools`, repositório no `main` e limpo. A fase é grande e deve levar mais de uma sessão. Para continuar, use o prompt 02.

```
Vamos fazer a Fase 4 do Notchestra, a orquestra. É a fase mais importante do produto.

Leia AGENTS.md, .kiro/steering/, docs/ORQUESTRA.md (especificação completa), docs/ARQUITETURA.md, docs/ROADMAP.md e o fim de docs/PROGRESSO.md.

Ordem de trabalho, um commit por passo
1. Variantes de modelo. Entradas claude-opus, claude-sonnet e claude-haiku no agents.json padrão (claude com --model). Confira com --help se kiro-cli e agy aceitam escolher modelo por chamada. Se aceitarem, crie variantes. Se não, registre em docs/decisoes/.
2. Partitura e maestro. Tipos Score e ScoreTask, template de prompt do maestro, parser do bloco NOTCHESTRA_SCORE com nova tentativa, validação (ids únicos, dependências existem, sem ciclo). Agente falso de planejamento em Tests/Fixtures.
3. Roteador. RoutingPolicy em routing.json (padrão sensato, editável), decisão por kind e complexity, revisor de outra família, agentes indisponíveis ou com cota alta (UsageSnapshot da Fase 3.3) são pulados, limite por agente, motivo em texto. Testes cobrindo cada regra.
4. Aprovação. ApprovalRequest genérico no núcleo (pedido, opções, quem respondeu, quando) e edição do plano antes de aprovar (trocar agente, editar, remover, adicionar). Nada de Discord ainda.
5. Worktrees. Gerente de git worktree: branch de integração, worktree por tarefa a partir da integração, merge da tarefa aprovada, detecção de conflito, limpeza. Testes num repositório temporário.
6. Agendador. Grafo de dependências, até N tarefas em paralelo, limite por agente, review-loop dentro do worktree de cada tarefa, merge na ordem, tarefa de resolver conflito, pausa parcial quando uma tarefa falha e decisão do usuário (outro agente, pular, cancelar). Eventos OrchestraEvent para a UI. Testes só com agentes falsos, incluindo duas tarefas rodando ao mesmo tempo.
7. Revisão final do maestro sobre o diff da integração e até 2 ondas de correção.
8. Persistência e CLI. Orquestrações em Application Support/Notchestra/orchestras/, cada tarefa ligada à sua execução no RunStore. `notchestra orchestrate --task ... --dir . [--auto-approve] [--parallel N]`, `notchestra orchestras list|show`.
9. Saída ao vivo. Formato `stream-json` no OutputSpec, com linhas de exibição tipadas (texto, ferramenta, comando, erro) e resultado tirado do evento `result`. Claude com `--output-format stream-json --verbose` no agents.json padrão. Confira com --help se agy aceita stream-json e registre em docs/decisoes/. Campos opcionais `role` e `why` no ScoreTask e no prompt do maestro. Agente falso que imprime eventos stream-json.
10. Palco e partitura. Na sidebar, "Orquestras". Seletor Palco | Partitura no cabeçalho (seção Tela do ORQUESTRA.md). Palco com faixa do maestro, grade de tiles com log ao vivo, medidor, estados e expansão para o detalhe da execução. Partitura com grafo de cartões por coluna de profundidade e linhas de dependência. Cabeçalho com progresso, tarefas rodando, tempo, Pausar e Cancelar. No compositor, um seletor "Execução simples ou Orquestra". Referência visual em docs/design/canvas/Palco.dc.html (e no canvas "Notchestra · Direção visual").
11. Aprovação na tela e na ilha. Modo aprovação da partitura (editável, com o motivo do roteador). Na ilha, "Plano pronto · N tarefas" com Aprovar e Ver, progresso "Orquestra 4/7 · Kiro T3" e resultado final.

Regras
- Lógica testável no NotchestraCore. A UI só desenha e encaminha. Use o visual atual, com as cores de canal que já existem. A identidade visual completa vem depois.
- Testes nunca chamam IA real. Antes de declarar o passo 6 pronto, rode uma orquestra real pequena (2 a 3 tarefas) em ~/Projetos/notchestra-teste e registre o resultado.
- scripts/test.sh e scripts/build-app.sh verdes a cada passo. Snapshots em docs/screens/fase-4/.
- Nada travado por mais de 15 minutos. Comandos de teste manual sempre com limite de tempo.
- Ao parar uma sessão, atualize docs/PROGRESSO.md antes de qualquer outra coisa.

Ao final, roteiro do que eu preciso conferir na tela no PROGRESSO.md.
```
