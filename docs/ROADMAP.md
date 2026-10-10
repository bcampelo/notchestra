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

## Fase 3 · Janela principal e visibilidade
Foco do Breno: enxergar tudo o que os agentes fazem e escrever prompts com conforto. Detalhes em `docs/prompts/05-kiro-fase-3.md`.
- Janela principal em três colunas (sidebar, lista, detalhe), com ícone no Dock enquanto aberta
- Terminal ao vivo por agente, com abas, busca e rolagem automática
- Linha do tempo das rodadas, veredito com issues e arquivos alterados com diff
- Compositor de execução (editor grande de prompt, critérios, projetos recentes, modelos salvos, ⌘↩ para rodar)
- Histórico completo lido do disco, com a mesma tela de detalhe
- Página de agentes com status (instalado, logado), teste rápido e edição
- Avisos de `permission_denials`, execução sem mudanças e pasta errada
- Clique na ilha abre a janela na execução atual. Atalho global para abrir

## Fase 3.2 · Terminais interativos
- Abas de terminal de verdade dentro da janela (SwiftTerm), rodando `claude`, `kiro-cli chat` e `agy` no modo interativo
- Uma aba por sessão, com a cor do canal do agente
- Botão "mandar para revisão" que pega o diff da pasta e roda o revisor
- Feedback reprovado pode ser colado na aba do executor

## Fase 3.3 · Limites de uso
- Claude pela status line oficial (`rate_limits.five_hour` e `seven_day`), salva em arquivo pelo Notchestra
- Codex pelos logs de sessão, se confirmado. Kiro e Gemini depois de investigar
- Limites na sidebar, na ilha parada e no compositor, com aviso antes de iniciar

## Fase 3.4 · Identidade visual
- Aplicar `docs/design/MASTER.md` em todas as telas, comparando com `docs/design/canvas/`
- Mascote animado na ilha, na sidebar e nos estados vazios
- Cor de canal configurável por agente

## Fase 4.1 · Eficiência, custo e tela simples
- Roteador escolhe o modelo que faz bem a tarefa pelo menor custo (perfil de modelo, nível por tipo, histórico de aprovação)
- Custo estimado no plano e custo real no fim
- Aprovação enxuta, partitura como workflow e terminal separado por agente
- Especificação em `docs/prompts/10-kiro-fase-4-1-eficiencia.md`

## Fase 4.2 · Palco de orquestra e pronto para o público
- Palco desenhado com cada agente como um músico no seu lugar
- Primeiro uso sem configurar nada (detecta CLIs e monta a configuração)
- Portão de testes, PR com `gh` e resumo com o ganho
- DMG, notarização, Homebrew e modo demo para o vídeo
- Especificação em `docs/prompts/11-kiro-fase-4-2-publico.md`

## Fase 3.5 · Controle remoto
Detalhes em `docs/ideias/controle-remoto.md`.
- `ApprovalCenter` e pontos de decisão no fluxo (limite de rodadas, reprovações seguidas, resultado final)
- Bot do Discord com botões de aprovar e negar
- Interceptar permissões de ferramenta dos agentes via hooks
- App iOS fica para depois do lançamento

## Fase 4 · Orquestra
Detalhes em `docs/ORQUESTRA.md`.
- Maestro planeja o pedido em tarefas, roteador escolhe agente e modelo por tarefa
- Aprovação do plano na janela e na ilha, pronta para Discord e celular
- Execução em paralelo com git worktrees, review-loop por tarefa e merge na integração
- Revisão final do maestro e ondas de correção
- Tela da partitura

## Fase 5 · Lançamento open source
- README em inglês com GIF, screenshots e guia de instalação
- Release com app assinado e notarizado
- Homebrew cask
- Página simples com lista de espera
