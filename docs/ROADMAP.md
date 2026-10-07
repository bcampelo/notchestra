# Roadmap

Cada fase só começa quando a anterior cumpre o critério de pronto.

## Fase 0 · Setup
- `git init` e primeiro commit com a estrutura atual
- `Package.swift` com os targets `NotchestraCore`, `NotchestraCLI` (executável `notchestra`) e `NotchestraCoreTests`
- `swift build` e `swift test` rodando, mesmo que com um teste trivial

**Pronto quando** o pacote compila e o teste trivial passa.

## Fase 1 · Núcleo e CLI
- `AgentDefinition`, carregamento e validação do JSON
- `AgentRunner` com PATH do login shell, timeout, cancelamento e leitura assíncrona
- `Verdict` e parser do bloco de veredito
- `ReviewLoop` completo, com checkpoints git
- `RunEvent` e `RunStore`
- CLI com `agents list`, `run`, `runs list` e `runs show`
- Agentes falsos e todos os casos de teste da arquitetura

**Pronto quando** todos os testes passam e uma execução real `kiro → claude` funciona numa pasta de teste.

## Fase 2 · App mínimo com notch
- `App/project.yml` (XcodeGen) com dependência local do pacote
- App de barra de menu sem ícone no Dock
- Ilha no notch com estados compacto, expandido e resultado
- Formulário simples para iniciar um review-loop (pasta, tarefa, executor, revisor)
- Notificação do sistema ao terminar

**Pronto quando** o Breno consegue disparar e acompanhar um fluxo real só pelo app.

## Fase 3 · Gerenciamento
- Janela principal com sidebar (Agentes, Fluxos, Histórico)
- Editor de agentes com botão "testar agente"
- Histórico com detalhes de cada rodada e diff
- Atalho global para abrir o painel

## Fase 3.5 · Controle remoto
Detalhes em `docs/ideias/controle-remoto.md`.
- `ApprovalCenter` e pontos de decisão no fluxo (limite de rodadas, reprovações seguidas, resultado final)
- Bot do Discord com botões de aprovar e negar
- Interceptar permissões de ferramenta dos agentes via hooks
- App iOS fica para depois do lançamento

## Fase 4 · Mais fluxos
- `plan-execute-review`, `dual-review`, `parallel-best-of`
- Templates de prompt editáveis
- Fila de tarefas

## Fase 5 · Lançamento open source
- README em inglês com GIF, screenshots e guia de instalação
- Release com app assinado e notarizado
- Homebrew cask
- Página simples com lista de espera
