# Prompt 01 · Kiro · Fase 0 e Fase 1

Como usar
1. Abra o terminal em `~/Projetos/Notchestra`.
2. Rode `kiro-cli chat` e escolha o Opus 5.5 com `/model`.
3. Cole o texto abaixo.

Se o contexto ficar grande no meio da Fase 1, encerre a sessão (o Kiro atualiza o PROGRESSO.md) e abra outra com o prompt 02.

---

```
Você vai construir a base do Notchestra, um app nativo para macOS que coordena agentes de IA de linha de comando.

Antes de escrever qualquer código, leia nesta ordem
1. AGENTS.md
2. .kiro/steering/product.md, tech.md e structure.md
3. docs/ARQUITETURA.md
4. docs/ROADMAP.md
5. docs/PROGRESSO.md

Sua missão nesta sessão é concluir a Fase 0 e avançar o máximo possível na Fase 1 do roadmap. Não toque na Fase 2 (app e notch).

Ordem de trabalho
1. Fase 0 completa. git init, Package.swift com NotchestraCore, NotchestraCLI (executável notchestra) e NotchestraCoreTests. Commit.
2. Agentes falsos em Tests/Fixtures conforme a arquitetura. Commit.
3. Verdict e parser do bloco de veredito, com testes. Commit.
4. AgentDefinition, carregamento do JSON e AgentRunner, com testes usando os agentes falsos. Commit.
5. RunEvent, RunStore e ReviewLoop, com todos os casos de teste da arquitetura. Commit.
6. CLI com agents list, run, runs list e runs show. Commit.

Regras
- Rode swift build e swift test depois de cada passo. Só avance com tudo verde.
- Testes automatizados nunca chamam kiro-cli, claude ou codex de verdade.
- Siga exatamente os tipos, eventos e formato de veredito de docs/ARQUITETURA.md. Se achar que algo deve mudar, explique o motivo, atualize o documento e só então mude o código.
- Atenção especial aos cuidados com Process listados na arquitetura (PATH do login shell, stdin nulo, timeout, cancelamento).
- Não adicione dependências além do swift-argument-parser.

Ao final
- Adicione uma entrada em docs/PROGRESSO.md com o que foi feito, o que ficou pendente e o próximo passo.
- Me mostre um resumo curto e o comando exato para eu testar um review-loop real entre kiro e claude numa pasta de teste.
```
