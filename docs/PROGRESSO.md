# Progresso

Diário de sessões. Cada agente adiciona uma entrada no fim ao encerrar a sessão.

---

## 2026-10-07 · Setup (Claude)

**Feito**
- Estrutura de pastas, steering do Kiro, AGENTS.md, arquitetura, roadmap e plano de monetização.

**Pendente**
- Tudo da Fase 0 e Fase 1.

**Próximo passo**
- Kiro executa `docs/prompts/01-kiro-fase-0-e-1.md`.

---

## 2026-10-07 · Fase 0 e Fase 1 (Kiro)

**Feito**
- Fase 0: repositório git, `Package.swift` com `NotchestraCore`, `NotchestraCLI` (executável `notchestra`) e `NotchestraCoreTests`. Única dependência: swift-argument-parser 1.5.0 (versão fixa).
- Agentes falsos em `Tests/Fixtures/` (`fake-executor`, `fake-reviewer`, `fake-broken-reviewer`, `fake-slow`), controlados por variáveis `FAKE_*` documentadas no topo de cada script.
- `Verdict` e `VerdictParser` (pega o último bloco completo).
- `AgentDefinition`, `OutputSpec`, `AgentCatalog` (carrega e valida `agents.json` com mensagens claras), `AgentRunner` e `LoginShell`.
- `RunEvent`, `RunRecord`, `RunStore` (`run.json`, `events.jsonl`, `round-NN/`), `ReviewLoopConfig`, `ReviewLoop` com checkpoints git, templates de prompt.
- CLI: `agents list` (mostra se cada executável existe no PATH), `run` (por `--config` e/ou flags, `-v` mostra a saída ao vivo, Ctrl-C cancela), `runs list`, `runs show <id|prefixo|last>`. Códigos de saída: 0 aprovado, 1 não aprovado ou cancelado, 2 não conseguiu iniciar.
- 72 testes em 9 suítes, todos verdes, cobrindo todos os casos mínimos da arquitetura. Nenhum chama CLI real.

**Decisões**
- `docs/decisoes/0003`: sem Xcode, `swift test` não acha o Swift Testing e pode terminar "verde" sem rodar nada. Usar `scripts/test.sh`.
- PATH via `zsh -ilc` (interativo), não `-lc`: o nvm e o `~/.local/bin` do Breno estão no `.zshrc`. Conferido com `env -i`. Sinais vão para o grupo de processos, para matar também os subprocessos do agente.
- `RunOutcome.reviewerFailed` adicionado (revisor com exit != 0 ou timeout não é "veredito inválido"). Motivo legível do fim fica em `run.json` (`detail`).
- Erros de pré-condição (repositório sujo, agente desconhecido, pasta inexistente) são lançados antes de `runStarted` e não criam pasta de execução.
- O revisor que falha no formato ganha uma nova tentativa, com os arquivos `reviewer-retry-*` na pasta da rodada.
- Tudo registrado em `docs/ARQUITETURA.md`.

**Pendente**
- Execução real `kiro → claude` numa pasta de teste (critério de pronto da Fase 1). Não foi feita nesta sessão para não gastar tokens sem o Breno acompanhar. Os flags das duas CLIs foram conferidos com `--help`.
- A CLI não copia `examples/agents.json` para Application Support. Por enquanto é preciso passar `--agents`.
- Ctrl-C nos primeiros ~100 ms de `notchestra run` pode se perder (antes do handler ser instalado). Sem impacto prático.
- Branches `notchestra/<runId>` ficam no repositório do projeto. Limpar ou fazer merge é manual.

**Próximo passo**
- Breno roda o teste real (comando abaixo) e, se aprovar, o Claude revisa a fase com `docs/prompts/03-claude-revisar-fase.md`. Ajustar prompts ou flags conforme o resultado. Só então iniciar a Fase 2.

```bash
mkdir -p ~/Projetos/notchestra-teste && cd ~/Projetos/notchestra-teste
git init -q && echo "# teste" > README.md && git add -A && git commit -qm init
cd ~/Projetos/Notchestra && swift build
.build/debug/notchestra run --agents examples/agents.json \
  --executor kiro --reviewer claude --dir ~/Projetos/notchestra-teste --max-rounds 3 -v \
  --task "Create fizzbuzz.py that prints FizzBuzz from 1 to 30, and test_fizzbuzz.py with unittest tests" \
  --criteria "fizzbuzz.py exists and handles multiples of 3, 5 and 15" \
  --criteria "test_fizzbuzz.py covers the three cases"
```

---

## 2026-10-07 · Teste real da Fase 1 (Breno + Claude)

**Resultado**
- Execução `20261007-180033-1109`, kiro → claude, aprovada na rodada 1. Kiro levou 21 s, Claude levou 2 min 27 s.
- Fase 1 concluída.

**Problemas encontrados no teste**
1. Na primeira tentativa a sessão do Claude Code estava expirada. O Notchestra só mostrou "exited with code 1". O motivo estava no campo `result` do JSON (`Failed to authenticate...`).
2. Com `-v`, a saída de agentes com `output.format = json` aparece como uma linha enorme de JSON cru. Deveria mostrar só o texto extraído (`textPath`).
3. O revisor teve comandos negados (`permission_denials` no JSON) e não conseguiu rodar `python3 fizzbuzz.py`. Revisou lendo o código. A lista `--allowedTools` precisa ser ajustável por projeto.
4. O checkpoint `git add -A` commitou `__pycache__/*.pyc` porque a pasta de teste não tinha `.gitignore`.
5. A revisão do Claude custou cerca de US$ 0,34 em tokens (valor de tabela), bem mais que a execução. Reforça usar um revisor mais barato na primeira passada (agy, ou Claude com `--model sonnet`).

**Backlog derivado**
- Mostrar o motivo da falha quando o agente devolve JSON com `is_error` ou mensagem de erro (item 1). Fazer antes da Fase 2.
- Em `-v`, imprimir o texto extraído para agentes JSON (item 2). Fazer antes da Fase 2.
- Comando `notchestra agents check` que testa se cada agente está instalado e logado. Fase 3.
- Mostrar `permission_denials` do Claude como aviso no resultado. Fase 3.
- Permissões do revisor por projeto. Fase 3.

**Próximo passo**
- Kiro executa `docs/prompts/04-kiro-fase-2.md`, começando pelos dois itens marcados "antes da Fase 2".

---

## 2026-10-07 · Fase 2, app com notch (Kiro)

**Feito** (um commit por passo)
- Passo 0, backlog da Fase 1
  - Motivo da falha. `OutputSpec.json` ganhou `errorPath` opcional (`is_error` no Claude). `AgentResult` guarda stderr e `failureMessage`. O `detail` agora termina com o motivo: "Reviewer 'claude' exited with code 1 in round 1: Failed to authenticate...". `is_error: true` com exit 0 também conta como falha.
  - Saída limpa no `-v`. Para agentes JSON o stdout cru não vira `agentOutput`. O texto extraído é emitido linha a linha ao terminar o agente.
  - Corrigido um teste instável (corrida ao ler o arquivo de pid dos agentes falsos).
- Passo 1. `RunState` no núcleo, mais `IslandMode` (qual estado a ilha deve ter) e `RunState.tone`.
- Passo 2. `AgentCatalog.installDefaultIfNeeded`. O app copia o `agents.json` embutido na primeira abertura e nunca sobrescreve. A CLI já usava esse arquivo como padrão; a mensagem de erro agora explica as três saídas.
- Passo 3. `App/project.yml` (XcodeGen), `scripts/build-app.sh`, app de barra de menu sem Dock e sem sandbox.
- Passo 4. Ilha com DynamicNotchKit 1.1.0 (compacta, expandida no hover, resultado que some em 5 s). API lida no código da tag, decisão em `docs/decisoes/0002`.
- Passo 5. Janela "Nova execução" (pasta, tarefa, critérios, executor, revisor, rodadas). No núcleo, `ReviewLoopDraft` (validação do formulário) e `RunSession` (roda o fluxo, junta o `detail` e garante `runFinished(.cancelled)` só depois que o agente morreu). A CLI passou a usar `RunStore.waitForEnd`.
- Passo 6. Notificação do sistema com o resultado e o resumo do veredito.
- 112 testes em 14 suítes, verdes. App compila sem warnings com strict concurrency.

**Decisões**
- No notch o fundo é o preto da própria lib, não `.ultraThinMaterial`. Material sobre o notch físico destoa. Na ilha flutuante (Mac sem notch) a lib usa material nativo e respeita claro/escuro. Detalhes na `0002`.
- Ícone do agente é um monograma (primeira letra do nome). `agents.json` não tem campo de ícone e adicionar seria escopo da Fase 3.
- Erro de pré-condição (repositório sujo, pasta sem git) aparece no formulário, que fica aberto. A ilha só aparece quando a execução começa de fato.
- Uma execução por vez. O formulário lembra pasta, agentes e rodadas.
- Sem botão de pausar (a arquitetura cita, o prompt da fase não). Fica para a Fase 3.
- Ferramentas de debug só em Debug: `--demo approve|reject`, `--snapshot <pasta>` e o menu "Demonstração".

**Verificado e não verificado**
- Verificado: testes, build do app, `LSUIElement`, `agents.json` criado na primeira abertura e lido pela CLI sem `--agents`, janelas criadas (status item e painel do notch), sequência de modos da ilha na demo, layout das views renderizado em PNG (notch, claro e escuro).
- Não verificado por mim: aparência real no notch e animações na tela (o terminal não tem permissão de gravação de tela), banner da notificação (depende de o Breno permitir na primeira abertura), execução real kiro → claude pelo app.

**Pendente**
- Critério de pronto da Fase 2: o Breno disparar e acompanhar um fluxo real só pelo app.
- Mostrar `permission_denials`, `agents check` e permissões por projeto continuam na Fase 3.

**Próximo passo**
- Breno roda o teste real pelo app (comandos abaixo), confere o visual no notch e, se ok, o Claude revisa a fase com `docs/prompts/03-claude-revisar-fase.md`.

```bash
cd ~/Projetos/Notchestra
scripts/build-app.sh
open App/build/Build/Products/Debug/Notchestra.app
# Barra de menu → Nova execução… → pasta ~/Projetos/notchestra-teste (limpa, com commit)
```

---

## 2026-10-07 · Teste real da Fase 2 (Breno + Claude)

**Resultado**
- Execução pelo app aprovada, ilha mostrou o resultado. Fase 2 concluída.

**Problema encontrado**
- A execução rodou na pasta do próprio Notchestra em vez de `notchestra-teste`. Ficou o branch `notchestra/20261007-195455-b33d` com um commit vazio ("notchestra: round 1") e o repositório ficou fora do `main`. Corrigir à mão com `git switch main && git branch -D notchestra/20261007-195455-b33d`.
- Isso mostra dois pontos de visibilidade que entram na Fase 3. Deixar a pasta escolhida bem visível e avisar quando for o próprio Notchestra. Avisar quando uma rodada é aprovada sem nenhuma mudança.

**Próximo passo**
- Fase 3 com foco em visibilidade. Kiro executa `docs/prompts/05-kiro-fase-3.md`.

---

## 2026-10-08 · Fase 3, passos 1 e 2 (Kiro, registrado pelo Claude)

A sessão do Kiro encerrou antes de atualizar este arquivo. Resumo a partir do relato dele.

**Feito**
- Passo 1, núcleo (`91659ac`, `03e2b67`). Transcript completo por agente e rodada (stderr marcado, retry do revisor separado). Histórico reconstruído de `run.json` e `events.jsonl`, com prompt de cada agente lido da pasta da rodada. Campo opcional `permissionDenialsPath` no agents.json vira aviso. Aviso de rodada sem mudança. Git com estado da pasta, arquivos alterados +/-, diff por arquivo e commits por rodada. Detecção da pasta do próprio Notchestra. `recent-projects.json` e `templates.json`.
- Correção no `.gitignore`. A regra `runs/` ignorava `Sources/NotchestraCore/Runs/` por o git não diferenciar maiúsculas. Ancorada como `/runs/`.
- Passo 2, esqueleto da janela (`8b9e544`). Três colunas, sidebar (Nova execução ⌘N, Em andamento, Recentes por projeto, Agentes, Ajustes), lista lendo o histórico real. Execução aberta sem atividade há 35 min aparece como "Interrompida". Menu "Abrir Notchestra" (⌘0). `scripts/snapshots.sh` gera os PNGs da demo.
- 168 testes verdes, app compila.

**Revisão visual do Claude (snapshot 01, claro)**
- Estrutura e espaçamento bons, com cara de app da Apple.
- Ícones da sidebar quase invisíveis. Conferir no app real. Se for igual, usar cor secundária visível.
- "Nova execução" deveria ser um botão de destaque (`.borderedProminent` com ícone `plus`).
- Detalhe ainda vazio, esperado até o passo 3.

**Limitação conhecida**
- No macOS 26 o Liquid Glass da sidebar não renderiza nos snapshots. No modo escuro a sidebar sai clara só na captura.

**Próximo passo**
- Passos 3, 4 e 5 (detalhe, terminal, diff). Parar ao fim do passo 5 e registrar aqui. Depois passos 6, 7 e 8 em outra sessão.

---

## 2026-10-07 · Fase 3, passo 3 (Kiro)

**Feito**
- Núcleo. `RunNotice` e `RunDetail.notices(round:)`, `failureReason`, `verdict(round:)` e `maxRounds`. `RunChanges.load` (arquivos da execução ou da rodada, com estados sem branch, sem commit e git indisponível) e `RunChanges.totals`. 10 testes novos, 178 no total, verdes.
- Detalhe da execução (`App/Notchestra/Main/Detail/`). Cabeçalho com tarefa, pasta clicável (mostra no Finder), branch, pill de status, rodada X de N, tempo decorrido, Cancelar (só a execução ao vivo deste app), Abrir pasta e Abrir no terminal. Linha do tempo com "Todas" e uma coluna por rodada; clicar filtra veredito, arquivos, avisos e a contagem de linhas, e clicar de novo volta para todas. Painéis de veredito (issues com severidade e arquivo), arquivos alterados (+/−, binário) e avisos (comandos negados, rodada sem mudança, motivo da falha).
- A área principal já é um `HSplitView`. A esquerda é um placeholder escuro com a contagem de linhas até o terminal do passo 4.
- Ajustes visuais. "Nova execução" agora é um botão cheio na cor de destaque com ícone `plus` (estilo próprio, porque o `.borderedProminent` vira vidro na sidebar do macOS 26). Ícones da sidebar e de Ajustes em `secondaryLabelColor`.
- Snapshots 01 a 08 (claro e escuro) em `docs/screens/fase-3/`. A demo injeta arquivos alterados falsos por `MainWindowModel.changesProvider`.

**Decisões**
- Arquivos alterados leem só commits. Durante o executor a rodada mostra "aparecem quando o executor terminar".
- Clicar num arquivo ainda não faz nada. Diff é o passo 5.

**Pendente**
- No modo escuro os ícones da sidebar continuam claros só no snapshot (a sidebar sai clara na captura, limitação já conhecida). Conferir no app real.

**Próximo passo**
- Passo 4, terminal ao vivo no lugar do placeholder.

---

## 2026-10-07 · Fase 3, passo 4 (Kiro)

**Feito**
- Núcleo (`Sources/NotchestraCore/Terminal/`). `TerminalContent` (abas por agente e papel mais "Prompt", aba padrão, linhas com cabeçalho por rodada e "Saiu com código N", anexo incremental por offset, texto dos prompts), `TerminalFeed` (anexar ou recomeçar, limite de 5.000 linhas na tela), `TerminalFollow` (rolagem automática que pausa ao rolar para cima) e `TerminalSearch` (⌘F sem maiúsculas nem acentos). `RunStore.prompts(runId:segments:)`. 24 testes novos, 202 no total, verdes.
- App (`App/Notchestra/Main/Terminal/`). O terminal substitui o placeholder. `NSTextView` só leitura com SF Mono e fundo escuro, alimentado por `TerminalController` com anexo incremental. Abas "kiro · executor", "claude · revisor" e "Prompt" (ponto azul enquanto roda, vermelho se falhou), que seguem a rodada escolhida na linha do tempo. Busca com ⌘F, ⌘G e ⇧⌘G, Esc fecha. Destaque amarelo nos resultados. stderr em vermelho discreto. Botão "Ir para o fim" com a contagem de linhas novas. Copiar tudo. A aba Prompt abre no topo e não segue o fim.
- Ajustes. Painel da direita com largura ideal menor (340), para as abas caberem. Demo com mais linhas e uma linha de stderr por execução.
- Snapshots 09 a 14 (ao vivo, revisor, prompt, busca, pausado, falha), claro e escuro, em `docs/screens/fase-3/`. Os 01 a 08 foram gerados de novo com o terminal.

**Decisões**
- O terminal é sempre escuro, também no modo claro, como o console do Xcode.
- A busca procura só nas linhas que estão na tela (até 5.000). Copiar tudo inclui todas.
- A aba escolhida vale para a execução inteira. Se ela não existir na rodada filtrada, aparece a aba padrão.

**Não verificado**
- Rolagem e busca com mouse e teclado de verdade (só vi nos snapshots). Conferir no app: rolar para cima durante uma execução, ⌘F, ⌘G e copiar.

**Próximo passo**
- Passo 5, diff dos arquivos.

---

## 2026-10-07 · Fase 3, passo 4, correção da revisão (Kiro)

**Feito**
- Ir para um resultado da busca pausa a rolagem automática (`TerminalFollow.pause()`). A rolagem até o resultado não conta como rolagem do usuário, então nem a primeira notificação depois de anexar nem o relayout levam a tela de volta ao fim. O botão "Ir para o fim" aparece e retoma.
- Snapshots 09 (só a rodada 2 ao vivo) e 14 (aba do executor na execução que falhou) agora mostram cenas diferentes de 05 e 07. Snapshot 12 mostra "1 de 8" com o resultado atual visível e destacado.
- 202 testes verdes, app compila.

**Próximo passo**
- Passo 5, diff dos arquivos.

---

## 2026-10-07 · Fase 3, passo 5 (Kiro)

**Feito**
- Núcleo. `RunChanges.diff(record:round:path:inspector:)` usa o mesmo intervalo dos arquivos alterados (execução inteira ou rodada) e os mesmos estados (sem branch, sem commit, git indisponível). `DiffRows` monta as linhas da tela, separa o intervalo `@@ … @@` do contexto e corta em 5.000 linhas. 8 testes novos, 210 no total, verdes.
- App (`App/Notchestra/Main/Diff/DiffView.swift`). Clicar num arquivo do painel abre o diff no lugar do terminal. O arquivo fica marcado no painel e um segundo clique fecha. Barra com "‹ Terminal" (Esc), nome e pasta, intervalo ("Todas as rodadas" ou "Rodada N") e +/−. Colunas com o número antigo e o novo, marcador + ou −, fundo verde nas linhas adicionadas e vermelho nas removidas. Mostra também cabeçalho de trecho e "No newline at end of file". Para binário, arquivo sem mudança na rodada, sem commit ou git indisponível aparece uma mensagem própria. Filtrar uma rodada na linha do tempo mantém o arquivo aberto e recarrega o diff.
- Demo. `DemoDiffs` tem diffs escritos à mão e o painel pega deles a contagem +/−, para os números baterem.
- Snapshots 15 a 19 (arquivo novo, rodada, vários trechos, binário, sem mudança na rodada), claro e escuro. Os anteriores foram gerados de novo.

**Decisões**
- O diff segue a aparência do sistema, como o editor do Xcode. O terminal continua sempre escuro.
- Linhas longas quebram em vez de rolar na horizontal, porque o painel é estreito.
- O diff só lê commits, igual ao painel.

**Não verificado**
- Clique, hover e Esc com mouse e teclado de verdade. Só conferi nos snapshots.

**Próximo passo**
- Passo 6, compositor de nova execução (outra sessão, prompt 05).

---

## 2026-10-07 · Fase 3, passo 6 (Kiro)

**Feito**
- Núcleo (`Sources/NotchestraCore/Composer/`). `RunComposer` (campos, critérios em lista com adicionar, remover e colar lista, contador de caracteres, carregar e gerar modelo, bloqueios e avisos), `ProjectReadiness` (pasta, branch, limpa, suja, sem commits, não é repositório, não existe, pasta do Notchestra também em subpasta) e `AgentAvailability` (instalado com caminho ou não encontrado). `RecentProjects.suggestions(runs:)` e `record(_:)`. 20 testes novos, 230 no total, verdes.
- App (`App/Notchestra/Main/Composer/`). O compositor ocupa o detalhe da janela e substitui o formulário antigo (`NewRunView` e a janela "Nova execução" foram removidos). Projeto com recentes e "Escolher pasta", nome, caminho, branch e estado (verde limpa, vermelho bloqueado com os arquivos pendentes, laranja se for o Notchestra). Tarefa num editor grande com contador. Critérios editáveis (Return cria a linha de baixo). Pickers de executor e revisor com instalado ou não encontrado. Stepper de rodadas. Menu Modelos (carregar, salvar como modelo com nome e opção de guardar a pasta, apagar). Botão Iniciar com ⌘↩; ao iniciar vai direto para o detalhe da execução. ⌘N e "Nova execução…" da barra de menu abrem o compositor na janela principal. A pasta é verificada de novo quando a janela volta para a frente.
- Snapshots 20 a 24 (vazio com recentes, pronto com modelo, pasta suja com revisor não encontrado, repositório do Notchestra, folha de salvar modelo), claro e escuro.

**Decisões**
- Agente não encontrado bloqueia o início (a execução falharia de qualquer forma). Pasta do Notchestra só avisa.
- Pasta, agentes e rodadas são lembrados entre aberturas. Tarefa e critérios são limpos quando a execução começa.
- O botão Iniciar usa o mesmo estilo cheio do "Nova execução" da sidebar, porque o `.borderedProminent` vira vidro no macOS 26.

**Revisão (rodada 2)**
- Sidebar clara no modo escuro dos snapshots. O conteúdo do vidro era desenhado direto no contexto da janela, e a máscara `destIn` do scroll pocket apagava o fundo escuro que estava embaixo. Agora cada camada é renderizada numa imagem própria e depois composta. Os snapshots 01 a 23 foram gerados de novo e conferidos (o 24, a folha, não mudou).
- `scripts/check-composer.sh` (`--check-composer`, só em debug) abre o compositor de demonstração e manda eventos de mouse e teclado sintéticos pela fila do AppKit: clique num recente, digitar a tarefa, Return num critério, adicionar e remover critério, stepper, ⌘↩ (inicia com o que foi composto e não faz nada com a pasta suja), "Escolher pasta…" abre o painel e a folha de modelo salva com Return. 11 passos, todos passam. O início é interceptado (`ComposerModel.launchOverride`), então nenhum agente é chamado. Como a árvore de acessibilidade do SwiftUI fica vazia sem um cliente assistivo, os controles são achados por `checkAnchor` (no-op em release).

**Não verificado**
- Menus pop-up (Modelos, Trocar, pickers de agente): o loop de rastreamento bloqueia o teste. O conteúdo do painel de pastas roda em outro processo, então o teste só confere que ele abre.
- Mouse e teclado físicos. Os eventos sintéticos passam pela mesma fila do AppKit, mas não pelo window server.

**Próximo passo**
- Passo 7, página de agentes com teste.

---

## 2026-10-07 · Fase 3, passo 7 (Kiro)

**Feito**
- Núcleo. `AgentDraft` (campos como texto, argumentos um por linha, ambiente `NOME=valor`, validação por campo), `AgentCatalogFile.save` (relê o agents.json, troca só o agente editado, mantém chaves desconhecidas e valida antes de gravar), `AgentVersion` (primeira linha do `--version`), `AgentCheck` (prompt curto pedindo "OK" numa pasta git temporária vazia, limite de 120 s, reconhece sessão expirada) e `AgentHealth`. `ConfigError.unwritable`. 32 testes novos, 262 no total, verdes.
- CLI. `notchestra agents check [ids]`, do backlog da Fase 1 (chama as CLIs reais, sai com 1 se alguma falhar).
- App (`App/Notchestra/Main/Agents/`). Sidebar "Agentes" mostra a lista (nome, comando, encontrado com caminho, não encontrado, respondeu, falhou, "Alterado"). Detalhe com executável (caminho, versão, comando), Teste (Testar, Parar, resultado com a mensagem do agente e dica de login) e Configuração (campos com o erro embaixo de cada um, Desfazer, Salvar com ⌘S). Botão agents.json abre no editor (ou TextEdit) e mostra no Finder. O arquivo é lido de novo quando a janela volta para a frente. Arquivo inválido mostra o erro com "Abrir no editor".
- Snapshots 25 a 30 (respondeu, sessão expirada, não encontrado, testando, edição inválida, arquivo inválido), claro e escuro.

**Decisões**
- O id não é editável (execuções, modelos e o compositor apontam para ele).
- O teste usa a versão salva, não o rascunho. Salvar apaga o resultado do teste anterior.
- Edições não salvas ficam guardadas ao trocar de agente.

**Não verificado**
- Edição e salvamento com mouse e teclado de verdade (só snapshots e testes do núcleo). Teste com as CLIs reais.

**Próximo passo**
- Passo 8, integrações.

---

## 2026-10-08 · Fase 3, passo 8 (Kiro)

**Feito**
- Núcleo (`Sources/NotchestraCore/Integrations/`). `HotKey` (nome do atalho, máscara do Carbon, recusa sem modificador, só ⌘ com tecla comum e atalhos do macOS), `AppSettings` em `settings.json` e `MainWindowRoute` (para onde a janela vai ao abrir pela ilha, atalho ou menu). 17 testes novos, 279 no total, verdes.
- App. Clique na ilha (compacta, expandida fora dos botões e resultado) abre a janela na execução, em "Em andamento", e o resultado é dispensado. Botão "Abrir" na ilha expandida. "Abrir Notchestra" (⌘0) na barra de menu. Atalho global (padrão ⌥⌘N) com gravador em Ajustes: ligar e desligar, restaurar padrão, recusa com motivo e aviso de atalho em uso. Ícone no Dock só enquanto a janela principal ou os Ajustes estão abertos.
- `scripts/check-integrations.sh` (`--check-integrations`, só em debug) roda dentro do app real com a demo e um atalho de teste em memória. 20 passos passam e 1 é pulado (teclas reais, o terminal não tem permissão de Acessibilidade).
- Snapshots 31 a 36 (Ajustes com atalho, gravando, recusado, em uso, desligado e janela aberta pela ilha), claro e escuro. Os snapshots dos Ajustes saíam em branco porque a máscara do scroll do `Form` apagava o conteúdo. O `NSClipView` agora é desenhado à parte.

**Decisões**
- O clique da ilha é pego por uma `NSView` que aceita o primeiro clique, porque a ilha não fica key e o SwiftUI ignora esse clique.
- O caso do Cancelar na ilha saiu do teste automático (ver abaixo). O teste encerra a execução direto para conferir o resultado.

**Não verificado**
- Botão Cancelar da ilha. No teste, com a janela não key, o primeiro clique sintético não aciona o botão e só o segundo cancela. Isso pode acontecer também no painel real: o Cancelar (e talvez o Abrir) pode precisar de dois cliques quando outro app está na frente. Conferir com o mouse.
- Teclas reais do atalho global (precisa da permissão de Acessibilidade para o terminal). Clique no painel real do DynamicNotchKit, que não recebe eventos sintéticos.

**Próximo passo**
- Breno conferir na tela: Cancelar e Abrir na ilha com outro app na frente, ⌥⌘N de outro app, gravar atalho em Ajustes, ícone do Dock ao abrir e fechar a janela. Depois, revisão do passo 8 e fim da Fase 3.

---

## 2026-10-08 · Fase 3 concluída e próximos passos (Claude)

**Situação**
- Fase 3 completa no `main` (passos 1 a 8). Passos 3 a 7 aprovados pelo Claude no autopilot. Passo 8 terminado à mão depois de estourar o tempo limite na madrugada.
- Falta o Breno conferir na tela os itens do passo 8 (Cancelar e Abrir na ilha com outro app na frente, ⌥⌘N, gravar atalho, ícone do Dock).

**Novo**
- Direção visual aprovada pelo Breno. Sistema em `docs/design/MASTER.md`, telas de referência em `docs/design/canvas/`.
- Roadmap ganhou as Fases 3.2 (terminais interativos), 3.3 (limites de uso) e 3.4 (identidade visual).

**Próximo passo**
- Kiro executa `docs/prompts/06-kiro-fase-3-2.md`.

---

## 2026-10-08 · Fase 3.2, terminais interativos (Kiro)

**Feito** (um commit por item, `scripts/test.sh` com 333 testes e `scripts/build-app.sh` verdes a cada passo)
1. SwiftTerm 1.20.0 fixo, só no app (`docs/decisoes/0004-swiftterm.md`). A API foi lida no código da versão. O pacote compila um shader Metal: instalei o componente Metal Toolchain do Xcode (839 MB) e o `build-app.sh` passa `-skipPackagePluginValidation`.
2. Sessões. `interactiveArguments` opcional no agents.json (`["chat"]` no kiro, os outros sem argumentos, conferido com `--help`). Sidebar com "Sessões" (LED na cor do canal) e "Nova sessão" (⇧⌘T): agente com instalado ou não encontrado, comando que vai rodar, pasta com recentes. O executável abre num pseudo-terminal real, com o PATH do login shell, `TERM=xterm-256color` e sem `NO_COLOR`.
3. Tela da sessão. Terminal SF Mono 13 no tema escuro, com cursor e as 16 cores ANSI. Cabeçalho com LED, nome, comando, pasta (abre no Finder), branch, estado e tempo. Reiniciar, Encerrar e Mandar para revisão.
4. `review-once` no núcleo. Só o revisor, uma vez, sobre as mudanças não commitadas (inclui não rastreados) ou os commits depois de um base. Não cria branch nem commit. Logs em `Application Support/Notchestra/reviews/`. O painel fica à direita do terminal: mudanças com +/− (ou a lista de commits e o seletor do base), tarefa preenchida com o que foi digitado na sessão, critérios, revisor (padrão: outro agente instalado), andamento e veredito.
5. "Colar no terminal" no veredito reprovado. Escreve resumo e issues sem Enter e devolve o teclado ao terminal. Com bracketed paste (claude, kiro-cli) vai em várias linhas numa colagem só; sem ele, numa linha. Caracteres de controle vindos do revisor são removidos.
6. Vida útil. Fechar a janela não mata as sessões. Sair pergunta ("Encerrar e sair" ou "Cancelar") quando há sessão viva. Processo que morre deixa a última tela e uma faixa com o código de saída e Reiniciar (⇧⌘R).
- `scripts/check-sessions.sh` abre sessões reais com `Tests/Fixtures/fake-interactive.sh` (nenhuma IA é chamada) e passa 38 passos: pseudo-terminal, ambiente, pasta, argumentos, teclado, janela fechada e reaberta, painel de revisão com o `fake-reviewer.sh` (não commitadas e commits), colar com e sem bracketed paste, código de saída, Reiniciar pela faixa e rodando, Encerrar, matar tudo ao sair.
- Snapshots em `docs/screens/fase-3-2/` (01 a 10, claro e escuro): `scripts/snapshots.sh docs/screens/fase-3-2 "" fase-3-2`.

**Decisões**
- `ReviewLoop` e `ReviewOnce` compartilham `WorkflowSteps` (rodar agente e pedir veredito com nova tentativa). Refatoração sem mudança de comportamento; os testes do review-loop continuam passando.
- Reprovação no review-once termina com `.maxRoundsReached`, para reaproveitar `RunOutcome` e as cores da UI.
- Encerrar manda SIGHUP e SIGTERM ao grupo do processo e SIGKILL depois de 3 s. Sair mata direto.
- A tarefa sugerida vem só do que o usuário digitou (sem comandos `/`, respostas de uma palavra nem o texto colado pelo app). É aproximada: o editor de linha do agente (histórico, setas) não é reproduzido.
- Cor do canal por id ou executável (`AgentChannel`), sem campo `color` ainda (Fase 3.4). Nenhum visual novo além do LED, que já é do sistema.
- O `fake-interactive.sh` usa `dd` no modo raw, porque o `read -n 1` do bash 3.2 do macOS não retorna nesse modo (o teste manual com Python ficou travado por isso).

**Não verificado**
- Agentes reais (`claude`, `kiro-cli chat`, `agy`) dentro do terminal. Os testes usam só o agente falso.
- Teclado e mouse físicos, seleção com o mouse, ⌘C/⌘V, rolagem para trás no terminal, redimensionar a janela com o agente aberto (o SwiftTerm avisa o tamanho, mas não conferi o agente redesenhando).
- O alerta de sair (`NSAlert` modal) não roda no teste automático; só a decisão do núcleo e o "matar tudo".
- Revisão com um revisor real.

**O que o Breno precisa conferir na tela**
1. Nova sessão (⇧⌘T) com Claude numa pasta de projeto: abre o claude de verdade, com cores, cursor piscando, setas e Tab funcionando, ⌘V cola, seleção com o mouse e ⌘C copia.
2. Mesma coisa com Kiro (`kiro-cli chat`) e Gemini (`agy`). Se algum precisar de argumentos, ajuste `interactiveArguments` no agents.json.
3. Redimensionar a janela e abrir ou fechar o painel de revisão com o agente aberto: o claude deve redesenhar na nova largura.
4. LED colorido na sidebar e no cabeçalho enquanto roda, apagado depois. Branch e tempo no cabeçalho.
5. Mandar para revisão depois de o agente mudar arquivos: lista e +/− batem com `git diff`, a tarefa vem do que você digitou, troque o revisor e rode. Teste também "Commits desde…".
6. Com reprovação, "Colar no terminal": o texto aparece no prompt do claude em várias linhas, sem ser enviado. Enter manda.
7. Fechar a janela (⌘W), abrir de novo pela barra de menu: a sessão continua viva com a mesma tela.
8. Sair (⌘Q ou "Sair do Notchestra") com sessão aberta: pergunta. Cancelar mantém tudo; confirmar fecha os agentes (`ps` não deve mostrar `claude` sobrando).
9. `/exit` no agente: faixa com o código de saída e Reiniciar abre de novo na mesma pasta.

**Próximo passo**
- Breno conferir a lista acima. Depois, revisão da Fase 3.2 e Fase 3.3 (limites de uso).

---

## 2026-10-08 · Orquestra planejada e ordem das fases (Claude)

**Decisões do Breno**
- O produto deve ser uma orquestra de verdade. Um maestro divide o pedido em tarefas, escolhe agente e modelo por tarefa, e elas rodam com revisão automática. Especificação em `docs/ORQUESTRA.md`, prompt em `docs/prompts/08-kiro-fase-4.md`.
- O plano espera aprovação do Breno, pela janela ou pela ilha, já pronto para Discord e celular depois.
- Tarefas independentes rodam em paralelo, com git worktrees.

**Ordem das próximas fases**
1. Terminar a Fase 3.3 (`~/Projetos/.kickoff-fase3-3b.txt`), que inclui a proteção contra revisor que altera arquivos.
2. Fase 4 · Orquestra.
3. Fase 3.4 · Identidade visual, já com a tela da partitura.
4. Fase 3.5 · Controle remoto.

---

## 2026-10-08 · Correção do agy, proteção do revisor e Fase 3.3, limites de uso (Kiro)

**Feito** (um commit por item; `scripts/test.sh` com 373 testes e `scripts/build-app.sh` verdes a cada passo; `check-composer`, `check-integrations` e `check-sessions` passam no fim)
- Correção do agy (a6e372e, da sessão anterior, sem registro até agora). O agy roda como revisor com `-p … --output-format json --dangerously-skip-permissions`, texto em `response` e recusas em `denied_actions`. Resposta vazia vira `.reviewerFailed` com o motivo do stderr, sem nova tentativa. `notchestra review` na CLI.
- A. Proteção contra revisor que altera o projeto (3f709db), no núcleo, para review-loop e review-once (`WorkspaceGuard`). Antes de cada chamada do revisor guarda HEAD, branch, index e o conteúdo (SHA-256 e cópia) dos arquivos sujos. Depois compara e desfaz só o que o revisor mexeu: arquivos criados, alterados ou apagados, commit, troca de branch, stash, `git add`. O que estava sujo antes é mantido. A revisão falha com "Reviewer 'x' changed files: a.txt (created) in round 1…", e o painel Avisos mostra "O revisor alterou arquivos" com a lista. Também roda quando o revisor estoura o tempo ou a execução é cancelada. 10 testes com o `fake-reviewer.sh` (`FAKE_SIDE_EFFECT`), incluindo o review-loop, onde o checkpoint seguinte não commita o arquivo do revisor.
- B. Allow list do agy (2ecfcee, `docs/decisoes/0005-agy-revisor.md`). Funciona no headless da 1.3.1 (`permissions.allow` com `command(git diff)` etc.), mas só no settings.json global, e uma recusa zera a resposta inteira. Mantive `--dangerously-skip-permissions`, com a proteção do item A. O settings.json do agy foi restaurado byte a byte depois dos testes.
- 3.3 item 2. Claude (a39590a). Script de status line em `/bin/sh` (`Application Support/Notchestra/bin/claude-statusline.sh`): grava `usage/claude.json` quando vêm `rate_limits` e imprime "5h 85% · 7d 41%". Em Ajustes > Limites de uso, "Ativar limites do Claude…" abre uma folha com antes e depois, o encadeamento, o backup e o script. Uma status line existente é encadeada: o script roda a anterior e mostra a saída dela. Backup em `Notchestra/backups/`, e a gravação é recusada se o arquivo mudou depois da folha. "Desativar" devolve a status line anterior. Seu `~/.claude/settings.json` não foi tocado.
- 3.3 item 3. Codex, Gemini e Kiro (30f7547, `docs/decisoes/0006-limites-de-uso.md`). Codex: último `rate_limits` dos arquivos de sessão (sem ler `auth.json`). Gemini: `agy -p /usage --output-format json` (sem turno do modelo). Kiro: `kiro-cli chat --no-interactive /usage`, em texto. `UsageReader` e `UsageBoard` (leitura que falha mantém o último dado).
- 3.3 item 4. App (d71c0de). Seção "Limites" no fim da sidebar, com a janela mais usada de cada agente, laranja a partir de 80%, cinza com "atualizado há X" depois de 30 min, e "Ativar…" no Claude. Ilha parada: ponteiro 0,25 s no notch abre os limites com todas as janelas. Aviso no compositor para executor e revisor a partir de 80% ("Claude Code está em 85% da janela de 5h, reseta às 23:40."). O aviso não bloqueia o Iniciar. Arquivos são lidos a cada minuto, comandos (agy, kiro-cli) só quando os limites aparecem, no máximo a cada 10 min. Snapshots em `docs/screens/fase-3-3/` (`scripts/snapshots.sh docs/screens/fase-3-3 "" fase-3-3`).
- 3.3 item 5. `notchestra usage [ids]` (98f0db0). Rodado de verdade nesta máquina: Kiro 12% (KIRO POWER), Claude "status line not set up", Codex 0% do mês (dado de 24 dias, plano free), Gemini 31% da semana.

**Decisões**
- A proteção vale para qualquer revisor, não só o agy. Arquivos do `.gitignore` não são conferidos, e pasta sem git (review-loop sem checkpoints) não tem proteção.
- O ADR do agy ficou com o número 0005, e o dos limites passou a ser 0006.
- Agentes fora dos quatro fornecedores aparecem como "sem fonte de limites" e não entram na sidebar.
- `MainWindowModel` sem o `UsageModel` do app (snapshots, checks de debug) não lê nada, para não chamar CLIs reais.
- O hover da ilha usa monitores de `mouseMoved`, sem permissão de Acessibilidade, e só em telas com notch.

**Não verificado**
- Se `kiro-cli /usage` gasta crédito. Entre duas leituras os créditos subiram 1,7, mas esta sessão também rodava no Kiro. Por isso a leitura é a cada 10 min no máximo.
- Status line com o Claude de verdade (os testes rodam o script com o JSON salvo). Plano Pro ou Max com `rate_limits`.
- Codex com a CLI instalada. Ela não está no PATH desta máquina; só li os arquivos de sessão que já existiam (plano free, janela de 30 dias).
- Hover no notch com o mouse real, e o painel do DynamicNotchKit no modo `.limits`. O snapshot da ilha renderiza a view fora do painel.
- Revisor real alterando arquivos. Só o revisor falso.

**O que o Breno precisa conferir na tela**
1. Sidebar: a seção "Limites" aparece no fim com Kiro, Claude, Codex e Gemini. Claude mostra "Ative em Ajustes" com "Ativar…". Codex aparece em cinza, "atualizado há 24 dias". Botão direito > "Atualizar limites" relê.
2. Ajustes (⌘,) > Limites de uso > "Ativar limites do Claude…": a folha mostra o `statusLine` que vai ser adicionado, o caminho do backup e o script. Ative e confira o `~/.claude/settings.json` (as outras chaves continuam, em ordem alfabética) e a cópia em `~/Library/Application Support/Notchestra/backups/`.
3. Abra o `claude` num terminal e mande uma mensagem. A status line mostra "5h N% · 7d N%" (só Pro ou Max). Até um minuto depois, a sidebar mostra as barras do Claude.
4. Se você já tiver uma status line, a folha diz "Encadear e ativar" e a sua continua aparecendo no Claude. "Desativar" a devolve.
5. Sem execução rodando, pare o ponteiro no notch: a ilha abre com os limites e fecha ao sair. Confira que atravessar a barra de menu rapidamente não abre a ilha.
6. Nova execução com um agente acima de 80%: o aviso laranja aparece embaixo dos agentes, com o horário do reset. Dado velho aparece em cinza com "Atualizado há X". O Iniciar continua liberado.
7. `swift run notchestra usage` no terminal: tabela com uma linha por janela.
8. Proteção do revisor: rode um review-once (Mandar para revisão) com o Gemini numa pasta com mudanças. Se ele alterar algo, a revisão falha com "O revisor alterou arquivos" e as suas mudanças continuam como estavam (`git status` e `git diff` iguais aos de antes).

**Próximo passo**
- Breno conferir a lista acima. Depois, Fase 4 (Orquestra), `docs/prompts/08-kiro-fase-4.md`.

---

## 2026-10-08 · Fase 4, orquestra (Kiro)

**Feito** (um commit por passo; `scripts/test.sh` com 450 testes e `scripts/build-app.sh` verdes a cada passo; `check-composer`, `check-integrations` e `check-sessions` passam no fim)
1. Variantes de modelo (5a64683, `docs/decisoes/0007`). `claude`, `kiro-cli chat` e `agy` aceitam `--model` por chamada (conferido com `--help`, `--list-models`, `agy models` e uma chamada real curta de cada). Entradas novas: `claude-opus/sonnet/haiku`, `kiro-opus/sonnet/haiku`, `gemini-pro/flash`. Campos opcionais `model` e `family`. Variantes da mesma CLI dividem a cota (lida uma vez por CLI).
2. Partitura e maestro (8ce19e8). `Score`, `ScoreTask`, validação (ids, dependências, ciclo), `ScoreParser` com nova tentativa, `Maestro` protegido pelo `WorkspaceGuard`, `fake-planner.sh`.
3. Roteador (b815ed6). `routing.json` com padrão, regras por tipo e complexidade, revisor de outra família, pula não instalado, teste falho e cota acima de 80%, limite por agente, motivo estruturado.
4. Aprovação (f0efed0). `ApprovalRequest`/`ApprovalResponse`/`ApprovalCenter` genéricos (primeira resposta vence, quem, canal, quando) e `ScoreEditor`.
5. Worktrees (2858971). Integração `notchestra/orq-<id>`, tarefas `notchestra/orq-<id>-<tarefa>` (o git não aceita a barra do spec, ver ARQUITETURA), merge `--no-ff`, conflito, worktree de correção, limpeza mantendo branches.
6. Agendador (59ef4e4). Paralelo com limite global e por agente, merge na ordem, resolver conflito, pausa parcial com decisão (outro agente, pular em cascata, cancelar), pausar/retomar, `OrchestraEvent`, `notchestra orchestrate`. Testes com agentes falsos, inclusive duas tarefas ao mesmo tempo (log de início e fim).
7. Revisão final e até 2 ondas de correção (164282d).
8. Persistência e CLI (480924d). `orchestras/<id>/` com `orchestra.json`, `events.jsonl` e `maestro/`; tarefas ligadas aos `runIds` do `RunStore`; `OrchestraState`; `notchestra orchestras list|show`; Ctrl-C espera os agentes pararem.
9. Tela da partitura (7f4d465). Sidebar "Orquestras", lista, cabeçalho (progresso, quem roda, tempo, Pausar/Retomar, Cancelar), grafo por profundidade com linhas, cartões com LED do canal, modelo, rodada, estado e veredito; clique abre a execução da tarefa com "Voltar para a partitura" (⌘[). Compositor com "Execução simples | Orquestra".
10. Aprovação na tela e na ilha (e30d8e1). Plano editável com o motivo do roteador, painel de decisões, ilha com "Plano pronto · N tarefas" (Ver e Aprovar), "T2 precisa de decisão", "Orquestra 4/7 · Kiro T3 · Claude T5" e o resultado. Notificações.
- Snapshots em `docs/screens/fase-4/` (`scripts/snapshots.sh docs/screens/fase-4 "" fase-4`).

**Orquestras reais em ~/Projetos/notchestra-teste**
- `20261008-184233-1412` (passo 6, sem revisão final): maestro `claude-opus`, 3 tarefas (calc.py, testes, README), t1 e t3 ao mesmo tempo, t2 depois do merge de t1. t3 falhou porque o revisor `claude-sonnet` "alterou" `.claude-flow/`; com `--auto-approve` foi refeita com `kiro-haiku → gemini-pro` e aprovada. `completed`, 10 testes OK no branch, checkout do projeto intacto.
- `20261008-195359-1f28` (com revisão final): 2 tarefas em paralelo (greet.py com testes e .gitignore). t1 falhou na rodada 2 porque o revisor `gemini-pro` rodou os testes e deixou `__pycache__/`; refeita com `kiro-sonnet` e aprovada. A revisão final do `claude-opus` falhou por `.claude-flow/` no worktree de integração; com `--auto-approve` terminou `notApproved` com o motivo.

**Achados que precisam de você**
- O plugin `ruflo` (claude-flow) do Claude grava `.claude-flow/` na pasta onde o `claude` roda. Todo revisor ou maestro Claude falha por isso em pastas sem `.claude-flow/` no gitignore. Sugestão: pôr `.claude-flow/` no gitignore global (`~/.config/git/ignore`) ou desativar o plugin no modo `-p`. Não mexi na sua config.
- Revisores que rodam testes Python criam `__pycache__/`. Sugestão: `PYTHONDONTWRITEBYTECODE=1` no `environment` dos agentes revisores no agents.json, ou `.gitignore` nos projetos. Não mudei o agents.json padrão por isso; vale decidir.

**Decisões**
- Branch de tarefa com hífen (`orq-<id>-t1`), porque o git não permite `orq-<id>` e `orq-<id>/t1` juntos.
- Merge assim que a tarefa é aprovada (não no fim), para as dependentes partirem da integração já com ela.
- Pasta suja não bloqueia a orquestra (worktrees partem do HEAD); o compositor avisa que as mudanças ficam de fora.
- Edição do plano volta por `OrchestraControl.submit` e não pelo `ApprovalResponse`, para o pedido continuar genérico (Discord aprova sem editar).
- `autoApprove` também decide falhas: uma nova tentativa com outro agente, depois pula; na revisão final, mantém o resultado.
- Uma orquestra ao vivo por vez no app; execução simples e orquestra podem rodar juntas. Na ilha, decisão pendente da orquestra sempre aparece; senão a execução simples ganha.
- O status "falhou no último teste" do roteador ainda não é preenchido pelo app (só instalado e cota).

**Não verificado**
- Ilha e tela com uma orquestra real no app (só a CLI rodou de verdade; o app foi conferido com snapshots e os checks).
- Cliques reais no painel do DynamicNotchKit (Aprovar e Ver na ilha), atalho ⌘↩ do Aprovar plano, menus de agente nos cartões.
- Conflito de merge com agentes reais (só com o agente falso).

**O que o Breno precisa conferir na tela**
1. Sidebar > Orquestras: a orquestra que a CLI rodou (`20261008-195359-1f28`) aparece com "Sem aprovação final" e 2/2. A partitura mostra os cartões, a revisão final com o motivo e o branch.
2. Clicar num cartão abre a execução da tarefa (terminal, diff, veredito). "Voltar para a partitura" e ⌘[ voltam.
3. Nova execução (⌘N) > "Orquestra": o texto vira "Pedido", aparece o painel com o maestro, paralelas, rodadas e "Aprovar o plano sem perguntar". Numa pasta suja, aviso laranja e o botão Planejar continua liberado.
4. Planeje um pedido pequeno no notchestra-teste sem aprovar automaticamente. Durante o planejamento a tela mostra "Maestro planejando" com as últimas linhas.
5. Com o plano pronto: a ilha mostra "Plano pronto · N tarefas" com Ver e Aprovar (confira se o primeiro clique funciona com outro app na frente) e chega uma notificação.
6. Ver abre a janela no modo aprovação. Troque o executor de um cartão, edite um título, mude a complexidade (o roteador escolhe de novo os que você não mexeu), selecione um cartão e edite os critérios, crie uma dependência circular (o Aprovar trava com a mensagem), desfaça, remova e adicione uma tarefa. Aprovar plano (⌘↩).
7. Rodando: a ilha compacta mostra o agente e "4/7"; com o ponteiro em cima, "Orquestra 4/7 · Kiro T3 · …" e as tarefas. Os LEDs dos cartões acendem na cor do canal de quem trabalha.
8. Pausar: nada novo começa, as tarefas em andamento terminam. Retomar volta. Cancelar para tudo, sem processos de agente sobrando (`ps`), e os branches ficam (`git branch --list 'notchestra/*'`).
9. Se uma tarefa falhar: painel "T… falhou e precisa de decisão" na tela e na ilha. Teste "Tentar com outro agente" e "Pular tarefa" (as dependentes viram puladas).
10. No fim: resultado na ilha por 5 s, notificação, e `git log --graph notchestra/orq-<id>` com um merge por tarefa. Seu checkout e o main não mudaram.

**Próximo passo**
- Breno conferir a lista acima e decidir os dois achados (claude-flow e `__pycache__`). Depois, revisão da Fase 4 e Fase 3.4 (identidade visual, já com a partitura).

---

## 2026-10-08 · Fechamento da Fase 4 (Kiro)

**Feito** (um commit por item; `scripts/test.sh` com 469 testes e `scripts/build-app.sh` verdes a cada passo)
1. Bytecode do Python (553f89e). `PYTHONDONTWRITEBYTECODE=1` no `environment` de todas as entradas de `examples/agents.json` (é o arquivo que o app copia na primeira abertura). Seu agents.json não foi tocado. Na página Agentes, o campo Ambiente mostra "Sugestão: PYTHONDONTWRITEBYTECODE=1" com "Adicionar" quando falta; o botão só muda o rascunho, o arquivo muda ao Salvar (`AgentEnvironmentSuggestion`).
2. Pastas de ferramentas (689197f). `IgnoredPaths`, padrão `[".claude-flow/"]`, em `settings.json` (`ignoredPaths`) e em Ajustes > "Pastas de ferramentas dos agentes" (uma por linha, sem curingas, salva ao sair do campo). O `WorkspaceGuard` (revisor e maestro) não confere nem desfaz esses caminhos; o checkpoint da rodada e o commit de conflito usam `git add -A` com exclusão; não contam como sujeira no review-loop, review-once e compositor. 10 testes, inclusive o `fake-reviewer.sh` criando `.claude-flow/x` (aprova, a pasta fica) e o review-loop com executor e revisor criando a pasta (nada dela no branch). O `fake-executor.sh` ganhou `FAKE_SIDE_EFFECT`.
3. "Falhou no último teste" (e4a40cf). `AgentCheckLog` em `agent-checks.json`: o Testar da página Agentes e o `notchestra agents check` gravam o resultado com uma impressão digital da definição (editar o agente descarta o resultado). O compositor e o `notchestra orchestrate` passam `failedLastCheck` ao roteador.
4. Telas (6745799, 912e18b, 05d9a2c).
   a. Ilha com o ponteiro em cima: "Orquestra 4/7" fixo e os agentes truncados numa linha só; as linhas de baixo continuam listando cada tarefa.
   b. `DemoOrchestra` passa pelo roteador de verdade (política padrão, Codex não instalado). T1 agora é Kiro · Sonnet revisado por Gemini · Pro, e os motivos dos cartões são os do roteador.
   c. Cabeçalho da partitura e ilha dizem quem revisa: "Kiro · Opus T3 · Claude · Sonnet revisando T4" (`OrchestraState.workingLabel`). Snapshots de `docs/screens/fase-4/` regenerados.

**Orquestra real em ~/Projetos/notchestra-teste** (`20261008-215100-aa2a`, "Criar slug.py com slugify(texto) e testes unittest")
- CLI sem `--auto-approve`: o plano foi aprovado respondendo "1" no terminal. Maestro e revisão final `claude-opus`.
- `--agents examples/agents.json`, porque o seu agents.json só tem kiro, claude, codex e gemini (sem `claude-opus` nem as variantes). `--routing /tmp/routing-fase4.json` para garantir um revisor Claude: t1 `gemini-flash → claude-sonnet`, t2 `kiro-haiku → gemini-pro`.
- Terminou `approved`: as duas tarefas aprovadas na rodada 1 e a revisão final do claude-opus aprovou (nas duas orquestras anteriores, falhou por `.claude-flow/`). 15 testes passam no branch.
- Branch `notchestra/orq-20261008-215100-aa2a` só com README.md, slug.py e test_slug.py; nenhum commit desde a base tem `__pycache__`, `.pyc` ou `.claude-flow`. Um merge por tarefa.
- Checkout do notchestra-teste igual ao de antes (branch `notchestra/20261008-130847-bae8`, `hello.py` e `.claude-flow/` não rastreados, HEAD e main em 48a3ef1). Worktrees removidos.
- O claude-sonnet teve um comando recusado (aviso `permissionDenied`: `git diff …; python3 -c …` composto, fora do `--allowedTools`). Não afetou o veredito.

**Decisões**
- A lista de ignorados vale também para o compositor, para `.claude-flow/` sozinho não bloquear "Iniciar" por pasta suja.
- Sem curingas na lista: entradas são comparadas literalmente e viram pathspecs `:(top,exclude,glob)**/<nome>/**`.
- O resultado do teste é por definição de agente, não por executável: mudar só o modelo também descarta o teste antigo.
- O PROGRESSO anterior pedia para decidir os dois achados. Resolvi no app (item 1 e 2); não mexi no seu gitignore global nem no plugin.

**Não verificado**
- A seção de Ajustes e a sugestão na página Agentes não estão nos snapshots (só no build). Não abri o app.
- Orquestra pelo app (só pela CLI de novo). Ilha e cabeçalho com "revisando" só nos snapshots.
- Se o claude-sonnet gravou `.claude-flow/` no worktree desta vez: os worktrees foram limpos. A evidência é a revisão final do claude-opus, que agora passou no mesmo cenário em que falhava.

**O que o Breno precisa conferir na tela**
1. Agentes: escolha Kiro (do seu agents.json, sem o ambiente). Embaixo de Ambiente aparece a sugestão; "Adicionar" põe a linha no campo, o cartão fica "Alterado" e Salvar grava. Para agentes que já têm a variável, a sugestão some.
2. Ajustes (⌘,) > "Pastas de ferramentas dos agentes": mostra `.claude-flow/`. Adicione uma linha, clique fora e confira `settings.json`. Uma linha com `*` aparece em laranja como "não será usado". "Restaurar padrão" volta.
3. Agentes > Testar num agente que falha (por exemplo um executável errado salvo): numa nova orquestra, o plano mostra esse agente em "Pulados: … (falhou no último teste)". Testar de novo com sucesso tira a marca.
4. Rodando uma orquestra no app: com o ponteiro na ilha, a linha de cima nunca quebra; o cabeçalho da partitura mostra "X revisando T…" quando o revisor trabalha.
5. Compositor numa pasta só com `.claude-flow/` não rastreado: não aparece aviso de pasta suja.
6. Se quiser as variantes (`claude-opus` etc.) e o `PYTHONDONTWRITEBYTECODE` no seu agents.json, copie as entradas de `examples/agents.json` ou use a sugestão da página Agentes.

**Próximo passo**
- Breno conferir a lista. Depois, revisão da Fase 4 e Fase 3.4 (identidade visual).

---

## 2026-10-08 · Ajustes da Fase 4 vistos no app (Kiro)

**Feito** (um commit por item; `scripts/test.sh` com 473 testes e `scripts/build-app.sh` verdes a cada passo)
1. Recentes por projeto de origem (a07adee). Execução de tarefa de orquestra grava `orchestra` no `run.json` (`RunOrigin`: orquestra, tarefa, pasta do projeto) e `RunRecord.projectPath` usa essa pasta. A sidebar agrupa no projeto, o filtro do projeto inclui as tarefas, e o subtítulo na lista vira "notchestra-teste · Orquestra: crie 3 hellos… · T2". Migração dos registros antigos, sem apagar nada: na leitura, pelo `orchestra.json` (nada é gravado); se o `orchestra.json` não existe mais (as orquestras das 18h, 19h e 21h50 estavam só nos runs), pelo caminho `<orqId>/<tarefa>`, pelo branch `notchestra/orq-<orqId>-<tarefa>` e pelo `baseCommit` presente no repositório de um projeto conhecido. Nesse caso grava só a chave `orchestra` no `run.json` fechado. Nos seus dados: 9 runs ganharam a chave, e conferi contra uma cópia que o resto de cada `run.json` ficou igual. notchestra-teste agora tem 18 execuções e os t1…t5 sumiram da sidebar.
2. Rodapé da sidebar (1de701d). A lista e o "Ajustes" ficam num `VStack` com um separador, e o rodapé não fica mais por cima (`safeAreaInset` deixava as últimas linhas por baixo). No snapshot, a área de rolagem termina 49 pt acima da borda, onde fica o rodapé. Recentes mostra 8 projetos e "Ver todos (N)"/"Mostrar menos". Um projeto selecionado fora dos 8 continua aparecendo.
3. Revisor Claude roda comandos (0932d58, `docs/decisoes/0008`). `--allowedTools Read,Grep,Glob,Bash --disallowedTools Edit,Write,NotebookEdit` nas quatro entradas Claude do `examples/agents.json` e no `claude` do seu agents.json (backup em `Notchestra/backups/agents.json.before-0008-*`; só esse argumento mudou). Revisões reais no notchestra-teste (`reviews/20261008-225246-b86e` com examples e `20261008-225442-1502` com o seu): o Claude rodou `python3 hello.py`, citou a saída, `permission_denials` vazio, `git status` igual.
4. Idioma do veredito (46c3157). Revisor do review-loop, review-once e revisão final do maestro pedem resumo e issues no idioma do pedido. O plano do maestro pede títulos, descrições e critérios no idioma do pedido. Chaves do bloco e `severity` continuam em inglês. Revisão real `20261008-230037-2b74` (tarefa em português, critério em inglês): resumo e issue em português.
5. Snapshots (9be2b6b). `docs/screens/fase-4/15-sidebar-muitos-projetos-*` e `16-sidebar-ver-todos-*`, claro e escuro, com 12 projetos e três tarefas da orquestra do loja-online. `DemoFixtures.make(manyProjects:)`. O snapshot agora recorta as linhas da sidebar na área de rolagem; antes desenhava linhas preparadas fora da tela por baixo do rodapé, que o app não mostra.

**Decisões**
- Migração na leitura, sem reescrever os arquivos, exceto no caso sem `orchestra.json`, onde a busca pelo commit roda git e por isso o resultado fica gravado (só a chave nova).
- Bash sem filtro no revisor Claude, confiando no `WorkspaceGuard`. O Claude roda com as permissões do usuário, como o executor.
- A linha de idioma aponta para "o texto que o usuário escreveu", porque a tarefa de orquestra vem embrulhada em instruções em inglês.

**Não verificado**
- Não abri o app: a sidebar real (rolagem com o rodapé fixo, clique em "Ver todos") só foi vista nos snapshots.
- Orquestra nova pelo app, com o `orchestra` gravado de verdade nas tarefas (só os testes com agentes falsos).
- Plano do maestro em português com um maestro real (só o prompt mudou; a revisão real foi do review-once).
- Codex e Gemini revisando em português: a linha de idioma vai para eles também, mas só testei o Claude.

**O que o Breno precisa conferir na tela**
1. Sidebar > Recentes: notchestra-teste com 18 execuções, sem t1…t5. Em "Todas as execuções", as tarefas da última orquestra aparecem como "notchestra-teste · Orquestra: crie 3 hellos word em 4 linguagens diferente · T2".
2. Com mais de 8 projetos, "Ver todos (N)" e "Mostrar menos". Janela baixa: role a sidebar até o fim. "Ajustes" fica sozinho embaixo do separador, sem nada de Limites ou Orquestras por baixo.
3. Nova orquestra pelo app: os cartões e as execuções das tarefas continuam abrindo, e as tarefas novas contam no projeto.
4. Vereditos novos do Claude: dizem que rodaram o script ou os testes, e o painel Avisos não mostra "comandos negados".
5. Página Agentes > Claude Code: os argumentos novos (`--disallowedTools`) aparecem e o Testar passa.

**Próximo passo**
- Breno conferir a lista. Depois, Fase 3.4 (identidade visual).

---

## 2026-10-08 · Plano da madrugada (Claude)

**Achado**
- O prompt 08 tinha 11 passos. A Fase 4 entregou partitura e aprovação, mas não a saída ao vivo (stream-json, `role` e `why`) nem o Palco. Sem stream-json, o Claude e o agy não mostram nada enquanto trabalham.

**Plano**
- `docs/prompts/09-kiro-palco-e-fase-3-4.md` com 7 passos. 1 e 2 fecham a Fase 4 (saída ao vivo e Palco). 3 a 7 são a Fase 3.4 (tokens e componentes, janela principal, orquestra, mascote e ilha, movimento).
- `scripts/autopilot-noite.sh` roda os passos em sequência com o Kiro executando e o Claude revisando, até 3 rodadas, e para no primeiro passo não aprovado. Log em `~/Projetos/autopilot-noite-*.log`.
- `scripts/dev-agents.json`. Claude revisor com os argumentos do ADR 0008 e 60 min de limite. Kiro com 120 min.
- `.kiro/settings/` no `.gitignore`.

**Próximo passo**
- Breno conferir o log e o branch final de manhã. Depois, testes na tela de cada passo aprovado e merge no main.

---

## 2026-10-09 · Prompt 09, passo 1: saída ao vivo (Kiro)

**Feito** (`scripts/test.sh` com 500 testes e `scripts/build-app.sh` verdes)
- `OutputSpec.streamJSON` (`"format": "stream-json"`). `StreamJSONParser` transforma cada evento em linha tipada (`AgentDisplayLine`: texto, ferramenta, comando, erro): `✎ Edit caminho`, `• Read caminho`, `$ swift test`, `✗ …` para `tool_result` com `is_error` e `result` com erro. Linha que não é JSON vira texto. Resultado, `is_error` e `permission_denials` saem do último evento `result`; sem `result`, o texto mostrado vira a resposta.
- `AgentOutputFormatter` usado pelo review-loop, review-once e maestro. `RunEvent.agentOutput` ganhou `kind` (gravado só quando não é texto). O stdout cru continua em `*-raw-output.txt`.
- Terminal do detalhe: linhas formatadas, símbolo da ferramenta na cor do canal, `$` em cinza, erro em vermelho.
- `examples/agents.json`: as quatro entradas Claude com `--output-format stream-json --verbose` (argumentos do ADR 0008 mantidos) e as três do agy em `stream-json` (`result.response`, `result.denied_actions`). Formato conferido com `--help` e uma chamada real curta de cada (`docs/decisoes/0009`).
- `role` e `why` opcionais no `ScoreTask` e no prompt do maestro. `role` nos cartões da partitura ("T4 · TESTES"), `why` no modo aprovação ("Maestro: …") acima do motivo do roteador.
- Página Agentes: opção "Stream JSON" na saída.
- `Tests/Fixtures/fake-stream-json.sh` e `Tests/Fixtures/stream-json/*.jsonl` (Claude, Claude com erro, Claude sem `result` e cortado, agy). Testes do parser com evento quebrado, sem `result` e com `is_error`, e do review-loop com o agente falso.
- Snapshots em `docs/screens/fase-4/` regenerados, mais `17-terminal-stream-json-*` (claro e escuro).

**Decisões**
- agy também em stream-json: aceita o formato (agy 1.3.2), com eventos `event`/`step_update` em vez de `type`. O parser reconhece os dois pelas chaves, sem código por fornecedor.
- Edição só para ferramentas de arquivo (`Edit`, `Write`, `write_to_file`…). As outras usam `•`.

**Não verificado**
- Não abri o app. A saída ao vivo de um Claude ou agy real só foi vista pela CLI (chamadas curtas), não no terminal do app.
- Codex e Kiro continuam em texto, sem mudança.

**O que o Breno precisa conferir na tela**
1. Copie as entradas `claude*` e `gemini*` de `examples/agents.json` para o seu agents.json (o seu não foi alterado). Página Agentes > Claude Code mostra a saída "Stream JSON" e o Testar passa.
2. Rode uma execução com Claude revisando: na aba "claude · revisor", as linhas aparecem enquanto ele trabalha (`$ git diff …` em cinza, `• Read …` com o ponto laranja, falhas em vermelho), nunca JSON cru. O veredito e os avisos de "comandos negados" continuam iguais.
3. O mesmo com Gemini revisando (agy).
4. Nova orquestra: os cartões da partitura mostram "T2 · API" quando o maestro escreve `role`, e o modo aprovação mostra "Maestro: …" antes de "Roteador: …".

**Próximo passo**
- Passo 2 do prompt 09 (Palco).

---

## 2026-10-09 · Prompt 09, passo 2: Palco (Kiro)

**Feito** (`scripts/test.sh` com 528 testes e `scripts/build-app.sh` verdes)
- Núcleo em `Orchestra/Stage/`, com testes: `LineRing` (buffer circular de 14 linhas por agente), `LineRate` (linhas/s e medidor), `UpdateThrottle` (máximo de 10 atualizações/s), `OrchestraStage` (log do executor e do revisor, última ação por agente, arquivos editados, +/−, vereditos, merge), `StageLayout` (ordem dos tiles, estados, "Concluídas", pips, 2 ou 3 colunas), `MaestroSummary` (faixa do maestro) e `OrchestraViewChoice` (Palco ou Partitura).
- Seletor `Palco | Partitura` no cabeçalho. Abre no Palco durante a execução e na Partitura na aprovação e no fim.
- Faixa do maestro com LED âmbar no lugar do mascote, estado, última linha, progresso com pips, onda e tempo. Tiles com LED, `T3 · UI`, agentes, pill, `R2/3 · 06:31`, 10 linhas do log em SF Mono, medidor, +/− e pips. Na revisão, dois LEDs, o log do revisor e a aba Revisor | Executor. Decisão com Outro agente, Pular e Ver. Falhou em vermelho. Mesclada fica verde por 2 s e depois vira chip.
- Clique ou Enter abre a execução, Esc ou ⌘[ volta ("Voltar ao palco"), ⌘1 a ⌘9 focam os tiles.
- Ilha com o ponteiro em cima: "Kiro · Sonnet T2 · $ npm test -- auth" por agente ativo.
- `DemoStage` com log ao vivo falso. Snapshots `18-palco-rodando`, `19-palco-revisando`, `20-palco-decisao`, `21-palco-concluidas` e `22-palco-execucao-da-tarefa`, claro e escuro, em `docs/screens/fase-4/`. As outras telas da fase 4 foram regeneradas porque o cabeçalho ganhou o seletor. 12 e 13 da ilha agora usam a orquestra do palco.

**Decisões**
- O palco é um tipo separado do `OrchestraState`. Linhas de saída não mexem mais no estado, na ilha nem nas notificações, só no palco, que é publicado no máximo 10 vezes por segundo.
- O +/− vem dos commits de rodada do run (a cada 3 s). Antes do primeiro commit, o tile mostra só a contagem de arquivos editados.
- As cores do palco ficam em `StageStyle` (valores do MASTER) até o tema do passo 3.

**Não verificado**
- Não abri o app. Palco com agentes reais, o throttle com saída rápida e os atalhos de teclado só foram vistos nos testes e nos snapshots.
- A cota gasta por agente na faixa do maestro (canvas e ORQUESTRA.md) não entrou. O passo 2 do prompt 09 não pede.
- Orquestras lidas do disco (CLI ou já terminadas) aparecem no palco sem log, porque a saída ao vivo não fica no `events.jsonl`.

**O que o Breno precisa conferir na tela**
1. Nova orquestra pelo app: depois de aprovar, a tela abre no Palco. O seletor troca para a Partitura e volta.
2. Tiles com as linhas aparecendo ao vivo, sem travar a janela, com "N linhas/s" e o medidor caindo para 0 quando o agente para.
3. Quando o revisor entra, aparecem os dois LEDs e o log do revisor. A aba "Executor" volta para o log do executor.
4. Tarefa que falha: o tile âmbar vai para o começo. Outro agente e Pular funcionam, Ver abre a execução.
5. Tarefa mesclada: contorno verde por cerca de 2 s, depois chip em "Concluídas" com o commit.
6. ⌘1 a ⌘9 marcam um tile, Enter abre a execução, Esc volta ao palco. Com a busca do terminal aberta, Esc fecha só a busca.
7. Ilha com o ponteiro em cima durante a orquestra: uma linha por agente com a última ação.
8. No fim a tela volta para a Partitura com o resultado.

**Próximo passo**
- Passo 3 do prompt 09 (tokens e componentes, Fase 3.4).

---

## 2026-10-09 · Prompt 09, passo 3: tokens e componentes da Fase 3.4 (Kiro)

**Feito** (`scripts/test.sh` com 545 testes e `scripts/build-app.sh` verdes)
- Núcleo, com testes: `Design/Motion` (springs `entrada` 0.35·0.80, `resposta` 0.25·1.00, `troca` 0.30·0.90, `cascata` com 30 ms entre itens; com "Reduzir movimento" tudo vira fade de 150 ms e a cascata perde o atraso), `MotionCurve` e `MeterReading` (nível 0…1, segmentos aceso, parcial ou apagado, sobe em 80 ms e desce em 600 ms, parado com "Reduzir movimento").
- `color` opcional (hex) no agents.json. `AgentChannel.of(agent)` usa a cor quando válida e, senão, o padrão do MASTER por id, executável ou família. Cada canal tem o texto do tema claro (`#5B48D6` etc.); cor própria ganha uma variante escurecida. O editor grava e remove a chave `color`.
- App, `App/Notchestra/Design/`: `Theme` com todos os tokens do MASTER (superfícies, texto, acento e estados, LED apagado, trilho, canais), claro e escuro, tipografia (título, seção, corpo, rótulo serigrafado, pill, mono), raios e espaçamento. `Theme+Motion` converte as curvas do núcleo em animações (`.theme(_:reduceMotion:)`, `.themeAnimation`, `withThemeAnimation`, `.cascade(index:)`).
- Componentes: `LED`, `ChannelMeter` (vertical em segmentos 4×12 e horizontal em barra), `LimitBar`, `RoundPips` (14×4) e `RoundTimelinePips` (26×6 por agente), `StatePill`, `SilkLabel` e `themePanel` (brilho interno no escuro, sombra no claro, borda na cor do canal).
- Página Agentes: campo "Cor" com a paleta do MASTER, seletor livre, hex e "Padrão". Hex inválido aparece como erro do campo.
- Cores soltas trocadas pelos tokens: o palco usa os componentes novos (`StageStyle` virou só `StageClock`), `StatusColor` aponta para os tokens (rodando e aviso agora em âmbar, não azul), botão principal e seleção de arquivo em âmbar com texto escuro, terminal com as cores do MASTER, ilha, ajustes, partitura e sessões.
- Snapshots em `docs/screens/fase-3-4/`, claro e escuro: `01-galeria-componentes`, `02-agentes-cor` e `03-agentes-cor-invalida`. Conferidos com o MASTER e as cores de `Janela.dc.html`, `JanelaClaro.dc.html` e `Palco.dc.html`.

**Decisões**
- Os tokens são `Color` dinâmicos (NSColor com provedor por aparência). Conferi que resolvem pelo `colorScheme` do SwiftUI também no `ImageRenderer` da ilha. Onde o conteúdo força o escuro (logs do palco), há `Theme.terminal(for:)`.
- O terminal do detalhe fica com o `terminal` do escuro (`#0C0C0E`) nos dois temas por enquanto. Ele mistura AppKit e SwiftUI com o escuro forçado, e o grafite quente do claro entra com o redesenho do passo 4.
- As animações que já existiam (ilha, resultado) não foram trocadas pelas springs novas. Isso é o passo 7. Os medidores do palco já usam a subida e a queda novas.
- Telas das fases anteriores não foram regeneradas. As cores mudaram pouco (âmbar no lugar do azul em "rodando", pills de 11 pt).

**Não verificado**
- Não abri o app de verdade. O seletor de cor do sistema (`ColorPicker`) e a gravação no agents.json só foram vistos em teste e snapshot.
- O comportamento com "Reduzir movimento" ligado só foi testado no núcleo.

**O que o Breno precisa conferir na tela**
1. Agentes > Claude Code > Cor: clicar numa bolinha da paleta, escolher outra no seletor, digitar um hex. Salvar, e o LED, o rótulo e o medidor do agente no palco, nos limites da barra lateral e nas abas do terminal mudam para a cor nova. "Padrão" volta para `#E8795A` e tira a chave `color` do agents.json.
2. Digitar "roxo" no hex: aparece o erro e Salvar fica desligado.
3. Modo claro e escuro: botão "Nova execução" âmbar com texto escuro, execuções rodando com ícone âmbar (antes azul), arquivo selecionado na lista em âmbar.
4. Palco rodando: os medidores sobem rápido e caem devagar quando o agente para. Com Ajustes do Sistema > Acessibilidade > Tela > Reduzir movimento, os medidores ficam parados no valor.
5. Terminal do detalhe: texto em `#C9C9D0`, busca em âmbar.

**Próximo passo**
- Passo 4 do prompt 09 (janela principal no visual novo).

---

## 2026-10-09 · Prompt 09, passo 4: janela principal no visual novo (Kiro)

O autopilot da madrugada parou neste passo por tempo limite (2 h na rodada 1), antes do commit. Esta sessão terminou o trabalho e commitou.

**Feito** (`scripts/test.sh` com 555 testes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- MASTER aplicado na sidebar, lista de execuções (chips Todas, Rodando, Aprovadas e Falhas, pips por rodada), detalhe da execução (cabeçalho com projeto e branch, faixa com os dois agentes e "Rodadas", terminal, veredito, arquivos com barra +/−, avisos), diff, compositor (simples e orquestra), Agentes, Ajustes e sessões interativas. Modo claro console bege completo. O terminal continua escuro nos dois modos (grafite quente `#1C1B19` no claro).
- Limites na sidebar com a `LimitBar` nova (3 pt, cor do canal, âmbar acima de 80%).
- Núcleo, com testes (`RunWindowDisplayTests`): `RunLocation`, `RoundTimeline`, `RunAgentCard`, `RunListFilter` e `ChangeBar`.
- Tarefa de orquestra: o cabeçalho mostra `LOJA-ONLINE · T3` e `base → notchestra/orq-…-t3`. "Abrir pasta", "Terminal" e o clique no nome abrem a pasta do projeto, não o worktree. "Arquivos alterados" e o diff também leem o git na pasta do projeto, porque o branch da tarefa fica lá depois que o worktree é apagado.
- Faixa branca em cima do detalhe do agente (17, e também 02 e 21): o `ScrollView` do `FilledScrollView` encostava na área segura do topo, crescia por baixo da barra de título e o recorte da borda de rolagem apagava essa faixa (pixels transparentes). Agora ele fica 1 pt abaixo da borda.
- "Rodadas" com 4 ou 5 rodadas: os segmentos encolhem (26, 16 ou 10 pt) em vez de cortar R4 na borda. Só rola se nem 10 pt couber.
- Cores do sistema trocadas pelos tokens: arestas do `ScoreGraphView`, editor do modo aprovação (`textBackgroundColor`), busca do terminal, textos `.primary` do compositor e dos Ajustes, e os links "Mostrar cópia do settings.json anterior" e "Ativar…" (antes azul do sistema, agora `accentText`).
- Snapshots `04` a `24` em `docs/screens/fase-3-4/`, claro e escuro, mais `01` a `03` regenerados. Comparados com `Janela.dc.html`, `JanelaClaro.dc.html`, `Main.dc.html` e `Compositor.dc.html` renderizados no Chrome headless.

**Decisões**
- A sidebar fica visível no compositor. No `Compositor.dc.html` ela vira uma faixa de ícones. Aqui o compositor só ocupa o lugar da lista.
- "Inserir modelo" e "@ arquivo" no campo da tarefa (canvas do compositor) não entraram. São funções novas, não visual.
- O mascote dos canvas fica para o passo 6.
- Telas da orquestra (palco, partitura, aprovação) e a ilha ainda têm `.secondary` do sistema. Elas são dos passos 5 e 6.

**Não verificado**
- Não abri o app de verdade. Tudo foi visto nos snapshots e nos checks automáticos.
- Não sei se a faixa branca aparecia também na janela real ou só na captura fora da tela. A correção vale para os dois casos.
- O toggle dos Ajustes aparece cinza nos snapshots porque a janela fora da tela não fica ativa. Na tela ele deve ficar âmbar (`.tint(Theme.accent)`).
- "Arquivos alterados" de uma tarefa de orquestra já terminada só foi conferido pelo código. A demo não tem repositório git de verdade.

**O que o Breno precisa conferir na tela**
1. Modo claro e escuro em todas as páginas: sem branco do sistema, sem faixa clara no topo de Agentes e Nova sessão.
2. Uma execução com 5 rodadas: "Rodadas" mostra R1 a R5 inteiros. Clique numa rodada para filtrar e em "Todas" para voltar.
3. Tarefa de uma orquestra já terminada: cabeçalho com o projeto e o branch da tarefa. "Abrir pasta" e "Terminal" abrem o projeto. "Arquivos alterados" e o diff carregam, sem erro de pasta.
4. Sidebar: barra de limite fina na cor do agente, âmbar acima de 80%.
5. Ajustes: toggle âmbar ligado, link "Mostrar cópia…" em âmbar.

**Próximo passo**
- Passo 5 do prompt 09 (orquestra no visual novo), pelo autopilot.

---

## 2026-10-09 · Prompt 09, passo 5: orquestra no visual novo (Kiro)

**Feito** (`scripts/test.sh` com 563 testes e `scripts/build-app.sh` verdes)
- Núcleo, com testes (`ScoreCardTests`): `ScoreCard` dá o tom do cartão da Partitura (executando, revisando, decisão, falhou, mesclada, na fila, parada), o agente que trabalha agora e os pips de rodada.
- Cabeçalho da orquestra como no `Palco.dc.html`: `PROJETO · ORQUESTRA` com base e branch em SF Mono, título de 24 pt, seletor `Palco | Partitura` próprio (trilho `panel`, escolhido em `control`), Pausar em `themeSecondary` e Cancelar em `themeDanger`. Fora do Palco aparece a linha de estado (pill, `4/7`, tempo e um LED por agente ativo). No Palco ela some, porque a faixa do maestro já mostra isso.
- A tela da orquestra usa o fundo `window` (no escuro ela estava com o fundo claro do sistema).
- Palco: tiles e faixa do maestro em `card` (`#17171B`) como no canvas, caixa de decisão e pill de espera em `inset`, botões dos tiles com `ThemeButtonStyle`, relógio `R1 · 03:12`, chip de "Concluídas" com ✓, `SeverityBadge` reaproveitado.
- Partitura: cartões com LED (dois LEDs na revisão), `T3 · UI` serigrafado na cor do canal, `StatePill`, agentes em SF Mono nas cores do canal, último veredito com ✓/✗ e `RoundPips`. A borda e o anel acendem na cor do canal do agente que trabalha (executor ou revisor). Decisão em âmbar, falha em vermelho. Linhas do grafo com `success`.
- Modo aprovação: cartões editáveis com rótulo serigrafado, LED apagado, menus de agente na cor do canal, `MAESTRO` e `ROTEADOR` serigrafados; inspetor com rótulos serigrafados, campos `themeField` e dependências em `FilterChip`; rodapé em painel com Adicionar, Recusar (`themeDanger`) e Aprovar plano (`themePrimary`).
- Painel de decisões: `DetailPanel` com contorno âmbar, pill "Precisa de você" e botões por papel (principal âmbar, destrutivo vermelho). Resultado com `StatePill`, uma revisão final por onda e as issues com `SeverityBadge`.
- Snapshots `25` a `34` em `docs/screens/fase-3-4/`, claro e escuro (palco rodando, revisando, decisão e concluídas; partitura do palco, rodando, concluída e com decisão; plano para aprovar e editando tarefa). Conferidos com `Palco.dc.html`.

**Decisões**
- O cartão da Partitura mostra o id do agente (`kiro-sonnet → gemini-pro`), igual ao tile. Nome e modelo ficam no tooltip. A rodada está nos pips.
- No cartão a pill de decisão diz "Decisão" ("Precisa de você" não cabe com o rótulo em 252 pt). Os cartões passaram de 224 para 252 pt.
- O LED âmbar provisório do maestro continua. O mascote é o passo 6.

**Não verificado**
- Não abri o app de verdade. Tudo foi visto nos snapshots.
- Em telas estreitas, rótulos longos de tile (`T5 · MIGRAÇÃO`) ainda podem cortar com reticências ao lado da pill e do relógio.

**O que o Breno precisa conferir na tela**
1. Orquestra no modo escuro: fundo grafite em toda a tela, sem área clara atrás do cabeçalho.
2. Seletor `Palco | Partitura`: troca a vista. No Palco não há a linha de estado; na Partitura ela aparece com pill, `4/7`, tempo e LEDs.
3. Partitura durante a execução: o cartão do agente que trabalha tem a borda na cor dele; quando o revisor entra, a borda troca para a cor do revisor e aparecem os dois LEDs.
4. Tarefa que falha: o painel âmbar com "Tentar com outro agente" em âmbar e "Cancelar tudo" em vermelho; o cartão com contorno âmbar e pill "Decisão".
5. Modo aprovação: menus "faz" e "revisa" na cor do canal; dependências como chips; Aprovar plano (⌘↩).

**Próximo passo**
- Passo 6 do prompt 09 (mascote e ilha).

---

## 2026-10-09 · Passo 5 e Fase 4.1 planejada (Claude)

- Passo 5 do prompt 09 aprovado pelo Claude (bd9d258). O autopilot marcou falha porque o revisor alterou `Package.resolved` depois de aprovar; a proteção desfez. O critério do revisor agora proíbe comandos que alteram arquivos versionados.
- Pedido do Breno: o orquestrador escolhe o modelo mais eficiente para cada tarefa e, entre os que fazem bem, o mais barato. Tela mais simples, workflow claro e terminal separado por agente.
- `docs/prompts/10-kiro-fase-4-1-eficiencia.md` com os passos 8 a 10. `scripts/autopilot-noite.sh` agora vai até o passo 10.

**Próximo passo**
- `caffeinate -dims scripts/autopilot-noite.sh 6 10`.

---

## 2026-10-09 · Prompt 09, passo 6: mascote e ilha (Kiro)

**Feito** (`scripts/test.sh` com 583 testes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`MascotTests`, `IslandModeTests`): `Mascot.name = "Maestro"` (constante única), `MascotPose` com os cinco estados do MASTER derivado da execução, da orquestra e do modo da ilha, `BatonMotion` (a batuta bate a cada linha de saída, para depois de 1,2 s quieta, nunca em loop; parada com "Reduzir movimento"), `OrchestraStage.lineCount` e `IslandMode.resultStays` (sem aprovação ou falha fica até decidir).
- `MascotView` em Shapes do SwiftUI, sem imagem, com olhos, gravata, batuta e contorno de cada estado como no `Notch.dc.html`.
- Ilha nos seis estados do canvas, com o mascote no lugar do monograma: compacta (mascote + LED do canal, medidor + `R2/3`), expandida ("Claude Code está revisando", tarefa, `R2/3`, tempo, última linha, um canal por agente, Abrir e parar), pedindo autorização (plano ou tarefa da orquestra, contorno âmbar), aprovado (contorno verde, Ver diff, some em 5 s), sem aprovação (contorno vermelho, Fechar e Abrir execução, fica até decidir) e limites ("LIMITES AGORA · nada rodando"). A orquestra compacta mostra mascote, um LED por agente e `4/7`.
- Mascote na faixa do maestro do Palco (batuta guiada pelas linhas do palco), no painel "Maestro planejando" e nos estados vazios (lista de execuções, orquestras, palco sem tarefas, nada selecionado).
- Snapshots em `docs/screens/fase-3-4/`, claro e escuro: `35-mascote`, `36` a `43` (ilha: compacta, expandida, pedindo plano e tarefa, aprovado, sem aprovação, limites, orquestra no hover; cada um no notch e flutuante), `44-lista-vazia`, `45-orquestras-vazia`, `46-palco-sem-tarefas`, `47-maestro-planejando`. `01` a `34` regenerados (o palco agora tem o mascote). Comparados com `Notch.dc.html`.

**Decisões**
- "Pedindo autorização" do canvas mostra um comando do Kiro. Esse pedido não existe no app; a ilha usa o mesmo estado para o plano pronto e a tarefa que precisa de decisão da orquestra.
- "Mais 1 rodada" (estado 5 do canvas) é função nova e não entrou. Ficaram Fechar e Abrir execução. "Ver diff" abre a execução, onde ficam os arquivos e o diff.
- Sem execução, ou execução cancelada, o mascote fica em "Ouvindo", parado.
- Botões da ilha voltaram para os do sistema (`.bordered`, texto âmbar no principal): com o estilo próprio, o `check-integrations` mostrou que o primeiro clique em "Abrir" se perdia, porque o painel da ilha nunca fica key.
- O contorno colorido é desenhado por dentro da borda da ilha (a sombra externa do canvas cairia fora da janela do notch).
- As animações de entrada do resultado saíram; movimento é o passo 7.

**Não verificado**
- Não abri o app de verdade. O contorno no notch físico, o alinhamento com a borda do DynamicNotchKit e a batuta batendo ao vivo só foram vistos em snapshot e no código.
- "Reduzir movimento" só foi testado no núcleo.

**O que o Breno precisa conferir na tela**
1. Execução rodando: no notch, mascote e LED na cor do executor à esquerda, medidor e `R1/3` à direita. A batuta bate enquanto o Kiro escreve e para quando ele fica quieto. Com o revisor, olhos em traço e batuta abaixada.
2. Passar o mouse: título "Claude Code está revisando", tarefa, `R2/3`, tempo, última linha e os dois canais.
3. Execução reprovada: contorno vermelho, mascote "Desafinou", a ilha não some sozinha. Fechar esconde; Abrir execução abre a janela.
4. Execução aprovada: contorno verde, mascote "Bravo", some em 5 s.
5. Orquestra com plano pronto ou tarefa que falhou: contorno âmbar, mascote "Pedindo", Aprovar e Ver funcionam com um clique.
6. Palco: mascote na faixa do maestro, batuta seguindo a saída dos agentes. Ajustes do Sistema > Acessibilidade > Tela > Reduzir movimento deixa o mascote parado.
7. Listas vazias e orquestra sem tarefas no palco com o mascote.

**Próximo passo**
- Passo 7 do prompt 09 (movimento).

---

## 2026-10-09 · Prompt 09, passo 7: movimento (Kiro)

**Feito** (`scripts/test.sh` com 595 testes em 93 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`MotionTests`, `MotionRulesTests`, `SlideDirectionTests`, `MeterBallisticsTests`): `Motion` com as springs do MASTER (entrada 0.35 · 0.80, resposta 0.25 · 1.00, troca 0.30 · 0.90), cascata de 30 ms, hover 1.02, pressionar 0.97, entrada de 0.94. `MeterBallistics` faz o medidor como VU: sobe em 80 ms, desce em 600 ms, retoma do nível que está na tela e salta direto com "Reduzir movimento". `SlideDirection` dá o lado da troca.
- App: `MotionModifiers.swift` (`hoverLift`, `pressMotion`, `cascadeList`/`cascadeItem`, `entranceTransition`, `themeEntrance`, `themeSwap`, `VUMeterLevel`), ligados nas listas, cards, botões, painéis, compositor, ilha e medidores.
- Troca de execução com `troca`, deslizando na direção da navegação (`MainWindowModel.runSwap`).
- Snapshot `48-movimento`, claro e escuro: hover, pressionado, ilha crescendo, cascata em 0/60/200 ms, colunas do VU e as três direções da troca. `01` a `47` regenerados e conferidos.

**Decisões**
- A cascata para em 12 itens e numa janela de 0,5 s; itens depois disso entram de uma vez.
- Com "Reduzir movimento" tudo vira fade de 150 ms, sem escala nem deslize, e os medidores saltam.
- O medidor VU só pede quadros enquanto se mexe (`TimelineView` pausado quando assenta). Nada fica em loop parado.
- A troca é vertical na lista de execuções e horizontal entre o palco e a tarefa da orquestra.
- Snapshots mostram o movimento parado: `rendersMotionStill` no ambiente, animações desligadas na captura, e a captura espera a lista, o detalhe e os arquivos alterados carregarem.
- Botões da ilha seguem `.bordered` do sistema (o primeiro clique se perdia com estilo próprio, ver passo 6).

**Não verificado**
- Não abri o app de verdade. Nenhuma animação foi vista em movimento, só os quadros-chave do `48-movimento` e o código.
- `16-compositor-orquestra` mostra "Verificando..." na pasta, igual ao commit anterior (não é do passo 7).

**O que o Breno precisa conferir na tela**
1. Passar o mouse num card da lista de execuções, num tile do Palco e num card da Partitura: cresce para 1.02 e a borda acende, sem atraso.
2. Clicar e segurar um botão: encolhe para 0.97 e volta ao soltar.
3. Selecionar uma execução: o destaque do card muda com `resposta`, rápido e sem balanço.
4. Trocar de execução clicando ou com ↑/↓: o detalhe entra por baixo indo para a próxima e por cima indo para a anterior.
5. Do Palco abrir a tarefa da orquestra: desliza para a esquerda; voltar desliza para a direita.
6. "Nova execução": o compositor cresce a partir do botão, no canto de cima à esquerda.
7. Painéis e folhas entrando: painéis do detalhe da execução, inspetor de aprovação da Partitura e detalhe da sessão crescem de 0.94 com fade.
8. Ilha: ao expandir e ao mostrar o resultado, cresce a partir do notch.
9. Cascata de 30 ms ao abrir: lista de execuções, agentes, orquestras, critérios do compositor, cards das rodadas, problemas do veredito e tiles do Palco. Listas longas não demoram mais que meio segundo.
10. Medidor VU (cards dos agentes, Palco e ilha): sobe rápido quando o agente escreve e desce devagar quando para; fica parado quando o agente está quieto.
11. Ajustes do Sistema > Acessibilidade > Tela > Reduzir movimento: tudo acima vira fade curto, sem escala nem deslize, e os medidores pulam direto para o valor.
12. Com nada rodando, deixar a janela e a ilha abertas por um tempo: nada se mexe e o uso de CPU fica perto de zero.

**Próximo passo**
- Passo 8 do prompt 10, pelo autopilot.

---

## 2026-10-10 · Prompt 10, passo 8: roteador por eficiência e custo (Kiro)

**Feito** (`scripts/test.sh` com 627 testes em 96 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`RouterProfilesTests`, `ModelProfilesTests`, `TransientRetryTests`, `IgnoredPathsTests`): `ModelProfile` e `ModelProfiles` (`models.json` em Application Support, padrão embutido, `examples/models.json`; nível 1 a 3 por tipo, custo de entrada e saída em dólar ou créditos do Kiro com `creditPriceUSD`, velocidade). `RoutingHistory` a partir das orquestras e das execuções das tarefas (3 amostras e menos de 60% aprovadas tiram um nível naquele balde). `Router` filtra pelo nível, escolhe o mais barato e desempata por histórico, velocidade, sugestão do maestro e ordem do routing.json; nunca desce de nível para economizar. Revisor por nível, depois outra família, depois custo. `RoutingReason.choice` e `reviewerChoice` com o motivo.
- routing.json padrão virou lista de permissão larga; o perfil decide entre os permitidos.
- Prompt do maestro com o menor número de tarefas que paraleliza bem, tarefas autocontidas com os arquivos e a régua de complexidade.
- `ignoredPaths`: pasta (com `/`) continua ignorada; arquivo (sem `/`) é devolvido e vira aviso sem reprovar. Padrão com `Package.resolved`, `package-lock.json`, `yarn.lock`, `pnpm-lock.yaml` e `Podfile.lock`.
- Erro de serviço da CLI (`TransientAgentError`, "dispatch failure", "overloaded", "rate limit"...): o review-loop espera 1 minuto e repete a mesma chamada até 2 vezes, sem rodada nova, com o aviso `agentRetried`. `FAKE_TRANSIENT_FAILS` no `fake-executor.sh` e no `fake-reviewer.sh`.
- App: motivo do roteador em português no cartão e inteiro no inspetor da tarefa; avisos novos no painel da execução; app e `notchestra orchestrate` leem `models.json` e o histórico.
- Snapshots `01` a `03` em `docs/screens/fase-4-1/`, claro e escuro, conferidos com o modo aprovação do `Palco.dc.html` e o MASTER.

**Decisões** (`docs/decisoes/0010`)
- Kiro Auto nível 2 em tudo; crédito do Kiro a US$ 0,02; custo comparável com 80% entrada. Tudo estimativa, editável no `models.json`.
- A sugestão do maestro só desempata. Revisor: nível antes de família.
- Arquivos de lock continuam nos commits (o executor pode precisar mudar o lock).

**Não verificado**
- Não abri o app de verdade nem rodei uma orquestra real com os perfis. Os preços e os créditos por milhão de tokens não foram conferidos com as tabelas atuais.

**O que o Breno precisa conferir na tela**
1. Ajustes > Caminhos que as ferramentas reescrevem: se a lista ainda mostra só `.claude-flow/`, clique em "Restaurar padrão" para entrar os arquivos de lock (o `settings.json` salvo antes guarda a lista antiga).
2. Nova orquestra, modo aprovação: cada cartão diz em "ROTEADOR" o modelo e por quê ("Sonnet. Dá conta de complexidade 2 e custa 41% menos que Opus."). Clique num cartão: o inspetor mostra o motivo inteiro.
3. Tarefas simples de docs vão para Haiku ou Flash, UI difícil para Sonnet, refatoração difícil para Opus. Se discordar de algum preço ou nível, edite `~/Library/Application Support/Notchestra/models.json` (copie de `examples/models.json`).
4. Execução em que o revisor roda o build: o painel de avisos mostra "O revisor reescreveu arquivos de lock" e a revisão segue aprovada.
5. Quando o Kiro der "dispatch failure": aviso "Kiro teve erro de serviço · tentativa 2" e a mesma rodada continua depois de 1 minuto.

**Próximo passo**
- Passo 9 do prompt 10 (custo estimado e real).

---

## 2026-10-10 · Prompt 10, passo 9: custo estimado e real (Kiro)

**Feito** (`scripts/test.sh` com 650 testes em 99 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`TokenUsageTests`, `CostEstimatorTests`, `CostFormatTests`): `TokenUsage` lê `usage` e `total_cost_usd` do evento `result` (Claude) e `result.usage` (agy); Kiro e Codex ficam "não medido". Cada chamada vira `AgentCall` (evento `agentUsage`, `calls` em `run.json` e `review.json`), com o preço da CLI ou os tokens vezes o perfil.
- Estimativa por tarefa (`TokenEstimate`, `CostEstimator`, `ScoreTask.estimate`): tokens por papel, tipo e complexidade, trocados pela média real do histórico (`RoutingHistory.tokens`) quando há, vezes o perfil. O roteador agora compara esse custo estimado, e o editor do plano refaz a estimativa a cada mudança.
- `CostSummary`: estimado e real por agente e por tarefa, com o maestro (`maestroUsage`). Salvo em `orchestra.json` (`costs`, `maestroCalls`, `tasks.*.calls`).
- CLI: custo no plano, no fim do `orchestrate`, em `orchestras show` e em `runs show`.
- App: faixa "Custo estimado" no modo aprovação, "CUSTO ≈" em cada cartão, custo de executor e revisor no inspetor, e o painel "Custo · estimado e real" no fim da orquestra.
- Snapshots `04-plano-custo-estimado` e `05-resultado-custo-real` em `docs/screens/fase-4-1/`, claro e escuro, conferidos com o modo aprovação e a faixa "Cota nesta orquestra" do `Palco.dc.html` e o MASTER. `01` e `02` foram gerados de novo (agora com a faixa de custo).

**Decisões** (`docs/decisoes/0011`)
- Cache lido conta 10% da entrada. Estimativa e histórico usam entrada efetiva.
- Com a estimativa, refatoração difícil foi de Kiro · Opus para Gemini · Pro (os dois nível 3, entrada do Gemini mais barata).
- Tarefa que troca de agente depois de falhar mantém a estimativa do plano aprovado.

**Não verificado**
- Não rodei uma orquestra real. O formato do `usage` foi conferido com uma chamada curta de `claude -p` e `agy -p`; os tokens padrão por tarefa são chutes até o histórico existir.

**O que o Breno precisa conferir na tela**
1. Nova orquestra, modo aprovação: acima da partitura, "CUSTO ESTIMADO ≈ US$ …" com o número de tarefas e agentes e um valor por agente na cor do canal.
2. Cada cartão termina com "CUSTO ≈ US$ …". Trocar o executor ou a complexidade muda o valor do cartão e o total na hora.
3. Clicar num cartão: o inspetor mostra "Custo" com tokens, preço e origem ("padrão por tipo e complexidade" ou "média real de N execuções") do executor e do revisor.
4. No fim da orquestra, o painel "Custo · estimado e real": Claude com o valor real, Gemini com o valor dos tokens, Kiro e Codex como "não medido", e o maestro marcado.
5. `notchestra runs show last` lista as chamadas com tokens e custo.

**Próximo passo**
- Passo 10 do prompt 10 (tela simples e terminal separado).

---

## 2026-10-10 · Prompt 10, passo 10: tela simples e terminal separado (Kiro)

**Feito** (`scripts/test.sh` com 674 testes em 103 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`PlanOverviewTests`, `AgentLabelTests`, `RunLogTests`, `TaskTerminalTests`): `PlanOverview` e `PlanDuration` (total, agentes, tempo estimado com dependências e paralelas), `AgentLabel` ("Kiro · Sonnet"), `TaskTerminalTarget` (janela por tarefa, segue a execução atual), `RunLog` (`output.log` em texto puro, escrito pelo `RunStore.append`; `ensureLog` para execuções antigas) e `TailCommand` (`follow.command` com `tail -f`).
- App: modo aprovação enxuto com Recusar, Editar (edição completa que já existia, com "Resumo" para voltar) e Aprovar plano; cartões da Partitura limpos; tiles do Palco com menos texto no cabeçalho; "Abrir terminal" em cada tile e cartão; janela de terminal por tarefa (abas, busca, copiar, "Abrir no Terminal", linha de só leitura e "Ir para a orquestra").
- Snapshots `06` a `10` em `docs/screens/fase-4-1/`, claro e escuro, conferidos com o `Palco.dc.html` e o MASTER. `01`, `02`, `04` (e `07`/`08` da fase 4, `33`/`34` da 3.4) passam a abrir na edição completa, como foram tirados.

**Decisões**
- Tempo estimado: 6, 14 e 25 min por complexidade (revisão incluída), vezes o fator do tipo do custo, dividido pela velocidade relativa do executor (referência 2). Chute até haver histórico de duração.
- "Abrir no Terminal" abre um arquivo `.command` em vez de AppleScript, para não pedir permissão de automação.
- Recusar continua no modo enxuto, discreto, para dar para cancelar sem abrir a edição.

**Não verificado**
- Não abri o app de verdade: janelas de terminal ao vivo lado a lado, "Abrir no Terminal" e a troca de execução numa nova tentativa só foram vistas no código e nos testes. No snapshot `10` a janela usa a execução de demonstração (Kiro e Claude), não os agentes da T3.

**O que o Breno precisa conferir na tela**
1. Nova orquestra, plano pronto: no topo custo, agentes e tempo; uma linha por tarefa. Clicar numa linha abre critérios, maestro, roteador, dependências e os menus "faz" e "revisa"; trocar o agente muda custo e total na hora.
2. "Editar" abre os cartões editáveis; "Resumo" volta sem perder as edições. ⌘↩ aprova nos dois.
3. Partitura durante a execução: cartões com rótulo, estado, título, agente e custo; passar o mouse mostra revisor, rodada, veredito e o porquê.
4. Palco: tempo no cabeçalho do tile e o agente que toca ao lado do título; o log continua ao vivo.
5. Ícone de terminal num tile ou cartão: abre uma janela da tarefa. Abrir duas ou três tarefas e deixar lado a lado: todas atualizam. Clicar de novo na mesma tarefa traz a janela dela para a frente.
6. "Abrir no Terminal": o Terminal do macOS abre com o log rolando (`tail -f`). Fechar a janela do Terminal não afeta o agente.

**Próximo passo**
- Passo 11 do prompt 10 (maestro em conversa e assumir uma tarefa).

---

## 2026-10-10 · Prompt 10, passo 11: maestro em conversa e assumir uma tarefa (Kiro)

**Feito** (`scripts/test.sh` com 709 testes em 111 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`MaestroConversationTests`, `ScoreFileWatcherTests`, `ReadOnlyGuardTests`, `AgentConversationTests`, `TakeOverStartTests`, `TakenOverStateTests`, `ReviewFirstTests`, `TakeOverTests`): `MaestroConversation`, `MaestroPrompts.conversation`, `AgentConversation`, `InteractiveStart`, `ScoreFileWatcher`, `ReadOnlyGuard`, `OrchestraConfig.plan`; no agendador o estado `takenOver`, `OrchestraControl.takeOver`/`handBack` e as três saídas (`TaskHandBack`), com `ReviewLoopConfig.reviewFirst` e `baseCommit`.
- App: "Conversar com o maestro" no compositor, sessão do maestro com o painel "Plano do maestro" (aguardando, plano inválido, aprovação enxuta, aviso do guard), "Assumir" (mão) nos tiles do Palco e cartões da Partitura, sessão da tarefa assumida com o painel das três saídas. A opção "Assumir" também aparece no painel de decisão de uma tarefa que falhou.
- Snapshots `11` a `16` em `docs/screens/fase-4-1/`, claro e escuro, conferidos com o `Palco.dc.html` (modo aprovação, tiles) e o MASTER. `08` e `09` gerados de novo (agora com o botão Assumir).

**Decisões** (`docs/decisoes/0012`)
- Claude: instruções por `--append-system-prompt`, pasta do maestro por `--add-dir`. Kiro, agy e Codex: instruções como primeira mensagem (argumento). Outros: digitada no terminal.
- Continuar a conversa: Claude `--resume <session_id>`, agy `--conversation <id>` (id lido do stream-json do executor), Kiro `--resume` (mais recente da pasta). Codex abre sessão nova.
- Aprovar o plano encerra a sessão do maestro e começa a orquestra com o mesmo id. O guard desfaz mudanças no projeto a cada plano gravado, ao fechar a sessão e ao aprovar (não continuamente).
- Descartar mudanças volta o worktree ao último checkpoint e devolve a tarefa ao executor. A CLI esconde a opção "Assumir".

**Não verificado**
- Não abri o app de verdade nem conversei com um maestro real: a escrita do score.json pelo Claude (permissão de Write fora do projeto com `--add-dir`), a primeira mensagem longa no Kiro e no agy e o `--resume`/`--conversation` numa tarefa real só foram vistos no `--help`, no código e nos testes com agentes falsos.

**O que o Breno precisa conferir na tela**
1. Nova execução > Orquestra: o botão "Conversar com o maestro" embaixo de "Planejar orquestra", ativo mesmo com o pedido vazio.
2. Clicar: abre uma sessão do maestro (selo MAESTRO) na pasta do projeto e, à direita, "Plano do maestro · Conversando".
3. Conversar e pedir o plano: o maestro grava o score.json (o Claude pode pedir permissão de Write; aprove) e o painel mostra custo, agentes, tempo e uma linha por tarefa. Trocar o agente numa linha muda o custo.
4. Pedir um plano errado (dependência inexistente): o painel mostra "Plano inválido" com o motivo; ao gravar de novo, volta a aprovação.
5. Pedir ao maestro para editar um arquivo do projeto: depois do próximo plano gravado aparece o aviso vermelho e o arquivo volta como estava.
6. "Aprovar plano" (⌘↩): a sessão do maestro encerra e a orquestra abre direto rodando, sem pedir aprovação de novo.
7. Palco ou Partitura com tarefa rodando: ícone de mão ao lado do terminal. Clicar: o agente para, abre uma sessão do executor no worktree da tarefa (continuando a conversa no Claude, Kiro e agy) com o painel da tarefa à direita; o tile vira "Com você".
8. Sair do agente (ou "Encerrar e decidir"): aparecem Mandar para revisão, Marcar como pronta e Descartar mudanças (pede confirmação). Conferir que cada uma segue a orquestra: revisão começa pelo revisor; pronta mescla; descartar roda o executor de novo.
9. Tarefa que falhou: "Assumir" no tile de decisão e no painel de decisões faz o mesmo.

**Próximo passo**
- Prompt 11 (Fase 4.2), quando o Breno pedir.

---

## 2026-10-10 · Prompt 11, passo 12: Palco como orquestra (Kiro)

**Feito** (`scripts/test.sh` com 721 testes em 113 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`SeatChartTests`, `MusicianLayoutTests`): `SeatChart`, `Instrument`, `Musician`, `MusicianLayout` (poses tocando, ouvindo, mão levantada, parado e reverência derivadas das tarefas), `OrchestraStage.agentLineCounts` e `BatonMotion.swing(follows:)`.
- App: `OrchestraPitView` no topo do Palco (palco em `Canvas`, maestro à frente no centro, músicos em semicírculo com `MusicianView` e `InstrumentShape`), selos `T2` `T5`, hover com tarefa e última ação, clique abre o terminal da tarefa, botão Recolher/Mostrar palco. Com o palco aberto o mascote sai da faixa do maestro (fica no palco).
- Snapshots `01` a `03` em `docs/screens/fase-4-2/`, claro e escuro, conferidos com o MASTER (cores de canal, LED, rótulo serigrafado, painel) e o mascote do `Notch.dc.html`. Não há canvas próprio do palco de orquestra; a grade embaixo segue o `Palco.dc.html`.

**Decisões**
- Lugar = posição do agente no agents.json (estável entre orquestras enquanto o arquivo não muda); instrumento = o do lugar. Agentes fora do catálogo sentam depois, por id.
- O executor de uma tarefa em revisão também fica "ouvindo" (espera o veredito). A reverência dura o mesmo que o contorno verde do tile (2 s).
- O estado recolhido vale para todas as orquestras até fechar o app (não é gravado em disco).

**Não verificado**
- Não abri o app com uma orquestra real: o movimento do instrumento no ritmo das linhas, a reverência animada, o hover e o clique abrindo a janela de terminal só foram vistos no código, nos testes e nos snapshots (que não mostram movimento).

**O que o Breno precisa conferir na tela**
1. Orquestra rodando, Palco: no topo, o palco com o maestro na frente e só os agentes desta orquestra, cada um com sua cor, instrumento e rótulo "KIRO · SONNET".
2. Agente executando: o instrumento bate conforme as linhas chegam e para cerca de 1 s depois que o agente fica quieto (nada em loop).
3. Revisão: o revisor e o executor da tarefa inclinam a cabeça e abaixam o instrumento.
4. Tarefa que falhou e espera decisão: o agente levanta a mão, com contorno âmbar.
5. Tarefa mesclada: o agente faz uma reverência rápida e volta a ficar parado.
6. Agente com duas tarefas: dois selos em cima (`T2` `T3`); clicar num selo abre o terminal daquela tarefa; clicar no músico abre o da principal.
7. Passar o mouse num músico: cartão com estado, instrumento, tarefas e última ação.
8. A batuta do maestro acompanha todos os agentes juntos.
9. "Recolher": o palco vira uma linha com um LED por músico e a grade sobe; "Mostrar palco" volta.
10. Ajustes do sistema > Acessibilidade > Reduzir movimento: tudo parado, o estado fica no LED e na pose.
11. Nas orquestras com muitos agentes no agents.json (como o `examples/`), conferir se os rótulos das duas fileiras não se sobrepõem na largura da sua tela.

**Próximo passo**
- Passo 13 do prompt 11 (primeiro uso sem configurar nada).

---

## 2026-10-10 · Prompt 11, passo 13: primeiro uso sem configurar nada (Kiro)

**Feito** (`scripts/test.sh` com 743 testes em 118 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo `Setup/`, com testes (`CLIDetectorTests` com executáveis falsos num PATH temporário, `AgentSetupTests`, `SetupFilesTests`, `DemoProjectTests`, `FirstRunSetupTests`): `KnownCLI` (oito CLIs), `CLIDetector` (versão, login e modelos sem turno de modelo, em paralelo e com limite de tempo), `AgentSetup` (agents.json, routing.json e models.json a partir do `examples/agents.json`, sem as variantes que o CLI não lista), `SetupFiles` (resumo e cópia em `backups/setup-<data>/` antes de gravar), `DemoProject` (`~/Notchestra-demo` em Python com README, 4 testes e um commit) e `FirstRunSetup` (`agentSetup` no settings.json).
- CLI: `notchestra agents detect`. Conferido nesta máquina: kiro-cli 2.29.0, claude 2.1.295, codex 0.162.0 e agy 1.3.3 logados, 21 modelos no Kiro e 14 no agy. Cursor CLI, Aider, OpenCode e Amp não estão instalados e ficaram em `docs/AGENTES.md` como "não conferido" (aparecem no assistente, mas não entram no agents.json).
- App: janela "Configurar agentes" em três telas (agentes com LED, arquivos com a oferta dos limites do Claude e a orquestra de exemplo), aberta sozinha na primeira abertura e por Ajustes > Arquivos > "Configurar agentes de novo…".
- Snapshots `04` a `06` em `docs/screens/fase-4-2/`, claro e escuro, conferidos com o MASTER (superfícies, LED, rótulo serigrafado, cores de canal, painéis, botões). Não há canvas próprio do assistente; segui os painéis e botões do `Janela.dc.html`. O `05` foi tirado mais alto para mostrar tudo; na janela de 720 pt a tela rola.

**Decisões**
- CLI deslogado aparece desmarcado, mas dá para marcar. "Não deu para conferir" (agy sem resposta) continua marcado.
- Ordem das entradas igual à do `examples/agents.json`, para manter lugar e instrumento do palco.
- Sem nenhum agente que edita (só Claude e Codex), o routing.json usa todos como executores e o resumo avisa.
- Quem já tinha agents.json antes do assistente não vê nada na abertura. Fechar a janela sem gravar nem pular faz o assistente abrir de novo na próxima abertura.

**Não verificado**
- Não abri o app de verdade: a janela abrindo sozinha numa conta sem Application Support, a folha dos limites do Claude a partir do assistente e o compositor abrindo com o exemplo só foram vistos no código, nos testes e nos snapshots. Não criei `~/Notchestra-demo` aqui (só em pasta temporária nos testes).

**O que o Breno precisa conferir na tela**
1. Ajustes > Arquivos > "Configurar agentes de novo…": abre a janela com "Procurando…" e depois os oito CLIs. Kiro, Claude, Codex e agy com LED aceso na cor do canal, versão e "Logado"; os outros apagados com "Não encontrado".
2. Desmarcar um CLI muda "N entradas no agents.json" no rodapé. "Procurar de novo" roda a detecção outra vez.
3. "Continuar": os agentes por CLI, quem é maestro, quem faz e quem revisa, os três arquivos com "Substitui" ou "Sem mudança" e a pasta da cópia. "Ativar limites do Claude…" abre a mesma folha de Ajustes.
4. "Gravar arquivos": a última tela mostra o aviso verde com a pasta da cópia. Conferir em `~/Library/Application Support/Notchestra/backups/setup-*` que o agents.json antigo está lá, e na página Agentes que tudo continua.
5. "Criar e abrir no compositor": cria `~/Notchestra-demo` e abre Nova execução > Orquestra com a pasta e o pedido. "Planejar" segue o fluxo normal. "Pular" só fecha.
6. Primeira abertura de verdade: renomear `~/Library/Application Support/Notchestra/agents.json` e tirar `agentSetup` do settings.json, abrir o app: a janela aparece sozinha.

**Próximo passo**
- Passo 14 do prompt 11 (PR, portão de testes e resumo).

---

## 2026-10-10 · Prompt 11, passo 14: portão de testes, PR e resumo (Kiro)

**Feito** (`scripts/test.sh` com 775 testes em 125 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations` e `check-sessions` verdes)
- Núcleo, com testes (`TestCommandTests`, `TestGateTests`, `TestGateOrchestraTests`, `OrchestraSummaryTests`, `GitHubRemoteTests`, `PullRequestBodyTests`, `PullRequestPublisherTests` com `fake-gh.sh` e um repositório bare local, sem push real): `TestCommand` (detecção e comando por projeto), `TestGate`, fase `testing`, onda de correção dos testes e decisão `testsFailed`, `OrchestraSummary` (com o custo só com o modelo mais caro), `GitHubRemote`, `PullRequestBody`, `PullRequestPublisher`, `AppSettings.autoOpenPullRequest` e `testCommands`.
- CLI: `orchestrate --no-tests --test-command`, resumo no fim, `orchestras pr <id> [--check|--print-body]`.
- App: cartão "Resumo da orquestra" com Copiar imagem e Abrir PR, testes no Resultado, decisão dos testes, chave e comando de testes no compositor, Ajustes > Pull request.
- Snapshots `07` a `10` em `docs/screens/fase-4-2/`, claro e escuro, conferidos com o MASTER (painel, rótulos serigrafados, LED, números em SF Mono, âmbar só no botão principal) e com os painéis do `Palco.dc.html`. Não há canvas próprio do resumo.

**Decisões**
- A primeira falha dos testes vira uma onda automática; a segunda pede decisão. Ondas de teste não contam no `maxWaves`.
- Testes rodam antes de cada revisão final (também depois das ondas da revisão), e o resultado vai no prompt do maestro.
- PR contra o branch em que o projeto estava no início; reaproveita PR aberto do mesmo branch. Só GitHub (github.com).
- "Só com o mais caro": partes não medidas (Kiro, Codex) entram pela estimativa nos dois lados, e o cartão avisa.
- Flags do `gh` (`pr create --repo --base --head --title --body-file`, `pr view --json --jq`, `auth status --hostname`, `repo view --json`) conferidas com `--help` nesta máquina.
- Timeout do teste `CLIDetectorTests` que trava subiu de 3 para 6 s (falhava sob carga).

**Não verificado**
- Não abri um PR de verdade nem rodei uma orquestra real com testes; o push e o `gh` só foram exercitados com o gh falso. Copiar imagem não foi colado em outro app aqui.

**O que o Breno precisa conferir na tela**
1. Nova execução > Orquestra numa pasta com testes: "Rodar os testes antes da revisão final" ligado e o campo Comando com o detectado de placeholder ("Detectado em package.json"). Digitar outro comando: fica salvo para a pasta.
2. Depois das tarefas: o cabeçalho mostra "Testando" e o Resultado mostra o comando e as últimas linhas. Numa pasta sem testes: "Sem testes" e segue.
3. Com testes quebrados: uma onda "Make the tests pass" roda sozinha; se ainda falhar, o painel "Os testes falham no branch de integração" com o fim da saída e Seguir mesmo assim, Mais uma onda, Cancelar tudo.
4. No fim, o cartão "Resumo da orquestra": tarefas, tempo, custo real e estimado, problemas pegos, barras "Esta orquestra" e "Só com Opus" com o percentual, testes e agentes.
5. "Copiar imagem" vira "Copiada"; colar no Messages ou Slack mostra o cartão sem botões, com a marca Notchestra.
6. Sem gh: "Abrir PR" fica apagado e o texto ao lado diz o que instalar (`brew install gh && gh auth login`); "Conferir de novo" após instalar libera o botão.
7. Com gh logado e remoto no GitHub: o texto diz o branch, o repositório e a base. Clicar: "Enviando…" e depois "PR #N aberto" com "Ver PR". Conferir no GitHub o corpo (pedido, plano, tabela, vereditos, testes, custo).
8. Ajustes > Pull request > "Abrir o PR sozinho no fim da orquestra": a próxima orquestra abre o PR sem clique.
9. Terminal: `notchestra orchestras pr last --print-body` e `--check`.

**Próximo passo**
- Passo 15 do prompt 11 (distribuição e modo demo).


---

## 2026-10-10 · Prompt 11, passo 15: distribuição e modo demo (Kiro)

**Feito** (`scripts/test.sh` com 786 testes em 127 suítes, `scripts/build-app.sh`, `check-composer`, `check-integrations`, `check-sessions` e o novo `check-release` verdes)
- Núcleo `Orchestra/Demo/`, com testes (`DemoOrchestraScriptTests`, `DemoPlaybackTests`): `DemoOrchestraScript` (orquestra roteirizada de 40 s com agentes falsos: pedido de uma linha, plano de 4 tarefas, aprovação, quatro agentes tocando juntos, Claude · Sonnet pegando um problema na T1, correção, merges, testes, revisão final e resumo) e `DemoPlayback` (relógio com pausa e salto).
- App: `--demo-orchestra` (Debug e Release) e menu Debug > "Orquestra de demonstração" (barra de menu e menu do app, ⌥⇧⌘D, só Debug). Pausar, Retomar, Cancelar e Aprovar plano funcionam na demo; sem notificações, sem disco, sem Assumir nem Abrir PR. O menu "Demonstração" da barra virou "Debug".
- `scripts/release.sh`: build Release, DMG com `hdiutil` e o fundo do mascote (`packaging/dmg/`, desenhado pelo app com `--render-dmg-background`), assinatura com `NOTCHESTRA_SIGN_IDENTITY`, notarização com `NOTCHESTRA_NOTARY_PROFILE`, e `dist/notchestra.rb`. Sem as variáveis, lista o que falta. Rodado aqui: gerou `dist/Notchestra-0.1.0.dmg` (UDZO, com o app, Aplicativos e o fundo) sem assinatura.
- Cask `packaging/homebrew/notchestra.rb` com `release_url` como variável. `docs/LANCAMENTO.md` com conta, Developer ID, notarytool, release, tap, appcast e o roteiro do vídeo.
- Snapshots `11` a `14` em `docs/screens/fase-4-2/` (plano, quatro tocando, revisor pegando o problema, resumo), claro e escuro, conferidos com o MASTER e o `Palco.dc.html` (palco, tiles com borda do canal, LED, rótulos serigrafados, cartão de resumo).

**Decisões**
- Sparkle adiado (`docs/decisoes/0013`): sem a chave EdDSA e o Developer ID do Breno fica inerte e não carrega no build ad hoc com hardened runtime. O caminho está no ADR e no LANCAMENTO.
- Agentes da demo com os ids do `examples/agents.json` e o executável `notchestra-demo-agent`, que não existe: nada pode ser chamado nem por engano. Durante a demo o catálogo é o dela; o agents.json volta no fim ou ao cancelar.
- A lista de orquestras mostra só a demo até uma orquestra de verdade começar (ou reabrir o app).

**Não verificado**
- O layout do Finder no DMG: o Finder não respondeu ao shell do agente (falta a permissão de Automação), então o DMG daqui saiu sem a janela posicionada e o script avisou. Assinatura e notarização não foram rodadas (sem certificado).
- Não toquei a demo na tela: os 40 s ao vivo, a ilha e os botões durante a demo só foram vistos no código, nos testes e nos quadros.

**O que o Breno precisa conferir na tela**
1. `scripts/release.sh` sem variáveis: no fim, a lista "Falta". Na primeira vez, permitir o Terminal controlar o Finder; abrir o DMG: janela bege com o maestro, o app à esquerda, a seta âmbar e Aplicativos à direita, "ARRASTE PARA APLICATIVOS" embaixo. Conferir no modo escuro se os nomes dos ícones ficam legíveis.
2. Build Debug, barra de menu > Debug > "Orquestra de demonstração": a janela abre na orquestra com o pedido e o maestro planejando.
3. Em ~4 s o plano (4 tarefas, custo e tempo); "Aprovar plano" adianta, ou aprova sozinho em 8,5 s.
4. Palco com Kiro, Codex, Gemini e Claude tocando ao mesmo tempo, instrumentos batendo com as linhas; a ilha no notch com o progresso.
5. Por volta de 17 a 20 s Claude · Sonnet ouve T1, aparece `✗ gravou a tarefa com prioridade urgente` e T1 fica reprovada; Kiro corrige e é aprovado. Reverência a cada merge.
6. Testes, revisão final e, por volta de 35 s, a Partitura com o resumo (4/4, ~35 s, custo real, 1 problema pego, "Só com Opus"). Nenhuma notificação do sistema.
7. Pausar congela, Retomar continua; Cancelar encerra como cancelada. Depois, a página Agentes mostra o seu agents.json de novo.
8. Release: fechar o app e `open -a Notchestra --args --demo-orchestra` com o app do DMG; o assistente de primeiro uso não abre.

**Próximo passo**
- Fase 4.2 completa. Seguir o `docs/LANCAMENTO.md` quando quiser publicar.
