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
