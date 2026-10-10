# Arquitetura

## Visão geral

```
┌─────────────────────────────┐     ┌──────────────────────────┐
│ App (SwiftUI + AppKit)      │     │ CLI `notchestra`         │
│ notch, barra de menu, janela│     │ testes e uso no terminal │
└──────────────┬──────────────┘     └────────────┬─────────────┘
               │ observa RunEvent                │
               └───────────────┬─────────────────┘
                               ▼
                ┌──────────────────────────────┐
                │ NotchestraCore               │
                │ Workflows → AgentRunner      │
                │ RunStore (logs em disco)     │
                └──────────────┬───────────────┘
                               ▼
                 kiro-cli · claude · codex · ...
```

O núcleo não sabe que existe UI. Ele emite eventos. A CLI imprime esses eventos no terminal e o app desenha esses eventos no notch. Por isso a Fase 1 (núcleo + CLI) já entrega valor sozinha.

## Agentes

### AgentDefinition

Descreve como chamar uma CLI. Vem do JSON (`examples/agents.json`).

```swift
struct AgentDefinition: Codable, Sendable, Identifiable {
    let id: String              // "kiro"
    let name: String            // "Kiro"
    let executable: String      // "kiro-cli"
    let arguments: [String]     // "{prompt}" é substituído pelo prompt
    let output: OutputSpec      // .text, .json(textPath:, errorPath:) ou .streamJSON(...)
    let timeoutSeconds: Int
    let environment: [String: String]?
    let interactiveArguments: [String]?  // sessão interativa (Fase 3.2), ex. ["chat"] no kiro-cli
    let model: String?          // "opus", só para exibir (Fase 4)
    let family: String?         // "anthropic", "google", "openai"; AgentFamily.of deduz se faltar
    let color: String?          // "#8B7CF6", cor do canal (Fase 3.4); AgentChannel.of usa o padrão do MASTER se faltar
}
```

Variantes de modelo (Fase 4, `docs/decisoes/0007`). Uma entrada por modelo com o mesmo executável e `--model` nos argumentos (`claude-opus`, `kiro-sonnet`, `gemini-flash`). Variantes da mesma CLI dividem a cota: `UsageSources.groups` junta as entradas por fonte e o app lê uma vez por grupo.

Cor do canal (Fase 3.4). `AgentChannel.of(agent)` usa `color` quando é um hex válido e, senão, a cor do MASTER pelo id ou executável (Kiro, Claude, Gemini/agy, Codex) e depois pela família. Cada canal tem a variante de texto para o tema claro; cores próprias ganham uma variante escurecida.

Nenhum agente tem código próprio. Se um fornecedor mudar a CLI, muda só o JSON.

`errorPath` é opcional. Quando o valor nesse caminho é `true` (o `is_error` do `claude --output-format json`), a execução conta como falha mesmo com exit 0.

`permissionDenialsPath` também é opcional. Aponta para a lista de chamadas de ferramenta que a CLI recusou (`permission_denials` no Claude). Cada item vira um `PermissionDenial` (ferramenta e o que tentou: comando, arquivo ou o input em JSON). Não é falha, vira aviso (`RunWarning.permissionDenied`).

`streamJSON` (`"format": "stream-json"`, `docs/decisoes/0009`). Um evento JSON por linha do stdout (`claude -p --output-format stream-json --verbose`, `agy -p --output-format stream-json`). `StreamJSONParser` transforma cada evento em `AgentDisplayLine` (`text`, `tool`, `command`, `error`): blocos `text`, `tool_use` como `✎ Edit caminho` (edições), `• Read caminho` (outras ferramentas) e `$ comando` (shell), `tool_result` só quando `is_error`, `result` só quando é erro; no agy, `text_delta` juntado até a quebra de linha, passos `tool` e passo `ERROR`. Caminhos dentro da pasta da execução viram relativos. Linha que não é JSON vira texto. `textPath`, `errorPath` e `permissionDenialsPath` valem para o último evento `result`; sem ele, o texto é o que o stream mostrou como texto.

### AgentRunner

Executa um agente e devolve um `AsyncThrowingStream` de saída mais o resultado final.

Cuidados obrigatórios com `Process`
- **PATH**. Apps GUI no macOS não herdam o PATH do shell. Resolver uma vez com `/bin/zsh -ilc` (login **e interativo**) imprimindo o PATH entre marcadores, e injetar no ambiente do processo. Sem isso `claude` (via nvm) e `kiro-cli` não são encontrados. Só `-lc` não basta: nvm e `~/.local/bin` costumam ser configurados no `.zshrc`, que só é lido em shell interativo (confirmado com `env -i ... zsh -lc`). Os marcadores separam o PATH de qualquer texto que o `.zshrc` imprima. Se o shell falhar ou passar de 10 s, usar o PATH atual mais `/opt/homebrew/bin`, `/usr/local/bin` e `~/.local/bin`.
- **Grupo de processos**. O `Process` já coloca o filho num grupo próprio. Os sinais vão para o grupo (`kill(-pid, …)`) para alcançar também os subprocessos do agente.
- **stdin**. Usar `FileHandle.nullDevice`. Algumas CLIs ficam esperando entrada.
- **Saída limpa**. Definir `NO_COLOR=1` e `TERM=dumb`. Remover sequências ANSI que ainda vierem.
- **Prompt como argumento**. Passar como item de `arguments`, nunca montar string de shell. Evita injeção e problema de aspas.
- **Timeout e cancelamento**. Ao cancelar a Task ou estourar o tempo, enviar SIGTERM e, após 5 s, SIGKILL.
- **Leitura**. Ler stdout e stderr de forma assíncrona e linha a linha, sem bloquear.

Resultado
```swift
struct AgentResult: Sendable {
    let exitCode: Int32
    let text: String        // já extraído conforme OutputSpec
    let rawOutput: String
    let duration: Duration
    let stderr: String          // últimos 64 KB
    let reportedError: Bool     // errorPath == true
    let failureMessage: String? // uma linha explicando a falha
    let permissionDenials: [PermissionDenial]
    let usage: TokenUsage?      // tokens e custo do evento final (Fase 4.1), nil em agentes de texto
}
```

`TokenUsage` (Fase 4.1, `docs/decisoes/0011`). Lido do último `result` (stream-json) ou do objeto (json) pelas chaves: `usage` no topo ou dentro de `result`, entrada (Claude soma `input_tokens`, `cache_creation_input_tokens` e `cache_read_input_tokens`; agy já inclui o cache em `input_tokens`), cache lido, saída e `total_cost_usd` quando a CLI informa. Kiro e Codex (texto) ficam sem usage.

`failureMessage` vem, nesta ordem, do texto em `textPath` (agentes JSON), da última linha de stderr ou da última linha de stdout. Fica em uma linha e com no máximo 300 caracteres.

## Fluxos

### Protocolo

```swift
protocol Workflow: Sendable {
    func run(context: RunContext) -> AsyncThrowingStream<RunEvent, Error>
}
```

### ReviewLoop (primeiro fluxo)

Configuração
```swift
struct ReviewLoopConfig: Codable, Sendable {
    let executor: String            // id do agente
    let reviewer: String
    let maxRounds: Int              // padrão 5
    let workingDirectory: String
    let task: String
    let acceptanceCriteria: [String]
    let gitCheckpoints: Bool        // padrão true
    let branch: String?             // padrão notchestra/<runId> (orquestra usa o da tarefa)
}
```

Algoritmo
```
validar config e agentes
se gitCheckpoints
    exigir repositório git com árvore limpa (senão erro claro)
    criar branch notchestra/<runId> e guardar commit base
feedback = nil
para round em 1...maxRounds
    executorPrompt = template(task, critérios, feedback, round)
    rodar executor. Se falhar (exit != 0 ou timeout) → fim .executorFailed
    se gitCheckpoints → git add -A, commit "notchestra: round N"
    reviewerPrompt = template(task, critérios, commit base)
    rodar revisor e extrair veredito. Se falhar (exit != 0 ou timeout) → fim .reviewerFailed
    se o veredito não vier no formato → repetir o revisor 1 vez lembrando o formato
    se ainda falhar → fim .invalidVerdict
    se aprovado → fim .approved
    feedback = veredito
fim .maxRoundsReached
```

Ao terminar, o repositório fica na branch `notchestra/<runId>` com um commit por rodada. O Breno decide se faz merge.

### Veredito

O revisor termina a resposta com um bloco delimitado. O parser pega o último bloco encontrado.

```
<<<NOTCHESTRA_VERDICT
{
  "approved": false,
  "summary": "Faltou tratar o caso de lista vazia.",
  "issues": [
    { "severity": "high", "description": "Crash com lista vazia", "file": "Sources/X.swift" }
  ]
}
NOTCHESTRA_VERDICT>>>
```

```swift
struct Verdict: Codable, Sendable {
    let approved: Bool
    let summary: String
    let issues: [Issue]
    struct Issue: Codable, Sendable {
        let severity: Severity   // high, medium, low
        let description: String
        let file: String?
    }
}
```

### Templates de prompt

Ficam em `Sources/NotchestraCore/Workflows/Prompts/` como strings Swift. Mais tarde viram configuráveis.

Executor, rodada 1
```
You are working in: {workingDirectory}
Task:
{task}
Acceptance criteria:
{criteria}
Implement the task. When done, briefly summarize what you changed.
```

Executor, rodada N
```
(mesmo cabeçalho)
A reviewer rejected the previous attempt (round {round-1}).
Summary: {verdict.summary}
Issues to fix:
{issues}
Fix these issues. Do not redo work that was already accepted.
```

Revisor
```
You are a strict code reviewer working in: {workingDirectory}
Task given to another agent:
{task}
Acceptance criteria:
{criteria}
Inspect the changes since commit {baseCommit} (use git diff) and run the checks you need.
Do not modify any files.
End your answer with exactly one block in this format:
<<<NOTCHESTRA_VERDICT
{"approved": true|false, "summary": "...", "issues": [{"severity": "high|medium|low", "description": "...", "file": "optional"}]}
NOTCHESTRA_VERDICT>>>
Write the summary and the issue descriptions in the language the user wrote the task (or the request) in. Keep the block keys and the severity values in English.
Approve only if every acceptance criterion is met.
```

Resumo e issues saem no idioma do pedido (a mesma linha vai no review-once e na revisão final do maestro; o plano do maestro também pede títulos, descrições e critérios no idioma do pedido). As chaves do bloco e os valores de `severity` continuam em inglês, então o `VerdictParser` não muda.

Sem `gitCheckpoints` não existe commit base. A linha do `git diff` vira "Inspect the current state of the files in the working directory and run the checks you need."

Resposta vazia (exit 0 sem texto) não ganha nova tentativa: vira `.reviewerFailed` com o motivo ("Reviewer 'gemini' answered with nothing in round 1: …", a última linha de stderr). É o que o `agy -p` faz quando o modo sem interface recusa uma ferramenta, e pedir o formato de novo daria o mesmo vazio.

Nova tentativa do revisor (veredito fora do formato): o mesmo prompt do revisor seguido de
```
A previous answer to this request did not end with a valid NOTCHESTRA_VERDICT block ({erro}).
Answer again and end with exactly one block in the required format.
```

## Eventos

```swift
enum RunEvent: Sendable {
    case runStarted(runId: String, workflow: String)
    case roundStarted(round: Int, maxRounds: Int)
    case agentStarted(agentId: String, role: AgentRole)   // .executor, .reviewer
    case agentOutput(agentId: String, line: String, stream: AgentOutputLine.Stream = .stdout, kind: AgentDisplayLine.Kind = .text)
    case agentFinished(agentId: String, exitCode: Int32, duration: Duration)
    case agentUsage(AgentCall)     // o que uma chamada gastou (Fase 4.1), antes do agentFinished
    case verdict(round: Int, Verdict)
    case warning(RunWarning)       // .permissionDenied(agentId, role, round, denials), .noChanges(round)
    case runFinished(RunOutcome)   // .approved, .maxRoundsReached, .executorFailed, .reviewerFailed, .invalidVerdict, .cancelled
}
```

A UI do notch só precisa desses eventos. Não acoplar a UI ao ReviewLoop.

### RunState

Tipo puro em `Runs/RunState.swift` que recebe `RunEvent` (`apply(_:at:)`) e calcula o que a UI mostra: fase (`idle`, `starting`, `running`, `finished(RunOutcome)`, `failed(mensagem)`), rodada e máximo, agente ativo e papel, últimas linhas não vazias do agente ativo, último veredito com a rodada, `detail`, tempo decorrido (congela no fim) e `isCancelling`. `failed` é para quando o stream lança erro (pré-condição ou falha de git/disco). Falha de agente continua sendo `finished(.executorFailed)` etc.

Notas
- `.reviewerFailed` cobre revisor com exit != 0, timeout ou executável ausente. Sem ele esses casos virariam `.invalidVerdict`, que significa outra coisa (o revisor respondeu, mas fora do formato).
- O motivo legível do fim (por exemplo "Executor 'kiro' timed out after 1800 s.") fica no campo `detail` do `run.json`. O evento continua só com o enum. Quando o agente falha, o `detail` termina com o `failureMessage` ("Reviewer 'claude' exited with code 1 in round 1: Failed to authenticate...").
- `AgentOutputFormatter` (interno, usado pelo review-loop, review-once e maestro) decide o que vira `agentOutput`. Texto: tudo ao vivo. JSON: stdout segurado (seria uma linha enorme de JSON cru) e o texto extraído emitido linha a linha antes de `agentFinished`. stream-json: uma linha formatada por evento, ao vivo, com o `kind` da `AgentDisplayLine`. stderr continua ao vivo. O stdout cru vai para `*-raw-output.txt` nos formatos JSON e stream-json.
- Erros de pré-condição (config inválida, pasta inexistente, repositório sujo) são lançados pelo stream antes de `runStarted` e não criam pasta de execução.
- Em `events.jsonl` cada linha tem `at` (ISO 8601), `type` (nome do caso) e os campos do caso. `Duration` vira `durationSeconds`. `stream` só aparece quando é `stderr` e `kind` só quando não é `text`; linhas antigas sem os campos são stdout e texto.
- `agentUsage(AgentCall)` (Fase 4.1) sai depois de cada chamada de agente, inclusive a que estourou o tempo. `AgentCall`: agente, papel (nil para o maestro), rodada, `TokenUsage` (nil = "não medido") e `costUSD` com a origem (`reported` pela CLI, ou `profile`: tokens vezes o perfil do `RunContext.profiles`). O `EventSink` guarda as chamadas e o review-loop e o review-once gravam em `run.json` e `review.json` (`calls`). `CallTotals` soma chamadas (medidas, não medidas, sem preço, tokens, dólares); `RunRecord.usage` e `RunDetail.calls`/`usage`. `CostFormat` escreve dólares e tokens em inglês (CLI) e português (app); "não medido" nunca vira número.
- `warning(.noChanges)` sai logo depois do executor quando `git status` está vazio antes do checkpoint (o commit da rodada fica vazio). `warning(.permissionDenied)` sai antes do `agentFinished` do agente que teve chamadas recusadas.

### Detalhe e histórico (Fase 3)

Tipos puros em `Runs/` que a janela principal usa, iguais para a execução ao vivo e para as passadas.
- `RunTranscript`. Todas as linhas, com stream, em segmentos (uma execução de agente numa rodada; o revisor tem `attempt` 2 quando houve nova tentativa). Filtra por rodada e agente. Sem limite de linhas; a UI decide quanto desenhar.
- `RoundProgress`. Estado de executor e revisor por rodada (`pending`, `running`, `succeeded`, `failed`, `approved`, `rejected`, `cancelled`), veredito e avisos. Timeout não emite `agentFinished`, então o `runFinished` marca o passo que falhou.
- `RunDetail`. Junta `RunRecord`, `RunState`, transcript, rodadas e avisos. `RunDetail.replay(record:events:)` reconstrói uma execução do disco. `RunStore.detail(runId:)` lê `run.json` e `events.jsonl` (pulando uma última linha truncada) e `RunStore.prompt(runId:segment:)` lê o prompt exato de cada segmento.
- `RunNotice`. Itens do painel de avisos: `RunDetail.notices(round:)` junta os `RunWarning` com o motivo da falha (`RunDetail.failureReason`, só para executor ou revisor que falhou, veredito inválido ou erro do fluxo). Aviso sem rodada aparece em todas. `RunDetail.verdict(round:)` dá o veredito da rodada ou o último.
- `RunHistory`. Agrupa por pasta do projeto e separa as abertas (`RunRecord.isOpen`, sem `finishedAt`: rodando aqui, em outro processo ou interrompida).

### Terminal (Fase 3)

`Terminal/`, sem UI. O app desenha com um `NSTextView` (`App/Notchestra/Main/Terminal/`) e só aplica estas decisões.
- `TerminalContent`. Abas por agente e papel (`kiro · executor`, `claude · revisor`) na ordem em que rodaram, mais "Prompt". Aba padrão é a do agente rodando agora, ou a última. Cada execução começa com um cabeçalho ("Rodada 2", "Rodada 1 · nova tentativa") e, se falhou, termina com "Saiu com código N". Linhas de stream-json viram `TerminalLine` `tool`, `command` e `error`; o app pinta o símbolo da ferramenta na cor do canal, o `$` em cinza e o erro em vermelho. O conteúdo de uma aba de agente só cresce, então `lineCount` e `lines(from:)` permitem anexar só as linhas novas. A aba Prompt lista o prompt exato de cada execução do escopo (`RunStore.prompts(runId:segments:)`).
- `TerminalFeed`. Decide entre anexar e recomeçar (aba, rodada ou execução nova) e mantém no máximo 5.000 linhas na tela, removendo as mais antigas. "Copiar tudo" copia a aba inteira a partir do transcript.
- `TerminalFollow`. Rolagem automática: segue o fim enquanto a vista está no fim (tolerância de 24 pt), pausa quando o usuário rola para cima e conta as linhas novas para o botão "Ir para o fim".
- `TerminalSearch`. Busca do ⌘F no texto da tela, sem diferenciar maiúsculas nem acentos, com resultado atual que sobrevive a anexos e cortes do início.

### Projetos (Fase 3)

`Projects/`, sem UI.
- `GitInspector`. `status()` (repositório, raiz, branch, se tem commits, arquivos sujos), `changedFiles(from:to:)` (`--numstat` e `--name-status`, `-z`, sem renames), `diff(from:to:path:)` com `FileDiff.parse` (hunks e números de linha) e `roundCommits(base:branch:)` (commits `notchestra: round N`). `GitInspector.range(round:...)` dá o intervalo de uma rodada ou da execução inteira.
- `RunChanges.load(record:round:inspector:)`. Arquivos alterados da execução (base → branch) ou de uma rodada (commits `notchestra: round N`). Sem branch ainda dá `.notStarted`, rodada sem commit dá `.noCommit` e erro de git dá `.unavailable`. Só lê o que já foi commitado; a rodada em andamento aparece quando o executor termina.
- `RunChanges.diff(record:round:path:inspector:)`. Diff de um arquivo no mesmo intervalo do `load`, com os mesmos estados. Arquivo que não mudou no intervalo dá um `FileDiff` sem hunks. `DiffRows` transforma o diff nas linhas que a tela desenha (cabeçalho de trecho separado do contexto, largura da coluna de números) e corta em 5.000 linhas, contando as que ficaram de fora.
- `ProjectCheck.isNotchestraRepository`. Avisa quando a pasta escolhida é o próprio Notchestra.
- `RecentProjects` em `recent-projects.json` (até 10, mais recente primeiro, completa com as pastas do histórico).
- `RunTemplate` e `TemplateStore` em `templates.json` (`{"templates": [...]}`), mesmo nome substitui.

### Compositor (Fase 3)

`Composer/`, sem UI.
- `RunComposer`. Campos da nova execução (pasta, tarefa, critérios como lista com sempre uma linha, executor, revisor, rodadas). Adicionar, remover e colar uma lista que vira uma linha por item. Carregar e gerar `RunTemplate`. `blockers(...)` diz por que não dá para iniciar (execução em andamento, campos vazios, pasta ainda sendo verificada, pasta suja, sem commits, não é repositório, não existe, agente não encontrado) e `warnings(...)` avisa quando é o próprio Notchestra. `makeConfig` só devolve a config sem bloqueios.
- `ProjectReadiness`. Estado da pasta escolhida a partir do `GitInspector.Status`, com branch e a detecção do Notchestra (também em subpasta). Segue as precondições do `ReviewLoop`.
- `AgentAvailability.check`. Instalado (com caminho) ou não encontrado, no mesmo PATH do login shell que o runner usa.
- `RecentProjects.suggestions(runs:)` e `record(_:)`. Lista do compositor e registro ao iniciar.

### Integrações (Fase 3)

`Integrations/`, sem UI.
- `HotKey`. Atalho global (código de tecla do macOS e modificadores), nome como nos menus ("⌥⌘N"), máscara do Carbon e `problem` (sem modificador, só ⌘ com tecla comum, atalho do próprio macOS). Padrão ⌥⌘N.
- `AppSettings` em `settings.json`. Atalho e se está ligado. Chave ausente usa o padrão e arquivo ilegível volta ao padrão.
- `MainWindowRoute`. Para onde a janela vai quando é aberta de fora (ilha, atalho, barra de menu). `islandClick(state:)` abre a execução que a ilha mostra.

### Primeiro uso (Fase 4.2, passo 13)

`Setup/`, sem UI. Agentes conhecidos e o que foi conferido em `docs/AGENTES.md`.
- `KnownCLI`. Os oito CLIs procurados (kiro-cli, claude, codex, agy, cursor-agent, aider, opencode, amp), com o jeito mais barato de conferir sem turno de modelo: `--version`, `LoginProbe` (`exitZero`, `jsonTrue(path)` com `detailPaths` que nunca incluem o e-mail, `listsModels`) e `ModelProbe` (`kiroJSON`, `firstColumn`). `verified` só nos quatro conferidos por `--help`; os outros aparecem, mas não entram no agents.json.
- `CLIDetector`. Procura no PATH do login shell e roda as conferências em paralelo, cada uma com limite de tempo (20 s). `CLIDetection`: caminho, versão, `Login` (`loggedIn`, `loggedOut`, `unknown`, `notChecked`, `notInstalled`), modelos, LED (`ready`, `attention`, `off`), `isSuggested` (instalado, conferido e não deslogado) e `isSelectable`. O agy usa a lista de modelos como conferência de login (uma chamada só). `notchestra agents detect` mostra o mesmo no terminal.
- `AgentSetup.build(detections:selected:templates:)`. As entradas do `examples/agents.json` (no bundle do app) dos CLIs escolhidos, na mesma ordem (lugar e instrumento do palco), sem as variantes cujo `--model` o CLI não listou (`modelNotOffered`). routing.json é o `RoutingPolicy.standard` só com esses ids (lista vazia vira todos, para continuar válido) e models.json os perfis padrão desses ids. Avisos `noAgents`, `singleAgent` e `noWriter` (só Claude e Codex, que no agents.json não editam).
- `SetupFiles`. `plan` (arquivo novo, substitui ou sem mudança, pasta da cópia) e `write`: copia os que existem para `backups/setup-<data>/` e grava os três atomicamente.
- `DemoProject.create`. `~/Notchestra-demo`: lista de tarefas em Python com README e 4 testes de `unittest`, `git init -b main` e um commit (com identidade própria, sem depender do git do usuário). Pasta com o marcador `.notchestra-demo` é reaproveitada; outra pasta não vazia é recusada sem mexer em nada. `DemoProject.request` é o pedido pronto.
- `FirstRunSetup`. `AppSettings.agentSetup` (`pending`, `done`). Abre na inicialização sem agents.json (antes de copiar o exemplo) ou com `pending`; fica `pending` até gravar ou pular. Quem já tinha agents.json antes do assistente não vê nada.

No app (`App/Notchestra/Setup/`), `SetupWizardModel` e `SetupWizardView` numa janela própria (`Window` "setup"), aberta pelo `MainWindowOpener.openSetup` (espera o `openWindow` da primeira cena) e por Ajustes > "Configurar agentes de novo…". Telas: agentes com LED e caixa de seleção, resumo dos arquivos com a oferta da folha de limites do Claude (`ClaudeLimitsReview`), e o exemplo, que cria o projeto e abre o compositor em modo orquestra com a pasta e o pedido.

### ReviewOnce (Fase 3.2)

Roda só o revisor, uma vez, sobre as mudanças de uma pasta. É o "Mandar para revisão" das sessões interativas, onde o trabalho foi feito à mão.

```swift
struct ReviewOnceConfig: Codable, Sendable {
    let reviewer: String
    let workingDirectory: String
    let task: String
    let acceptanceCriteria: [String]
    let scope: ReviewScope   // .uncommitted ou .commits(since: base)
}
```

- Pré-condições (erro antes de `runStarted`, nada gravado): config válida (revisor e tarefa), revisor no catálogo, pasta existe, repositório git com commits. `.uncommitted` exige mudanças (incluindo arquivos não rastreados); `.commits(since:)` exige que o commit exista e tenha commits depois dele até HEAD. O base é guardado como hash completo.
- Não cria branch nem commit e não muda nada na pasta.
- Eventos: `runStarted("review-once")`, `roundStarted(1, 1)`, os do revisor, `verdict` e `runFinished`. Reprovar termina com `.maxRoundsReached` (a única rodada reprovou), que a UI mostra como "Reprovada". Mesma nova tentativa do review-loop quando o veredito vem fora do formato.
- Prompt: o do revisor do review-loop, com "Task the developer worked on" e a linha de inspeção trocada por "Inspect the uncommitted changes (use git status and git diff HEAD, and read the untracked files)…" ou "Inspect the commits since {base} (use git log {base}..HEAD and git diff {base} HEAD)…". Sem critérios, aprova se as mudanças fazem o que a tarefa pede.
- Logs em `~/Library/Application Support/Notchestra/reviews/<id>/` (`review.json` com config, HEAD, resultado, `detail` e veredito, `events.jsonl` e `round-01/`), fora do histórico de execuções.
- `WorkflowSteps` (interno) tem o que os dois fluxos compartilham: rodar um agente emitindo os eventos e pedir o veredito ao revisor com uma nova tentativa.
- Proteção contra revisor que altera o projeto (`WorkspaceGuard`, interno, vale para os dois fluxos). Alguns revisores só rodam headless com todas as ferramentas liberadas (`agy --dangerously-skip-permissions`, ver `docs/decisoes/0005-agy-revisor.md`), então o prompt "Do not modify any files" não basta. Antes de cada chamada do revisor (inclusive a nova tentativa) guarda HEAD, branch, o index como árvore (`git write-tree`) e cada caminho do `git status --porcelain -z --untracked-files=all`, com SHA-256 e uma cópia num diretório temporário. Depois compara: se o revisor criou, alterou ou apagou arquivos, fez commit, trocou de branch, `stash` ou `git add`, volta HEAD e branch (`reset --soft`), o index (`read-tree`) e só os caminhos que mudaram (sujo antes volta da cópia, limpo volta do index, novo é apagado). O que estava sujo antes fica como estava. A revisão termina em `.reviewerFailed` com "Reviewer 'x' changed files: a.txt (created) in round 1. … Its changes were undone…" e o aviso `RunWarning.reviewerChangedFiles` (no app, "O revisor alterou arquivos" com a lista). Também roda quando o revisor estoura o tempo ou a execução é cancelada (a restauração roda numa task destacada). No review-loop isso impede que o checkpoint da rodada seguinte commite o que o revisor escreveu. Limites: arquivos do `.gitignore` não são conferidos; pastas vazias criadas ficam; pasta sem git (review-loop sem checkpoints) não tem proteção.
- Caminhos ignorados (`IgnoredPaths`, padrão `[".claude-flow/", "Package.resolved", "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Podfile.lock"]`, em `settings.json` como `ignoredPaths` e editável em Ajustes > Caminhos que as ferramentas reescrevem). Valem em qualquer profundidade, sem curingas. Dois tipos (Fase 4.1, `docs/decisoes/0010`):
  - Pasta (termina com `/`, `isToolFolder`). Pastas que ferramentas dos agentes gravam sozinhas (o plugin claude-flow/ruflo grava `.claude-flow/`). O `WorkspaceGuard` não confere nem desfaz (revisor e maestro), o checkpoint da rodada e o commit de conflito da orquestra usam `git add -A -- :/ ':(top,exclude,glob)**/<nome>/**'`, e não contam como sujeira no review-loop, no review-once (`nothingToReview`) nem no `ProjectReadiness` do compositor.
  - Arquivo (sem `/`, `isFile`). Arquivos de lock que um build reescreve. O `WorkspaceGuard` confere e devolve como estavam, mas a mudança vai para `Report.tolerated` em vez de reprovar: só isso não reprova a revisão e vira o aviso `RunWarning.reviewerChangedIgnoredFiles` (no app, "O revisor reescreveu arquivos de lock"). São arquivos do projeto, então entram nos commits e contam como sujeira normalmente (a mudança do executor num `package-lock.json` é commitada).
  - A lista vai por `RunContext.ignoredPaths`, `Orchestra(ignoredPaths:)`, `Maestro` e `WorktreeManager`; o app e a CLI leem `AppSettings.load()` ao iniciar cada execução.
- Erro passageiro do agente (Fase 4.1). `TransientAgentError.patterns` lista pedaços das mensagens de erro de serviço das CLIs ("dispatch failure", "internal error", "rate limit", "overloaded", conexão caída...). Quando o executor ou o revisor falha (exit != 0 ou `is_error`) e o `failureMessage`, o fim do stderr (4.000 caracteres) ou as últimas 5 linhas do texto casam com um padrão, `WorkflowSteps.runAgent` emite `RunWarning.agentRetried` (agente, papel, rodada, tentativa, motivo), espera `RunContext.transientRetry.delay` (1 min) e repete a mesma chamada, até `maxRetries` (2) vezes, sem rodada nova. Vale para o review-loop (e as tarefas da orquestra) e o review-once. Timeout, executável ausente e outros erros não repetem. `fake-executor.sh` e `fake-reviewer.sh` têm `FAKE_TRANSIENT_FAILS`, `FAKE_TRANSIENT_MESSAGE` e `FAKE_TRANSIENT_STATE`.
- `GitInspector.workingChanges()` (mudanças contra HEAD com não rastreados, que contam todas as linhas como adicionadas, binário sem contagem) e `recentCommits(limit:)` (`CommitSummary`).
- `ReviewDraft` (Sessions/). Campos do painel: tarefa, critérios um por linha (com ou sem `-`), revisor (padrão: outro agente instalado que não o da sessão), escopo e commit base (padrão: o anterior ao mais novo). `blockers` e `makeConfig`.
- `TypedInput` (Sessions/). Reconstrói as linhas enviadas na sessão a partir dos bytes digitados (ignora sequências de escape, Backspace apaga, Ctrl-U e Ctrl-C limpam, Return envia, Ctrl-J e colagem ficam na linha). `suggestedTask` junta os pedidos, sem comandos `/` nem respostas de uma palavra, e preenche a tarefa do painel. O texto que o app escreve no terminal não entra.

- `ReviewFeedback` (Sessions/). Texto do "Colar no terminal": resumo e issues (`- [high] descrição (arquivo)`) e o pedido de correção. Com bracketed paste ligado pelo programa (claude, kiro-cli) vai como uma colagem de várias linhas entre `ESC[200~` e `ESC[201~`; sem ele vai numa linha só, porque um `\n` mandaria a linha. Nunca termina com Enter. Caracteres de controle do veredito (ESC, CR, C1) são removidos, para a resposta do revisor não fechar a colagem nem apertar teclas.

No app, `SessionReviewModel` (um por sessão) lê o git, roda o `ReviewOnce` e guarda o `RunState`. `SessionReviewPanel` fica à direita do terminal, que continua usável durante a revisão.

### Sessões interativas (Fase 3.2)

`Sessions/`, sem UI. O app desenha o terminal com o SwiftTerm (`docs/decisoes/0004`) em `App/Notchestra/Main/Sessions/`.
- `SessionLaunch.make(agent:directory:searchPath:)`. Caminho absoluto do executável (o `execve` do pseudo-terminal não procura no PATH), `interactiveArguments` (sem o campo, nenhum argumento) e o ambiente: o do app com o PATH do login shell, `TERM=xterm-256color`, `COLORTERM=truecolor`, `LANG` UTF-8 se faltar, sem `NO_COLOR` nem as variáveis `XPC_*`, e o `environment` do agente por cima. Erros: executável não encontrado, pasta não existe.
- `SessionExit`. Decodifica o status cru do `waitpid` (saiu com código N, sinal N, desconhecido).
- `TerminalSession`. Agente, pasta, estado (`starting`, `running`, `stopping`, `exited(SessionExit)`, `stopped`, `failed`), início e fim do lançamento atual (o tempo congela no fim), número de lançamentos e título do programa. Encerrar pedido pelo usuário vira `stopped`, qualquer que seja o status. Reiniciar zera o relógio.
- `SessionList`. Ordem da sidebar, sessões vivas, próxima seleção ao fechar e nome com número quando há duas do mesmo agente na mesma pasta.
- `NewSessionDraft`. Agente e pasta do "Nova sessão", padrão no primeiro agente instalado e bloqueios (sem agente, não encontrado, sem pasta, pasta não existe).
- `AgentChannel`. Cor do canal do agente (`docs/design/MASTER.md`) pelo id ou executável; os outros usam o acento. O campo `color` no agents.json fica para a Fase 3.4.

- `SessionQuitPolicy.decide(_:)`. Sair sem sessão viva fecha direto; com sessões vivas pergunta, com título no singular ou plural e a lista (até 5) de agente e pasta. `TerminalSession.endBanner` dá a faixa embaixo do terminal quando o processo acabou (código de saída, encerrada pelo usuário ou não abriu).

No app, `SessionsModel` (dono das sessões, vive o app inteiro) e `SessionTerminal` (um `LocalProcessTerminalView` por sessão, dentro de um container que o SwiftUI só empresta). Por isso fechar a janela não mata nada (o app continua na barra de menu). `AppDelegate.applicationShouldTerminate` aplica o `SessionQuitPolicy` com um `NSAlert` ("Encerrar e sair" ou "Cancelar") e, ao confirmar, manda SIGKILL para o grupo de cada sessão. Quando o processo morre, a última tela fica e embaixo dela aparece a faixa com o código de saída e "Reiniciar" (⇧⌘R). Encerrar manda SIGHUP e SIGTERM para o grupo do processo e SIGKILL depois de 3 s. Reiniciar cria um terminal novo (tela limpa) no mesmo container; com o processo vivo, encerra primeiro e abre de novo quando ele sai. `scripts/check-sessions.sh` (`--check-sessions`, só em debug) abre sessões reais com `Tests/Fixtures/fake-interactive.sh` e confere pseudo-terminal, ambiente, pasta, argumentos, teclado, janela fechada, painel de revisão com o `fake-reviewer.sh`, colar com e sem bracketed paste, código de saída, Reiniciar, Encerrar e matar tudo ao sair.

### Limites de uso (Fase 3.3)

`Usage/`, sem UI. Decisões e o que foi tentado em `docs/decisoes/0006-limites-de-uso.md`.
- `UsageWindow`. Janela de cota: id, duração (`Span`: 5h, dia, semana, mês), nome do fornecedor quando há várias, percentual usado e reset. Depois do reset conta como 0.
- `UsageSnapshot`. Janelas de um agente, origem (`UsageSourceKind`), quando foi lido e plano. Velho depois de 30 min. `windowsOverLimit` (80%).
- `UsageSource`. Protocolo por fornecedor: `read(agent:now:) -> UsageReading` (`.snapshot` ou `.unavailable(UsageProblem)`). `UsageSources.kind(for:)` escolhe pelo executável (depois pelo id).
- `UsageAlert.alerts(executor:reviewer:snapshots:now:)`. Aviso do compositor: a janela mais usada de cada agente escolhido, a partir de 80%, uma vez por agente.
- `ClaudeUsageSource`. Lê `usage/claude.json`, gravado pelo script de status line (`{"captured_at", "status"}`).
- `ClaudeStatusLine.script` e `ClaudeStatusLineSetup`. O script (`/bin/sh`, sem jq nem python) fica em `Application Support/Notchestra/bin/claude-statusline.sh`. Lê o JSON que o Claude manda, grava em `usage/claude.json` (só quando tem `rate_limits`, para uma sessão de API key não apagar o último dado bom) e imprime "5h 85% · 7d 41%". Com uma status line anterior, roda o comando dela com a mesma entrada e devolve a saída dela. O setup edita `statusLine` no `~/.claude/settings.json` (ou `$CLAUDE_CONFIG_DIR`). `plan()` mostra antes e depois, o encadeamento, o backup e se o arquivo será reformatado (chaves em ordem alfabética). `enable(plan)` faz backup em `Notchestra/backups/claude-settings-<data>.json`, guarda a status line anterior em `usage/claude-statusline-setup.json`, grava o script e o settings.json, e recusa se o arquivo mudou depois do plano (SHA-256). Status line que não é comando não é encadeada (erro, nada é gravado). `disable()` faz backup, devolve a status line anterior (ou tira a chave) e apaga o script. No app, Ajustes > Limites de uso (`ClaudeLimitsModel`, `ClaudeLimitsSection`) mostra uma folha com as mudanças antes de gravar.
- `CodexUsageSource`. Último evento `token_count` com janelas nos 10 arquivos de sessão mais novos (`$CODEX_HOME/sessions`, padrão `~/.codex/sessions`). `primary` e `secondary`, com `resets_at` ou o antigo `resets_in_seconds`. Não lê `auth.json`.
- `AgyUsageSource`. `agy -p /usage --output-format json` (sem turno do modelo). Um bucket por janela, com o nome do grupo.
- `KiroUsageSource`. `kiro-cli chat --no-interactive /usage`, em texto. Uma janela mensal "credits" com o plano.
- `UsageCommand` (interno). Roda o comando de uso com o executável e o ambiente do agente, numa pasta temporária, com limite de 30 s. Executável ausente vira `.notInstalled`, saída diferente de zero vira `.commandFailed` com a última linha.
- `UsageReader`. Escolhe a fonte pelo `UsageSources.kind(for:)` e lê todos os agentes em paralelo. `standard()` monta as quatro fontes. `refreshInterval`: 1 min para arquivos, 10 min para comandos.
- `UsageBoard`. O que o app mostra por agente: o último snapshot bom, o problema da última leitura e quando foi. Leitura que falha mantém o snapshot anterior, a não ser que o problema seja "não ativado" ou "sem fonte".
- `IslandMode.limits`. Sem execução na tela (parada, ou resultado já dispensado), o ponteiro parado no notch (`pointerAtNotch`) ou sobre a ilha abre a ilha com os limites.

No app (`App/Notchestra/Usage/`), `UsageModel` (um por app, dono do `UsageBoard`) lê os arquivos a cada minuto em segundo plano e os comandos só quando os limites aparecem na tela (sidebar, compositor, ilha, janela que volta para a frente), no máximo a cada 10 min. "Atualizar limites" no menu de contexto força a leitura. Sem o modelo do app (snapshots e verificações de debug) nada é lido (`UsageModel.inert()`). Seção "Limites" no fim da sidebar (janela mais usada de cada agente, `UsageBar`), ilha com todas as janelas (`IslandLimitsView`) e aviso no compositor (`UsageAlert`, texto em `UsageText`). O ponteiro no notch é visto por monitores de `mouseMoved` (global e local, sem permissão de Acessibilidade) em `NotchPointerWatcher`: 0,25 s parado no notch para abrir, 0,4 s fora para soltar. Só em telas com notch.

## Orquestra (Fase 4)

Especificação de produto em `docs/ORQUESTRA.md`. Código em `Sources/NotchestraCore/Orchestra/`, sem UI.

### Partitura e maestro

- `Score` (pedido, resumo, `tasks`) e `ScoreTask` (`id`, `title`, `description`, `criteria`, `dependsOn`, `kind` em `TaskKind`, `complexity` 1 a 3, `files`, `agent` sugerido pelo maestro, `role` (rótulo curto do músico, "Testes") e `why` (uma frase sobre a sugestão), opcionais e vazios viram nil, e `executor`, `reviewer` e `reason`, preenchidos pelo roteador). Campos opcionais faltando no JSON do maestro viram listas vazias, `code` e complexidade 2.
- `Score.problems` (`ScoreProblem`): sem tarefas, id vazio ou repetido, título vazio, complexidade fora de 1...3, dependência inexistente ou de si mesma, ciclo (com o caminho). `depths` dá a coluna de cada tarefa na tela e `topologicalOrder` a ordem de merge (dependências antes, ordem do plano no empate).
- `ScoreParser`. Último bloco `<<<NOTCHESTRA_SCORE ... NOTCHESTRA_SCORE>>>`, JSON `{"summary", "tasks": [...]}`, e valida. Plano inválido também é erro de formato.
- `ProjectContext.gather`. `git ls-files` (até 300) e o começo (4.000 caracteres) de README.md e AGENTS.md (CLAUDE.md só sem AGENTS.md).
- `MaestroPrompts.plan`. Pedido, arquivos, guias, agentes disponíveis (id, nome, modelo) e regras: critérios verificáveis, `dependsOn` só quando precisa, tarefas paralelas sem os mesmos arquivos, 1 a 8 tarefas, não alterar arquivos.
- `Maestro.plan`. Roda o agente na pasta do projeto entre snapshots do `WorkspaceGuard` (maestro que altera arquivos falha e tem as mudanças desfeitas). Bloco ausente, JSON quebrado ou plano inválido ganham uma nova tentativa com o erro; depois disso `.invalid`. Agente que falha ou responde vazio dá `.failed`. Devolve as tentativas (prompt, texto, saída crua) para os logs.
- `Tests/Fixtures/fake-planner.sh`. Plano padrão de 3 tarefas (t1 e t2 independentes, t3 depende das duas), `FAKE_SCORE`, `FAKE_BROKEN_CALLS`, `FAKE_PROMPT_FILE`, `FAKE_SIDE_EFFECT`.

### Roteador

- `RoutingPolicy` em `Application Support/Notchestra/routing.json` (sem arquivo, o padrão `RoutingPolicy.standard`; arquivo quebrado é erro, para não ignorar a edição do usuário; chave ausente usa o padrão). `maestro`, `executors` e `reviewers` (regras com `kinds` e `complexity` opcionais e `agents` em ordem de preferência; toda regra que casa adiciona os agentes, então as específicas vêm antes), `conflictResolvers`, `maxParallel` (3), `maxPerAgent` (2), `agentLimits` por id, `quotaLimitPercent` (80) e `followMaestroSuggestions`. `unknownAgents(in:)` lista ids que não estão no agents.json (não é erro: o roteador pula).
- Padrão. Executores são os que escrevem (Kiro e suas variantes, depois Gemini). Claude e Codex do agents.json padrão não editam arquivos (Claude sem Edit e Write, mas com Bash livre para rodar código, ver `docs/decisoes/0008`; Codex com `--sandbox read-only`), então revisam. Desde a Fase 4.1 as regras são listas de permissão largas (todos os Kiro e Gemini para código, todos os revisores numa regra só) e o perfil escolhe pelo nível e pelo custo. Os ids das variantes vêm antes dos ids base, então um agents.json antigo continua funcionando.
- `Router` com `AgentStatus` por agente (instalado, falhou no último teste, `UsageSnapshot`), `ModelProfiles` e `RoutingHistory`. Pula agente fora do catálogo, não instalado, que falhou no teste, com janela de cota acima do limite (janela já resetada conta 0) ou excluído pelo chamador. Agente com o limite de tarefas simultâneas vai para o fim da fila; se todos estão no limite, fica o primeiro (`overLimit`, a tarefa espera vaga). O routing.json é a lista de permissão e a ordem de preferência; o perfil decide entre os permitidos (Fase 4.1, `docs/decisoes/0010`):
  - Executor. Primeiro os candidatos cujo nível no tipo da tarefa alcança a complexidade (um nível a menos com histórico ruim naquele balde), pelo menor custo; empate (até 0,5%) vai para o melhor histórico (aprovação, depois aprovação na rodada 1, só com 3 amostras dos dois lados), depois o mais rápido, depois a sugestão do maestro, depois a ordem do routing.json. Depois os sem perfil, na ordem do routing.json. Por último, só se não houver mais ninguém, os abaixo do nível, o mais forte primeiro (`choice.belowLevel`). Nunca um abaixo do nível para economizar. A sugestão do maestro só desempata.
  - Revisor. Nunca o executor. Nível primeiro (capaz, sem perfil, abaixo), dentro de cada um outra família (`AgentFamily`) antes da mesma, e dentro disso o menor custo. Sem histórico.
  - Sem perfis (`ModelProfiles.none`, o padrão do `Router` e da `Orchestra`) todos contam como "sem perfil", que é a ordem do routing.json de antes.
- `ModelProfile` e `ModelProfiles` em `Application Support/Notchestra/models.json` (sem arquivo, `ModelProfiles.standard`; exemplo em `examples/models.json`; arquivo quebrado é erro). Por id do agents.json: `label`, `levels` (1 a 3 por `TaskKind`, tipo ausente conta 1), `inputCost` e `outputCost` por milhão de tokens, `unit` (`usd` ou `credits`, convertido por `creditPriceUSD`, padrão 0,02 do plano Pro do Kiro) e `speed` (só desempate). Entradas do arquivo são mescladas campo a campo sobre o perfil embutido do mesmo id. Agente sem entrada usa o perfil que o `model` ou o id nomeiam (`opus`, `sonnet`, `haiku`, `flash`, `pro`, `codex`, `gpt`; variante do Kiro quando roda `kiro-cli`). `unitCost` (80% entrada e 20% saída) ficou só como preço rápido por milhão; o roteador compara o custo estimado da tarefa (`CostEstimator`, Fase 4.1). Padrões: Opus e Gemini Pro 3 em tudo; Sonnet 3 em code e ui, 2 no resto; Haiku e Gemini Flash 1, e 2 em docs e research; Kiro com o nível do modelo que usa, Kiro Auto 2 em tudo; Codex 3 em code, refactor e tests.
- `TokenEstimate`, `TaskEstimate` e `CostEstimator` (Fase 4.1, `docs/decisoes/0011`). Tokens de entrada efetiva (sem cache mais 10% do cache) e saída por papel, tipo e complexidade para a tarefa inteira (`TokenEstimate.standard`: executor 80k/5k, 250k/15k, 600k/35k; revisor 40k/2k, 100k/4k, 200k/8k; fator por tipo, docs 0,6 a refactor 1,3). `RoutingHistory.tokenEstimate` troca pela média real do agente no balde (`history`) ou dos outros agentes (`similar`). `CostEstimator.estimate(task)` multiplica pelo perfil (`ModelProfiles.cost`); agente sem perfil tem tokens sem preço. O `Router` usa esse custo para escolher executor e revisor e grava `ScoreTask.estimate` em todas as tarefas de `route(score)`; o `ScoreEditor` refaz a estimativa a cada edição. `RoutingReason.Choice.unitCost` passou a ser o custo estimado da tarefa.
- `CostSummary` (Fase 4.1). Estimado (das estimativas do plano) e real (`CallTotals` das chamadas) por agente e por tarefa, com o maestro (`OrchestraEvent.maestroUsage`). `CostSummary.estimate(of:)` para o modo aprovação, `OrchestraState.costSummary` ao vivo, `OrchestraRecord.costs`, `maestroCalls` e `TaskSummary.calls` no `orchestra.json` (o recorder salva também nos `agentUsage` das tarefas).
- `RoutingHistory`. Por (agente, tipo, complexidade): amostras, aprovadas, aprovadas na rodada 1, rodadas e falhas do executor. `build(orchestras:runs:)` lê o `kind` e a `complexity` da partitura de cada `orchestra.json` e o resultado das execuções das tarefas (`TaskSummary.runIds`); conflito (`-fix`), execução aberta, cancelada e falha do revisor ou veredito inválido não contam. Com pelo menos 3 amostras e menos de 60% aprovadas, o agente conta um nível abaixo naquele balde (`demotion`). Também guarda os tokens reais por (agente, papel, tipo, complexidade) a partir de `RunRecord.calls`, só de execuções fechadas, não canceladas e com todas as chamadas do papel medidas (`tokens`, `addTokens`). `load()` lê `orchestras/` e `runs/`; o app e o `notchestra orchestrate` passam o histórico e os perfis para a `Orchestra`.
- `AgentCheckLog` (`agent-checks.json`). Último resultado do Testar (página Agentes) e do `notchestra agents check` por agente, com uma impressão digital da definição testada: mudar o agente no agents.json descarta o resultado antigo. O compositor (ao abrir) e o `notchestra orchestrate` preenchem `AgentStatus.failedLastCheck` com ele. Um teste que passa limpa a marca.
- `route(_ score:)` roteia todas as tarefas; as da mesma profundidade contam juntas para o limite por agente. Tarefas com agentes escolhidos pelo usuário (`executorSource == .user`) ficam como estão. `maestro()` e `conflictResolver(excluding:)`.
- `RoutingReason` (guardado em `ScoreTask.routing`): de onde veio o executor e o revisor (`maestro`, `policy`, `user`), se o revisor é de outra família, `overLimit`, os agentes pulados com o motivo e, com perfis, `choice` (nível exigido, rótulo, nível e custo do executor, o segundo colocado e o custo dele, `saving` em vezes ou percentual, o desempate, `belowLevel` e os `demoted` pelo histórico) e `reviewerChoice`. Escolher o agente na mão apaga o `choice` (o motivo era da escolha do roteador). Campos novos são opcionais, então partituras antigas continuam lendo. `description` em inglês para a CLI; o app traduz ("Sonnet. Dá conta de complexidade 2 e custa 41% menos que Opus. Kiro Auto descartado. Aprovou 2 de 5 em código nível 2."). O cartão do modo aprovação mostra o começo e o inspetor da tarefa, o motivo inteiro.
- `MaestroPrompts.plan` (Fase 4.1). Menor número de tarefas que ainda paraleliza bem (1 a 8), cada uma autocontida com os arquivos em `files`, sem tarefas tão pequenas que o custo fixo de um agente domine, e a régua de complexidade (1 mecânica e localizada, 2 lógica em poucos arquivos, 3 desenho, decisão ou mudança espalhada).

### Aprovação

- `Approvals/`, genérico (não sabe de orquestra). `ApprovalRequest`: id, `kind` (`planApproval`, `taskFailed`, `finalReviewRejected`), título, detalhe, opções (`id`, `label`, `role` primary, normal ou destructive), `createdAt` e `context` (`orchestraId`, `taskId`). `ApprovalResponse`: opção, canal (`window`, `island`, `cli`, `auto`, depois `discord`), quem respondeu, quando e uma nota opcional.
- `ApprovalCenter` (actor). `ask` abre o pedido e espera; `respond` aceita a primeira resposta e recusa as outras (`unknownRequest`) e opções que não existem (`unknownOption`). Cancelar quem pergunta retira o pedido (`withdrawn`). `changes()` começa com os pedidos abertos, para um canal que conecta depois. `pending` e `resolved` para a tela.
- `OrchestraApprovals`. Os pedidos da orquestra e os ids das opções: plano (`approve`, `cancel`), tarefa que falhou (`retry` com outro agente, `skip`, `cancel`) e revisão final (`accept`, `wave`, `cancel`). Títulos em inglês; o app monta o texto em português pelo `kind` e pelo `context`.
- `ScoreEditor`. Edição do plano antes de aprovar: trocar executor e revisor (vira `source == .user`, que o roteador respeita), título, descrição, critérios (uma linha cada, com ou sem `-`), tipo, complexidade (1 a 3), dependências, remover (tira das dependências das outras) e adicionar (`tN` seguinte, título vazio bloqueia). Com um `Router`, mudar tipo, complexidade, dependências ou a lista de tarefas roteia de novo as tarefas que o usuário não escolheu. `blockers` (problemas da partitura, sem executor ou revisor, o mesmo agente nos dois, agente fora do catálogo), `blockers(for:)` por tarefa, `revert()` e `approvedScore()`.

### Worktrees

- `WorktreeManager` (actor, chamadas serializadas por um lock próprio, porque o git trava o repositório e métodos de actor se intercalam em cada `await`). Nunca troca o branch nem mexe nos arquivos da pasta do projeto. Tudo acontece em `Application Support/Notchestra/worktrees/<orqId>/`.
- `prepare()` cria `notchestra/orq-<id>` a partir do HEAD e o worktree `integration/`, onde ficam os merges. Recusa pasta sem git, sem commits ou com o branch já existente.
- `createTaskWorktree(taskId)` cria `<taskId>/` no branch `notchestra/orq-<id>-<taskId>` a partir da integração naquele momento (dependências já mescladas estão incluídas). Uma nova tentativa recria o worktree e reinicia o branch (`-B`). O git não permite `orq-<id>` e `orq-<id>/t1` ao mesmo tempo (um ref seria arquivo e pasta), por isso o hífen em vez da barra do `docs/ORQUESTRA.md`.
- `merge(taskId, title:)` faz `merge --no-ff` (um commit "notchestra: merge t1 · título" por tarefa). Sem commits novos dá `.nothingToMerge`. Conflito aborta o merge, devolve os arquivos (`.conflict(files:)`) e deixa a integração como estava.
- `createConflictWorktree(taskId)` cria `<taskId>-fix/` no branch `...-<taskId>-fix` a partir da integração, mescla o branch da tarefa e commita com os marcadores de conflito. O agente resolve ali (review-loop normal) e `mergeResolved` mescla o resultado.
- `integrationDiff()` e `changedFiles()` (base → integração). `removeTaskWorktree` e `cleanup()` removem os worktrees (`worktree remove --force` e `prune`) e mantêm todos os branches para inspeção.
- `ReviewLoopConfig.branch` (opcional). Branch dos checkpoints; quando a pasta já está nele (worktree da tarefa), o review-loop não cria outro. Sem o campo continua `notchestra/<runId>`.

### Agendador e eventos

- `OrchestraConfig`: pedido, pasta, `maxParallel` (sem valor, o do `routing.json`), `maxRounds` por tarefa (3), `autoApprove`, `maestro` (sem valor, o primeiro disponível da política), `finalReview` e `maxWaves` (passo 7).
- `Orchestra.run()` devolve `AsyncThrowingStream<OrchestraEvent, Error>`. Pré-condições (`OrchestraError`: config, pasta, git, commits, maestro) são lançadas antes de `.started`; depois disso tudo termina com `.finished(OrchestraOutcome, detail)`, inclusive erro de git (`.failed`). Fases: maestro planeja (`.planningStarted`, `.maestroOutput`), roteador (`.planReady` com a partitura roteada), aprovação (`.approvalRequested`, `.approvalResolved`, `.planApproved`), integração (`.integrationReady`), agendador, limpeza dos worktrees (destacada, para rodar também no cancelamento) e `.finished`.
- Aprovação do plano pelo `ApprovalCenter`. A edição volta por `OrchestraControl.submit(score)` antes de responder `approve`, para o `ApprovalRequest` continuar genérico (Discord aprova sem editar). O plano editado passa pelo `ScoreEditor` de novo; com bloqueios, termina `.failed`.
- `OrchestraScheduler` (interno). Tarefa começa quando as dependências estão mescladas, há menos de `maxParallel` rodando e executor e revisor estão abaixo do limite (uma tarefa rodando conta para os dois). Tenta na ordem topológica. Cada tarefa roda o `ReviewLoop` (via `RunSession`) no seu worktree e branch, com `OrchestraPrompts.task` (a tarefa, o pedido inteiro e as outras tarefas, "faça só esta"). Os `RunEvent` saem como `.taskRun(taskId, evento)` e cada execução fica no `RunStore` (`.taskStarted` traz o `runId`). O `RunContext.origin` grava no `run.json` o campo `orchestra` (`RunOrigin`: orquestra, tarefa e pasta do projeto), e `RunRecord.projectPath` usa essa pasta em vez do worktree. Assim a sidebar e a lista agrupam as tarefas no projeto de origem.
- Migração na leitura (`RunStore`). Execução de tarefa sem o campo: `record(runId:)` procura a tarefa no `orchestra.json` (pasta pai do worktree), sem gravar nada. Se o `orchestra.json` não existe mais, `list()` reconhece a tarefa pelo caminho `<orqId>/<tarefa>` e pelo branch `notchestra/orq-<orqId>-<tarefa>`, e o projeto é o que tem o `baseCommit` (`git cat-file -e`) entre os projetos das outras execuções. Nesse caso grava só a chave `orchestra` no `run.json` das execuções fechadas.
- Merge assim que a tarefa é aprovada (serializado no `WorktreeManager`), então uma dependência está sempre na integração antes das dependentes começarem. Tarefas independentes entram na ordem em que terminam.
- Conflito (`.taskConflict`) vira uma execução `purpose: .resolveConflict` com o primeiro `conflictResolvers` disponível e um revisor de outra família, no worktree `-fix` (`OrchestraPrompts.resolveConflict` e critérios de "sem marcadores"). Se falhar ou conflitar de novo, a tarefa falha.
- Tarefa que falha (`.taskFailed`) pede decisão (`OrchestraApprovals.taskFailed`) num filho do grupo, então as independentes continuam. `retry` roteia de novo sem os executores já tentados (`.taskRerouted`) e recria o worktree a partir da integração atual (o que também resolve conflitos antigos). `skip` pula a tarefa e, em cascata, as dependentes (`.taskSkipped(dependency:)`). `cancel` cancela tudo; os agentes são mortos (`RunSession.cancel` e espera do `run.json`) e os branches ficam. Com `autoApprove`: uma nova tentativa com outro agente, depois pula.
- `OrchestraControl`: `pause()` (nada novo começa, as que rodam continuam; `.paused`) e `resume()` (`.resumed`). `waitUntilResumed` é cancelável.
- Resultado: `.completed` (tudo mesclado), `.partial` (com tarefas puladas), `.cancelled`, `.planCancelled`, `.failed`. `.approved` e `.notApproved` vêm da revisão final.
- `Tests/Fixtures/fake-executor.sh` ganhou `FAKE_FILE_FROM_PROMPT` (arquivo da linha "Files you will probably touch"), `FAKE_TAG_WITH_PWD` (linhas diferentes por worktree, para causar conflito), `FAKE_RESOLVE_CONFLICTS`, `FAKE_LOG` e `FAKE_SLEEP` (para provar duas tarefas ao mesmo tempo).

### Revisão final e ondas

- Com `finalReview` (padrão) e pelo menos uma tarefa mesclada, o maestro revisa o resultado inteiro (`Maestro.review`, `.finalReviewStarted(wave)`): pedido, tarefas feitas e puladas e o diff base → integração (até 60.000 caracteres, o resto com git). Roda no worktree de integração (pode compilar e rodar testes), com o `WorkspaceGuard` e a mesma nova tentativa do veredito. Responde com o `NOTCHESTRA_VERDICT` de sempre (`.finalVerdict`).
- Aprovado: `.approved`. Reprovado e ainda há ondas (`maxWaves`, padrão 2): `CorrectionWave.tasks` transforma as issues em tarefas (`w<onda>-<n>`, uma por arquivo, as sem arquivo juntas no fim, complexidade pela pior severidade, sem dependências entre si), o roteador escolhe os agentes (`.waveStarted`) e o mesmo agendador roda a onda sobre a integração. Depois revisa de novo.
- Reprovado na última onda, ou maestro que falha na revisão: pedido `finalReviewRejected` (`accept` termina `.notApproved` com o resumo; `cancel` termina `.cancelled`). Com `autoApprove`, `accept`. As ondas não pedem aprovação do plano.
- `fake-planner.sh` responde revisões finais quando o prompt pede o bloco de veredito (`FAKE_REVIEW_APPROVE_AT`, `FAKE_REVIEW_ISSUES`, `FAKE_REVIEW_EXIT_CODE`, `FAKE_REVIEW_PROMPT_FILE`).

### Persistência e estado

- `OrchestraState` (puro, como o `RunState`). `apply(_:at:)` recebe `OrchestraEvent` e calcula fase (`planning`, `awaitingApproval`, `running`, `reviewing(wave)`, `finished`), a partitura atual (agentes depois de trocas, ondas no fim), `TaskProgress` por tarefa (estado `pending`, `running`, `resolvingConflict`, `waitingDecision`, `merged`, `skipped`, `cancelled`; execuções, tentativa, agentes, rodada, agente ativo e papel, último veredito, commit, arquivos em conflito, motivo, onda), pedidos abertos, respostas, vereditos finais, pausa, tempo (congela no fim) e as últimas linhas do maestro. `progress` dá o "4/7" (mescladas e puladas contam como feitas), `runningTasks` as que têm agente agora. No fim, tarefas que ainda rodavam viram `cancelled`. `replay` reconstrói do disco.
- `OrchestraStore` em `Application Support/Notchestra/orchestras/<id>/`: `orchestra.json` (`OrchestraRecord`: config com a pasta resolvida, horários, resultado e `detail`, maestro, partitura, resumo por tarefa com os `runIds` no `RunStore`, branch de integração, base, decisões e ondas), `events.jsonl` (`StoredOrchestraEvent`, `{"at", "event"}` no `Codable` sintetizado; sem saída ao vivo: linhas dos agentes ficam no log da execução, as do maestro em `maestro/`) e `maestro/` (`plan-prompt.md`, `plan-output.txt`, `plan-retry-*`, `review-<onda>-*`). Linha final truncada é pulada. `list()` mais nova primeiro.
- `OrchestraRecorder` (interno) aplica cada evento num `OrchestraState`, grava no `events.jsonl` e regrava o `orchestra.json` a cada evento que não é de execução. `finishedAt` só aparece no `.finished`, depois da limpeza, então "aberta" quer dizer rodando ou interrompida.
- As execuções das tarefas são execuções normais do `RunStore` (aparecem no histórico), no branch `notchestra/orq-<id>-<tarefa>`. A ligação fica no `orchestra.json`.

### Tela da partitura (app)

- Núcleo: `ScoreLayout` (colunas por profundidade, linhas na ordem do plano, arestas dependência → dependente; tarefas em ciclo vão para uma coluna extra) e `OrchestraDraft` (lado "Orquestra" do compositor: paralelas 1 a 6, rodadas 1 a 10, aprovar sem perguntar; bloqueios: orquestra em andamento, sem pasta, sem pedido, pasta sem git ou sem commits, sem maestro, routing.json quebrado; pasta suja só avisa, porque os worktrees partem do HEAD). `OrchestraControl.cancel()` cancela e ainda entrega o `.finished(.cancelled)` (cancelar o consumidor do stream fecha o stream antes).
- App (`App/Notchestra/Main/Orchestra/`): `OrchestraModel` (uma orquestra ao vivo por vez, as outras lidas de `orchestras/` e relidas enquanto abertas; pausar, retomar, cancelar, responder pedidos, aprovar o plano com edição). Sidebar "Orquestras" com o número das que rodam; lista no meio (`OrchestraListView`); detalhe com `OrchestraHeaderView` (pedido, pasta, branch, maestro, estado, progresso 4/7, tempo, quem roda agora com o LED do canal, Pausar/Retomar e Cancelar) e `ScoreGraphView` (cartões por coluna, linhas tracejadas até a dependência ser mesclada, verdes depois). `ScoreCardView`: rótulo (`ScoreTask.label`, "T3 · TESTES", ou só o id e o tipo sem `role`), estado, título, LED e nome do executor com o modelo, revisor, rodada e tentativa, último veredito. Clicar abre a execução da tarefa por cima da partitura (`openTaskRun`, "Voltar para a partitura" ⌘[). Resultado e revisões finais embaixo.
- Compositor: seletor "Execução simples | Orquestra". No modo orquestra o texto vira "Pedido", critérios e agentes saem, entra o painel "Orquestra" (maestro escolhido pelo roteador, paralelas, rodadas, aprovar sem perguntar) e o botão vira "Planejar". O roteador recebe instalado ou não (`AgentAvailability`) e os limites do `UsageModel`.
- Snapshots: `scripts/snapshots.sh docs/screens/fase-4 "" fase-4` (`DemoOrchestra`, estados feitos com eventos pelo `OrchestraState` real).

### Palco (app)

- Núcleo (`Sources/NotchestraCore/Orchestra/Stage/`). `OrchestraStage` recebe os mesmos `OrchestraEvent` (com a data) e guarda por tarefa as últimas 14 linhas do executor e do revisor (`LineRing`, buffer circular; a revisão nova começa vazia, uma execução nova também), as linhas por segundo (`LineRate`, janela de 2 s, e `LineRate.meter`, um segmento a cada 3 linhas/s), a última ação do agente ativo (ferramenta, comando ou erro; o último texto enquanto não há), os arquivos editados (`✎ Edit caminho`), o +/− lido do git (`setChanges`), os vereditos por rodada, o início da execução e a hora do merge. `actionLine` dá a linha da ilha ("Claude · Sonnet T5 · $ swift test"). `StageLayout` monta os tiles (`StageTile`) na ordem decisão, falhou, rodando, revisando, mesclada há menos de 2 s, na fila, esperando dependência, e os chips de "Concluídas" (`StageChip`: mesclada, pulada, cancelada), com os pips de rodada (`RoundPip`) e 2 ou 3 colunas pela largura. `MaestroSummary` dá o estado do maestro, a linha ("T1 mesclada na integração. T2 e T3 tocando. T5 parou e espera você."), os pips de progresso e a onda. `OrchestraViewChoice` escolhe Palco ou Partitura (Palco durante a execução, Partitura na aprovação e no fim; a escolha do usuário vale até a orquestra mudar de momento). `UpdateThrottle` limita a 10 atualizações por segundo. `ScoreCard` (Fase 3.4) dá o tom de cada cartão da Partitura (executando, revisando, decisão, falhou, mesclada, na fila, parada), o agente que trabalha agora (a borda e o LED acendem na cor do canal dele) e os pips de rodada.
- App. `OrchestraModel` aplica cada evento no `OrchestraStage` na hora e publica a cópia observada pelo `UpdateThrottle` (com uma atualização atrasada para não perder a última linha). Linhas de saída não passam mais pelo `OrchestraState` nem pelo `onEvent`. A cada 3 s lê o +/− das tarefas rodando (`RunChanges.load` do run). A ilha recebe o palco por `onStage`. Só a orquestra ao vivo tem linhas; as do disco mostram o palco sem log.
- Telas em `App/Notchestra/Main/Orchestra/Stage/` (`OrchestraStageView`, `MaestroStripView`, `StageTileView`, `StageStyle` com as cores do MASTER até o tema do passo 3). Clique ou Enter abre a execução da tarefa, Esc (fora da busca do terminal) ou ⌘[ volta, ⌘1 a ⌘9 focam os tiles. A faixa do maestro mostra o mascote (Fase 3.4, passo 6).
- Palco como orquestra (Fase 4.2, passo 12). Núcleo: `SeatChart` (um lugar fixo por agente na ordem do agents.json, os que não estão no catálogo depois, por id; semicírculo atrás do maestro, em duas fileiras alternadas acima de 7 lugares), `Instrument` (oito instrumentos, um por lugar, então lugar e instrumento não mudam entre orquestras), `Musician` e `MusicianLayout` (só executores e revisores das tarefas desta orquestra; pose por tarefa: executor trabalhando toca, revisor trabalhando e o executor da tarefa em revisão ouvem, executor de tarefa em decisão levanta a mão, executor de tarefa mesclada há menos de `bowDuration` = 2 s faz reverência, o resto fica parado; com várias tarefas vale mão levantada, tocando, ouvindo, reverência; um selo por tarefa, linhas por segundo somadas, última ação do agente em cada tarefa). `OrchestraStage.agentLineCounts` conta as linhas por agente e `BatonMotion.swing(follows:)` faz o instrumento bater a cada linha, como a batuta. App: `OrchestraPitView` no topo do Palco (chão em `Canvas`, maestro com a batuta no `lineCount` somado, um `MusicianView` por agente com `InstrumentShape`, hover com tarefas e última ação, clique e selos abrem a `TaskTerminalWindow`), recolhível (`OrchestraModel.showsPit`, vale até fechar o app; recolhido vira uma linha com um LED por músico). Com o palco aberto a faixa do maestro esconde o mascote.

### Aprovação na tela e na ilha (app)

- Modo aprovação (`ScoreApprovalView`, só na orquestra ao vivo com o pedido do plano aberto). A mesma partitura com cartões editáveis (`EditableScoreCard`: rótulo, tipo, título, executor e revisor em menus com o modelo, o `why` do maestro e o motivo do roteador em português, remover) e o painel da tarefa selecionada (`TaskInspector`: descrição, critérios um por linha, complexidade, dependências). Tudo passa pelo `ScoreEditor` com o `Router` da orquestra, então tipo e complexidade roteiam de novo. Rodapé com o primeiro bloqueio, Adicionar tarefa, Desfazer edições, Recusar e Aprovar plano (⌘↩). Aprovar com edição manda a partitura por `OrchestraControl.submit` e responde `approve` pelo canal `window`.
- Custo (Fase 4.1). Faixa "Custo estimado" acima da partitura (`PlanCostStrip`: total, tarefas, agentes e um canal por agente), "CUSTO ≈ US$" no rodapé de cada cartão e, no inspetor da tarefa, tokens, preço e origem de executor e revisor. No fim, o painel "Custo · estimado e real" (`OrchestraCostPanel`) por agente, com "não medido" para Kiro e Codex. A CLI mostra o mesmo no plano, no fim do `orchestrate`, em `orchestras show` e em `runs show`.
- Tela simples (Fase 4.1, passo 10). O modo aprovação abre enxuto (`PlanSummaryView`): no topo custo estimado, agentes e tempo estimado; uma linha por tarefa com LED, rótulo, título curto, "Kiro · Sonnet", custo e seta; os detalhes (critérios, `why`, motivo do roteador, dependências, troca de executor e revisor) abrem na linha. Recusar, Editar (abre a edição completa com cartões, que volta por "Resumo") e Aprovar plano. Núcleo: `PlanOverview` (linhas, total, agentes), `PlanDuration` (minutos por complexidade e tipo, ajustados pela velocidade do executor entre 0,5x e 2x, e simulação do agendador com dependências e `maxParallel`) e `AgentLabel` ("Kiro · Sonnet", "Kiro · Auto"). Cartões da Partitura só com rótulo, estado, título, agente que toca agora com o modelo, pips e custo (real quando medido, senão estimado); o resto fica no hover. Tiles do Palco com o tempo no cabeçalho e só o agente que toca ao lado do título.
- Terminal separado (passo 10). "Abrir terminal" (tile e cartão) abre `TaskTerminalWindow`, um `WindowGroup(for: TaskTerminalTarget)` por tarefa: o mesmo `TerminalView` (abas, busca, copiar) com um `TerminalController` próprio, relendo do `RunStore` a execução atual da tarefa a cada segundo enquanto muda (`TaskTerminalTarget.runId`, que segue para a nova execução numa nova tentativa). Só leitura, com a linha que aponta para Pausar e o painel de decisão. "Abrir no Terminal" grava `follow.command` (`TailCommand`, `tail -n +1 -f` com aspas de shell) ao lado do `output.log` e abre no Terminal do macOS, sem pedir permissão de automação. `RunStore.append` escreve o `output.log` (`RunLog`, texto puro) junto com o `events.jsonl`; `ensureLog` monta o arquivo de execuções antigas.
- Conversa com o maestro (Fase 4.1, passo 11, `docs/decisoes/0012`). "Conversar com o maestro" no compositor (o pedido pode ficar vazio, `OrchestraDraft.blockers(conversation:)`) abre o maestro numa sessão interativa na pasta do projeto. Núcleo: `MaestroConversation` (id da orquestra, `scoreFile` em `orchestras/<id>/maestro/score.json`, instruções de `MaestroPrompts.conversation`, `start(agent:instructions:)` com `--append-system-prompt` e `--add-dir` no Claude ou a primeira mensagem nos outros, `orchestraConfig(plan:)`), `AgentConversation` (o que cada CLI permite: instrução de sistema, primeira mensagem, continuar a conversa), `InteractiveStart` (argumentos depois dos `interactiveArguments` e a mensagem digitada, `typedPayload`), `SessionLaunch.make(start:)`, `ScoreFileWatcher` (estados `waiting`, `ready`, `invalid`; `ScoreParser.parseFile` aceita o JSON puro) e `ReadOnlyGuard` (o `WorkspaceGuard` com `start`, `check` e `finish`). `OrchestraConfig.plan` pula o planejamento e registra a aprovação no canal `window`. App: `MaestroChatModel` e `MaestroChatPanel` ao lado do terminal (`SessionsModel.openMaestro`).
- Assumir uma tarefa (passo 11). `OrchestraControl.takeOver(taskId)` e `handBack(taskId, TaskHandBack)` vão para o agendador por uma fila de comandos (`nextCommand`, um filho do grupo sempre esperando; o agendador conta os outros filhos para saber se acabou ou travou). Tarefa rodando (trabalho, não conflito) tem o `RunSession` cancelado e, no fim da execução, vira `takenOver` (`.taskTakenOver(taskId, agentId, directory)`); tarefa que espera decisão recebe a opção `OrchestraApprovals.TaskOption.takeOver`. `TaskHandBack`: `review` (commit e review-loop com `ReviewLoopConfig.reviewFirst` e `baseCommit` = `WorktreeManager.taskBase`), `done` (commit e merge) e `discard` (`discardWorktreeChanges` e review-loop novo no mesmo worktree), com `.taskHandedBack`. `OrchestraState.TaskStatus.takenOver`, `canTakeOver`, `takenOverTasks`; tile e cartão com o tom `takenOver` ("Com você"). `TakeOverStart.make` continua a conversa do executor (`RunStore.lastExecutorOutput` para o id) ou abre sessão nova com o resumo da tarefa e do último veredito. App: botão "Assumir" (mão) nos tiles e cartões, `TakeOverSession` e `TakeOverPanel` (Mandar para revisão, Marcar como pronta, Descartar mudanças depois que a sessão fecha).
- Outras decisões (tarefa que falhou, revisão final) aparecem acima da partitura (`OrchestraDecisionsPanel`) com as opções do pedido.
- Ilha. `IslandMode` ganhou `orchestraApproval`, `orchestraCompact`, `orchestraExpanded` e `orchestraResult`; `IslandMode.resolve(runMode:orchestra:isHovering:orchestraResultDismissed:)` decide: decisão pendente da orquestra sempre aparece; senão a execução simples na tela ganha; senão a orquestra rodando; senão o resultado dela até sumir (5 s, como o da execução). `OrchestraState.islandLine` ("Orquestra 4/7 · Kiro T3 · Claude T5", com o agente ativo de cada tarefa) e `islandApprovalTitle` ("Plano pronto · 7 tarefas", "T2 precisa de decisão"). Na ilha: plano com Ver e Aprovar (canal `island`, plano como está), tarefa que falhou com Ver, Pular e Outro agente, progresso e resultado; clicar abre a janela na orquestra (`MainWindowRoute.orchestra`). Notificação do sistema para pedidos e para o fim.

### Portão de testes, PR e resumo (Fase 4.2, passo 14)

- Portão de testes (`Orchestra/Gate/`). Depois das tarefas mescladas e antes de cada revisão final, `Orchestra` roda os testes no worktree de integração (`.testsStarted(command, wave)`, `.testOutput` ao vivo, fora do `events.jsonl`, `.testsFinished(TestGateResult)`; saída inteira em `orchestras/<id>/tests/tests-N.log`). `TestCommand.resolve`: o comando digitado para o projeto (`OrchestraConfig.testCommand`, de `AppSettings.testCommands` por pasta ou `--test-command`, roda com `/bin/sh -c`) ou o detectado: `swift test` (Package.swift), script `test` do package.json (npm, yarn ou pnpm pelo lock; sem `node_modules`, `npm install-ci-test`; o placeholder do `npm init` não conta), `pytest` (ou `python3 -m unittest discover` sem pytest no PATH), `cargo test`, `go test ./...`, `make test` (alvo `test:`). `TestGate` usa o `AgentRunner` (PATH do login shell, `CI=1`, 30 min) e depois `reset --hard` e `clean -fd` (ignorados ficam). Sem comando: `.noTests` ("sem testes") e segue; `runTests = false` (`--no-tests`, chave do compositor): `.skipped`.
- Falha. A primeira vira uma onda de correção automática (`CorrectionWave.testTask`, `w<onda>-1` "Make the tests pass" com o comando e o fim da saída) e os testes rodam de novo. Se ainda falham (ou não rodaram), pedido `testsFailed` (`TestsOption`: `proceed`, `wave`, `cancel`); `autoApprove` segue. Ondas de teste não contam no `maxWaves` da revisão final. O resultado vai no prompt da revisão final. Fase `OrchestraState.Phase.testing(wave)`, `testResults`, `testCommand`, `testLines`.
- `integrationReady` ganhou `baseBranch` (branch do projeto no início, base do PR); `OrchestraRecord` grava `baseBranch`, `tests` e `pullRequest`. `TaskProgress.rejectedRounds` e `caughtIssues` contam o que os revisores pegaram.
- `OrchestraSummary.make(state:catalog:profiles:)`. Tarefas mescladas, puladas, ondas, tempo, custo estimado e real, problemas pegos (issues das rodadas reprovadas, no mínimo 1 por reprovação, mais os da revisão final), testes e `PriciestComparison`: cada papel de cada tarefa e cada chamada medida do maestro com os tokens medidos (ou a estimativa do plano quando alguma chamada não foi medida, `usesEstimates`) ao preço do agente mais caro usado (`unitCost`), contra o que custou (real medido, senão a estimativa). `saving` e `isMeaningful` (≥ 0,5%).
- PR (`Orchestra/Publish/`). `GitHubRemote.parse` (https, ssh, scp, git; só github.com). `PullRequestPublisher.check`: `gh` no PATH, `gh auth status --hostname github.com`, remoto no GitHub (`origin` primeiro) → `Readiness`. `open`: `git push <remoto> <branch>:refs/heads/<branch>`, reaproveita PR aberto do branch (`gh pr view --json --jq`), senão `gh pr create --repo --base --head --title --body-file` (base: `baseBranch`, senão o padrão do repositório, senão `main`). `open(orchestraId:store:...)` só para orquestra terminada e grava `pullRequest` no `orchestra.json`. `PullRequestBody`: título (primeira linha, 70) e corpo em português com pedido, plano, tabela de tarefas (feita por, revisada por com modelo, rodadas, veredito), revisões finais, testes e custo (com "só com o mais caro"). Testes com `Tests/Fixtures/fake-gh.sh` e um repositório bare local como push URL: nada sai da máquina.
- `AppSettings.autoOpenPullRequest` (desligado) e `testCommands`. CLI: `orchestrate --no-tests --test-command`, resumo no fim, `orchestras pr <id> [--check] [--print-body]`, testes e PR em `orchestras show`.
- App. `OrchestraSummaryCard` no fim da orquestra (números, barras "Esta orquestra" e "Só com Opus", testes, agentes), "Copiar imagem" (`ImageRenderer` do cartão sem botões, com a marca, PNG no pasteboard) e "Abrir PR" (`OrchestraModel.pullRequests`: conferindo, pronto, o que falta com o comando, enviando, aberto com "Ver PR", erro). Ajustes > Pull request liga o envio sozinho. Compositor (modo orquestra): "Rodar os testes antes da revisão final" e o campo do comando, com o detectado como placeholder; o digitado fica salvo para a pasta. Resultado lista cada rodada de testes; decisão `testsFailed` com o fim da saída no painel de decisões.

### Distribuição e modo demo (Fase 4.2, passo 15)

- Modo demo (`Orchestra/Demo/`, sem UI). `DemoOrchestraScript`: uma orquestra roteirizada de cerca de 40 s (entre 30 e 45, com teste) sobre o `~/Notchestra-demo`: pedido de uma linha, maestro planejando, plano de 4 tarefas independentes (estimativa do `CostEstimator`), aprovação em 8,5 s (`approvalOffset`), Kiro · Sonnet, Codex, Gemini · Pro e Claude · Sonnet tocando juntos, Claude · Sonnet reprovando T1 com uma issue e Kiro corrigindo na rodada 2, merges, testes (`python3 -m unittest`), revisão final aprovada e `finished(.approved)`, com chamadas medidas para o resumo. `beats()` são `OrchestraEvent` com o deslocamento; `frame(at:start:)` aplica os beats até um ponto no `OrchestraState` e no `OrchestraStage` (snapshots e testes); `Moment` (`plan`, `playing`, `caught`, `summary`). Os agentes da demo têm os ids e modelos do `examples/agents.json` e o executável `notchestra-demo-agent`, que não existe: nada pode rodar. `DemoPlayback` é o relógio (`due(at:)`, pausa, `skip(to:)` só para a frente).
- App. `OrchestraModel.playDemo()` toca os beats como a orquestra ao vivo (`isDemo`, sem ler nem gravar disco, um `OrchestraRecord` montado do estado para a lista). Pausar, Retomar e Cancelar agem no relógio; "Aprovar plano" pula para a aprovação e Recusar termina `planCancelled`; Assumir e Abrir PR não aparecem. `leaveDemo()` quando uma orquestra de verdade começa. `AppDelegate.playOrchestraDemo()` troca o catálogo pelo da demo e abre a janela na orquestra; `onDemoEnded` relê o agents.json. Sem notificações do sistema. Entradas: `--demo-orchestra` (Debug e Release, para gravar com o app do DMG; não abre o assistente de primeiro uso) e o menu Debug (barra de menu e menu do app, ⌥⇧⌘D), só no Debug. `MainWindowOpener` guarda a rota pedida antes da primeira cena entregar o `openWindow`.
- Distribuição (`docs/decisoes/0013`, `docs/LANCAMENTO.md`). `scripts/release.sh`: build Release, DMG com `hdiutil` (app, atalho para Aplicativos, fundo `packaging/dmg/background.png` e `@2x` num TIFF, janela e ícones gravados pelo Finder via AppleScript com limite de 60 s), assinatura com `NOTCHESTRA_SIGN_IDENTITY` (hardened runtime, sem `--deep`), notarização e grampo com `NOTCHESTRA_NOTARY_PROFILE`, e `dist/notchestra.rb` com versão, sha256 e `NOTCHESTRA_RELEASE_URL`. Sem as variáveis, DMG sem assinatura e a lista do que falta. O fundo é o `DMGBackgroundView` do app (`--render-dmg-background <pasta>`, Debug). Cask em `packaging/homebrew/notchestra.rb` (`release_url` como variável). `scripts/check-release.sh` confere script, cask e fundo sem gerar nada. Sparkle adiado (ADR 0013).

## Armazenamento das execuções

`~/Library/Application Support/Notchestra/runs/<runId>/`
```
run.json                  config, horários, resultado e detail
events.jsonl              todos os eventos, um por linha
round-01/
  executor-prompt.md
  executor-output.txt     texto extraído conforme OutputSpec
  reviewer-prompt.md
  reviewer-output.txt
  reviewer-raw-output.txt só quando o OutputSpec é json (stdout original)
  executor-raw-output.txt idem, para o executor
  reviewer-retry-prompt.md e reviewer-retry-output.txt se houve nova tentativa
  verdict.json
round-02/ ...
```

`runId` no formato `20261007-194500-ab12` para ordenar por data.

## CLI

```bash
notchestra agents list --agents examples/agents.json
notchestra run --config examples/review-loop.json --agents examples/agents.json
notchestra run --executor kiro --reviewer claude --task "..." --dir . --max-rounds 3
notchestra review --reviewer gemini --task "..." --dir . [--since <commit>]
notchestra agents check [ids]
notchestra agents detect
notchestra runs list
notchestra runs show <runId>
notchestra usage [ids]
notchestra orchestras list
notchestra orchestras show <orchestraId>
notchestra orchestras pr <orchestraId> [--check] [--print-body]
notchestra orchestrate --task "..." --dir . [--auto-approve] [--parallel N] [--max-rounds N] [--maestro id] [--no-final-review] [--max-waves N] [--no-tests] [--test-command "..."]
```

`orchestras list` mostra resultado, tarefas mescladas, pasta e pedido. `orchestras show <id|prefixo|last>` mostra a partitura com estado, agentes, rodada, último veredito, motivo e as execuções de cada tarefa, os vereditos finais e as decisões (opção, canal, quem). `orchestrate` roda a `Orchestra` e grava em `orchestras/`; no Ctrl-C espera o `orchestra.json` fechar (agentes parados, worktrees removidos) antes de sair. Sem `--auto-approve`, os pedidos de aprovação são perguntados no terminal (opção numerada, canal `cli`). O status de instalado de cada agente vem do PATH do terminal.

`review` roda o `ReviewOnce` (o "Mandar para revisão" das sessões) e grava em `reviews/`. `agents check` usa o mesmo `AgentCheck` do botão Testar; resposta vazia é falha (`emptyAnswer`, com o que o agente disse no stderr). `usage` lê os limites pelo `UsageReader.standard()`: uma linha por janela (percentual, reset, há quanto tempo e plano) ou o motivo de não ter dado. Acima de 80% aparece `!`.

Saída no terminal mostra rodada, agente ativo, veredito e resultado final. Com `--verbose` mostra a saída dos agentes ao vivo.

## Testes sem gastar tokens

`Tests/Fixtures/` contém agentes falsos em shell
- `fake-executor.sh` cria ou altera um arquivo e imprime um resumo.
- `fake-reviewer.sh` reprova até a rodada definida em `FAKE_APPROVE_AT` e depois aprova, sempre imprimindo um bloco de veredito válido.
- `fake-broken-reviewer.sh` responde sem bloco de veredito.
- `fake-slow.sh` dorme para testar timeout e cancelamento.

Casos mínimos
- aprova na rodada 2
- atinge maxRounds
- veredito inválido
- executor com exit != 0
- timeout
- cancelamento
- parser de veredito (bloco válido, vários blocos, JSON quebrado, sem bloco)
- substituição de `{prompt}` e extração de `textPath`

## App (fase 2 em diante)

Projeto em `App/project.yml` (XcodeGen). O `.xcodeproj` é gerado e não vai para o git. Target macOS 14, sem sandbox, `LSUIElement` (sem ícone no Dock), assinatura ad hoc para builds locais. Depende do produto `NotchestraCore` do pacote da raiz, do DynamicNotchKit 1.1.0 (`docs/decisoes/0002`) e do SwiftTerm 1.20.0 para os terminais interativos (`docs/decisoes/0004`).

Divisão de responsabilidades. Toda decisão testável fica no núcleo, o app só desenha e encaminha ações.

| Núcleo (`NotchestraCore`) | App |
|---|---|
| `RunState`: o que mostrar, a partir dos eventos | `RunViewModel` (`@Observable`): guarda o `RunState`, hover e timer do resultado |
| `IslandMode.resolve`: escondida, compacta, expandida ou resultado | `NotchController`: aplica o modo no DynamicNotchKit, uma animação por vez |
| `RunSession`: roda o fluxo, adiciona o `detail` do `run.json` e garante `runFinished(.cancelled)` depois que o agente parou de verdade | `RunComposerView` e `ComposerModel`: compositor no detalhe da janela principal |
| `ReviewLoopDraft` e `RunComposer`: campos da nova execução e validação | `RunNotifier`: notificação do sistema no fim |
| `AgentCatalog.installDefaultIfNeeded`: primeiro uso | `AppDelegate`: copia `agents.json` do bundle na primeira abertura |
| `AgentDraft` (campos editáveis e validação), `AgentCatalogFile.save` (troca só o agente editado e mantém chaves desconhecidas), `AgentVersion` (`--version`), `AgentCheck` (prompt curto numa pasta git temporária vazia) e `AgentHealth` | `AgentsModel`, `AgentListView` e `AgentDetailView`: página de agentes |
| `HotKey`, `AppSettings` e `MainWindowRoute` | `GlobalHotKey` (registro no Carbon), `ShortcutSettingsModel` e `SettingsView` (Ajustes), `MainWindowOpener` e `DockPolicy` (ícone no Dock só com janela aberta), `opensWindowOnClick` na ilha |

- Barra de menu (`MenuBarExtra`): status da execução, "Abrir Notchestra" (⌘0), "Nova execução…" (⌘N, abre o compositor na janela principal), cancelar, mostrar `agents.json` no Finder, abrir a pasta de execuções.
- Ilha
  - **compacta**. Monograma do agente ativo (primeira letra do nome, `agents.json` ainda não tem ícone) e "rodada 2/5".
  - **expandida** (hover). Agente ativo e papel, rodada, tempo decorrido, última linha de saída, último veredito e botão de cancelar.
  - **resultado**. Ícone com animação curta (verde aprovado, vermelho reprovado ou falha, cinza cancelado) e resumo. Some depois de 5 s. O tempo recomeça quando o ponteiro sai de cima.
  - Erro antes de `runStarted` (repositório sujo etc.) aparece no compositor, não na ilha.
- Macs sem notch. O DynamicNotchKit mostra a ilha flutuando e não tem estado compacto. O app mostra o layout compacto dentro da janela flutuante.
- Clique na ilha (compacta, expandida fora dos botões, resultado) abre a janela na execução. A ilha não fica key, então o clique é pego por uma `NSView` que aceita o primeiro clique.
- Atalho global configurável em Ajustes (padrão ⌥⌘N). Com a janela principal ou os Ajustes abertos o app aparece no Dock; ao fechar volta a ser só barra de menu.
- Uma execução por vez.
- Em Debug: `--demo approve|reject` toca uma execução falsa e `--snapshot <pasta>` renderiza as views da ilha em PNG. O menu tem "Debug" (antes "Demonstração").
- Futuro (Fase 3): janela principal no estilo dos Ajustes do macOS, com sidebar para Agentes, Fluxos e Histórico. Botão de pausar.

## Fluxos futuros

- `plan-execute-review`. Um agente planeja, outro executa, um terceiro revisa.
- `dual-review`. Dois revisores precisam aprovar.
- `parallel-best-of`. Dois executores fazem a mesma tarefa em worktrees separados e o revisor escolhe a melhor.

## Sistema visual (Fase 3.4)

Fonte única é `docs/design/MASTER.md`. No núcleo ficam os números testáveis, sem SwiftUI: `Motion` (springs `entrada`, `resposta`, `troca`, `cascata`, fade de 150 ms com "Reduzir movimento", 30 ms de cascata), `MotionCurve` e `MeterReading` (nível do medidor, segmentos acesos ou parciais, subida em 80 ms e queda em 600 ms). No app, `App/Notchestra/Design/` tem o `Theme` (cores com valor claro e escuro resolvidas pelo color scheme do SwiftUI, tipografia, raios, espaçamento), `Theme+Motion` e os componentes `LED`, `ChannelMeter`, `LimitBar`, `RoundPips`, `RoundTimelinePips`, `StatePill`, `SilkLabel` e `themePanel`.

### Mascote e ilha (Fase 3.4, passo 6)

- Núcleo (`Design/`): `Mascot.name` ("Maestro", nome provisório numa constante só), `MascotPose` (os cinco estados do MASTER: `conducting`, `listening`, `asking`, `bravo`, `offKey`) derivado de `RunState`, de `OrchestraState` e do `IslandMode` (sem execução ou cancelada: `listening`, parado) e `BatonMotion` (uma batida por linha de saída, no máximo uma a cada 0,18 s, sinal alternado de ±12°, volta à pose depois de 1,2 s sem saída, nada com "Reduzir movimento"; só `conducting` segue a saída). `OrchestraStage.lineCount` conta as linhas das tarefas e do maestro para a batuta da orquestra. `IslandMode.resultStays`: resultado sem aprovação ou com falha (e orquestra `failed`/`notApproved`) fica na ilha até o usuário abrir ou fechar.
- App: `MascotView` (Shapes na caixa 64×48 do `Notch.dc.html`, sem imagem) e `MascotLabel` (estados vazios). Ilha nos seis estados do canvas: compacta (mascote + LED do canal, medidor + `R2/3`), expandida, pedindo (contorno âmbar), aprovado (verde), sem aprovação (vermelho, Fechar e Abrir execução) e limites. O contorno (`IslandOutline`) é desenhado na borda da ilha a partir do conteúdo (15 pt de recuo do DynamicNotchKit). Os botões da ilha são os do sistema (`.bordered`), porque o painel nunca fica key e um `ButtonStyle` próprio perde o primeiro clique.
