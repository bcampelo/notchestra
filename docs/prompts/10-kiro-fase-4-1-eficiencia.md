# Prompt 10 · Kiro · Fase 4.1 (eficiência, custo e tela simples)

Passos 8 a 11 do `scripts/autopilot-noite.sh`, depois dos passos 1 a 7 do prompt 09. As regras do prompt 09 valem aqui, com snapshots em `docs/screens/fase-4-1/`.

## O que o Breno quer

- O maestro e o roteador escolhem, para cada tarefa, o modelo que faz o trabalho bem pelo menor custo. Eficiência primeiro, economia depois. Nunca escolher um modelo mais barato que vai fazer um trabalho mal feito.
- O fluxo fica claro e simples. Ele escreve o pedido, vê o plano com os agentes e o que cada um vai fazer, valida, e só então o maestro divide para os agentes.
- Uma vista de workflow de tudo o que está sendo feito (a Partitura).
- Abrir o terminal de cada agente separado, em janela própria.

## Passo 8 · Roteador por eficiência e custo

- Perfil de modelo no núcleo, editável em `models.json` em Application Support (com padrão embutido e um exemplo em `examples/models.json`). Para cada agente do agents.json, ou variante de modelo, o perfil tem:
  - nível de capacidade de 1 a 3 por tipo de tarefa (code, refactor, tests, ui, docs, research);
  - custo relativo por milhão de tokens de entrada e de saída, numa unidade comum (dólar equivalente; para o Kiro, converta os créditos com uma taxa configurável);
  - velocidade relativa, só para desempate.
  - Padrões sensatos. Opus e Gemini Pro nível 3. Sonnet nível 3 em code e ui, 2 nos outros. Haiku e Gemini Flash nível 1, e 2 em docs e research. Variantes do Kiro com o nível do modelo que usam.
- Decisão do executor. Primeiro filtra os candidatos com nível maior ou igual ao exigido pela tarefa (complexidade e tipo). Entre eles, escolhe o de menor custo estimado. No empate, o de melhor histórico, depois o mais rápido. Nunca escolhe um candidato abaixo do nível só para economizar. Mantém as regras atuais de instalado, cota acima de 80%, falhou no último teste e limite por agente.
- Histórico de resultado. Para cada (agente, tipo, complexidade), guarda aprovações na rodada 1, rodadas usadas e falhas, a partir das orquestras e execuções já registradas. Com pelo menos 3 amostras e menos de 60% de aprovação, o agente passa a contar como um nível abaixo naquele balde. O motivo diz isso.
- O revisor segue a regra de outra família, também pelo nível exigido e depois pelo custo.
- Prompt do maestro. Dividir no menor número de tarefas que ainda paraleliza bem. Cada tarefa autocontida, com os arquivos que vai tocar. Complexidade por uma régua escrita no prompt (1 mecânica e localizada, 2 lógica em poucos arquivos, 3 desenho, decisão ou mudança espalhada). Não criar tarefas tão pequenas que o custo fixo de um agente domine.
- Motivo em texto curto e humano, por exemplo "Sonnet. Dá conta de complexidade 2 e custa 5x menos que Opus." ou "Haiku descartado. Aprovou 2 de 5 em código nível 2."
- `routing.json` continua valendo como lista de permissão e ordem de preferência. O perfil decide entre os permitidos.
- Testes cobrindo filtro por nível, escolha por custo, desempate, rebaixamento pelo histórico e o revisor.
- Robustez da revisão. Hoje um revisor que só roda o build pode reescrever um arquivo de lock (como o Package.resolved) e a revisão inteira falha, mesmo aprovada. A lista de caminhos ignorados (`ignoredPaths`) passa a aceitar arquivos, não só pastas, e o padrão inclui `Package.resolved`, `package-lock.json`, `yarn.lock`, `pnpm-lock.yaml` e `Podfile.lock`. Mudança do revisor só em caminho ignorado não reprova a revisão; aparece como aviso. Testes com o fake-reviewer.sh.
- Erro passageiro do agente. Quando o executor ou o revisor sai com erro de serviço do próprio CLI (por exemplo "dispatch failure", "Internal error", "rate limit", "overloaded", conexão caída), o review-loop espera 1 minuto e repete a mesma chamada, até 2 vezes, sem contar rodada nova. Os padrões de erro ficam numa lista no núcleo, com testes usando os agentes falsos.

## Passo 9 · Custo estimado e real

- Estimativa por tarefa antes de aprovar. Tokens estimados por tipo e complexidade (padrões no núcleo, refinados pela média real do histórico quando houver), vezes o custo do perfil. Total do plano e por agente.
- Custo real por tarefa. Do evento `result` do stream-json quando o CLI informa (`usage`, `total_cost_usd` no Claude; o que o agy informar). Kiro e Codex sem dado por chamada aparecem como "não medido", sem inventar número.
- Salvo no registro da orquestra e de cada execução. No fim, um resumo com estimado e real por agente.
- O histórico do passo 8 passa a usar os tokens reais para melhorar a estimativa.
- Testes do cálculo e da leitura do `usage`.

## Passo 10 · Tela simples e terminal separado

- Modo aprovação enxuto. No topo, total estimado, número de agentes e tempo estimado. Uma linha por tarefa com LED do agente, título curto, "Kiro · Sonnet", custo estimado e uma seta para detalhes. Os detalhes (critérios, `why` do maestro, motivo do roteador, dependências, troca de agente) ficam recolhidos e abrem na própria linha. Botões Aprovar plano e Editar. Editar abre a edição completa que já existe.
- Partitura como vista de workflow. Cartões mais limpos, com título, agente e modelo, estado e custo. O resto aparece no hover ou ao abrir o cartão.
- Palco. Tiles mantêm o log ao vivo, com menos texto no cabeçalho.
- Terminal separado por agente. Em cada tile do Palco e cada cartão da Partitura, "Abrir terminal" abre uma janela própria com o log ao vivo daquela tarefa (executor e revisor em abas, busca, copiar). Várias janelas podem ficar abertas lado a lado e continuam atualizando. "Abrir no Terminal" abre o Terminal do macOS com `tail -f` do log salvo. Os agentes rodam sem terminal interativo, então a janela é só leitura. Diga isso numa linha discreta e aponte para Pausar e o painel de decisão para intervir.
- Snapshots da aprovação enxuta, da partitura e de uma janela de terminal separada, claro e escuro.

## Passo 11 · Maestro em conversa e assumir uma tarefa

O Breno quer montar o plano conversando com o maestro num terminal, como no Claude Code, e poder entrar no terminal de cada agente.

- Planejar conversando. No compositor da orquestra, além de "Planejar orquestra" (como hoje, sem conversa), um botão "Conversar com o maestro". Ele abre uma sessão interativa do agente maestro (a mesma infraestrutura das sessões da Fase 3.2, SwiftTerm) na pasta do projeto, com as instruções do maestro passadas por `--append-system-prompt` no Claude (confira com `claude --help`; para outro agente maestro, a instrução vai como primeira mensagem). O Breno conversa, ajusta e pede o plano.
- Quando o maestro fecha o plano, ele grava a partitura num arquivo fora do projeto, num caminho que o Notchestra passa nas instruções (por exemplo `Application Support/Notchestra/orchestras/<id>/maestro/score.json`), no mesmo formato do bloco NOTCHESTRA_SCORE. O app observa esse arquivo, valida com o ScoreParser e mostra o modo aprovação ao lado do terminal. Plano inválido aparece como aviso no painel, e o maestro pode gravar de novo.
- O WorkspaceGuard protege o projeto durante a conversa, como faz com o maestro hoje. O maestro só lê o projeto.
- Assumir uma tarefa. Em cada tile do Palco e cada cartão da Partitura, além de "Abrir terminal" (só leitura, do passo 10), um botão "Assumir". Ele pausa aquela tarefa e abre uma sessão interativa do agente no worktree da tarefa, continuando a conversa quando o CLI permite (Claude com `--resume <session_id>`, que vem no stream-json; Kiro e agy só se `--help` mostrar algo equivalente, senão uma sessão nova com o resumo da tarefa e do último veredito como primeira mensagem). Registre em `docs/decisoes/` o que cada CLI permite.
- Ao fechar a sessão assumida, um painel pergunta "Mandar para revisão" (segue o review-loop a partir do estado do worktree), "Marcar como pronta" (commit e merge como uma tarefa aprovada) ou "Descartar mudanças".
- No núcleo, com testes, ficam o observador do arquivo de partitura, o estado "assumida" da tarefa no agendador e as três saídas.
- Snapshots da conversa com o maestro com o plano ao lado e de uma tarefa assumida, claro e escuro.
