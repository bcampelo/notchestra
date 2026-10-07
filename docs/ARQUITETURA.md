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
    let output: OutputSpec      // .text ou .json(textPath:)
    let timeoutSeconds: Int
    let environment: [String: String]?
}
```

Nenhum agente tem código próprio. Se um fornecedor mudar a CLI, muda só o JSON.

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
}
```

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
    rodar revisor e extrair veredito
    se o veredito não vier no formato → repetir o revisor 1 vez lembrando o formato
    se ainda falhar → fim .invalidVerdict
    se aprovado → fim .approved
    feedback = veredito
fim .maxRoundsReached
```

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
Approve only if every acceptance criterion is met.
```

## Eventos

```swift
enum RunEvent: Sendable {
    case runStarted(runId: String, workflow: String)
    case roundStarted(round: Int, maxRounds: Int)
    case agentStarted(agentId: String, role: AgentRole)   // .executor, .reviewer
    case agentOutput(agentId: String, line: String)
    case agentFinished(agentId: String, exitCode: Int32, duration: Duration)
    case verdict(round: Int, Verdict)
    case runFinished(RunOutcome)   // .approved, .maxRoundsReached, .executorFailed, .invalidVerdict, .cancelled
}
```

A UI do notch só precisa desses eventos. Não acoplar a UI ao ReviewLoop.

## Armazenamento das execuções

`~/Library/Application Support/Notchestra/runs/<runId>/`
```
run.json                  config, horários, resultado
events.jsonl              todos os eventos, um por linha
round-01/
  executor-prompt.md
  executor-output.txt
  reviewer-prompt.md
  reviewer-output.txt
  verdict.json
round-02/ ...
```

`runId` no formato `20261007-194500-ab12` para ordenar por data.

## CLI

```bash
notchestra agents list --agents examples/agents.json
notchestra run --config examples/review-loop.json --agents examples/agents.json
notchestra run --executor kiro --reviewer claude --task "..." --dir . --max-rounds 3
notchestra runs list
notchestra runs show <runId>
```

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

- `NSStatusItem` na barra de menu para iniciar e ver execuções.
- Ilha no notch com DynamicNotchKit
  - **compacta**. Ícone do agente ativo e "rodada 2/5".
  - **expandida** (hover). Agente ativo, última linha de saída, último veredito e botões de pausar e cancelar.
  - **resultado**. Animação curta de aprovado ou reprovado, com notificação do sistema.
- Janela principal no estilo dos Ajustes do macOS, com sidebar para Agentes, Fluxos e Histórico.
- Um `@Observable RunViewModel` consome `RunEvent` e alimenta todas as telas.
- Macs sem notch mostram a ilha flutuando no topo da tela.

## Fluxos futuros

- `plan-execute-review`. Um agente planeja, outro executa, um terceiro revisa.
- `dual-review`. Dois revisores precisam aprovar.
- `parallel-best-of`. Dois executores fazem a mesma tarefa em worktrees separados e o revisor escolhe a melhor.
