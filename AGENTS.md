# Regras para agentes de código

Este arquivo vale para qualquer agente que trabalhe neste repositório (Kiro, Claude Code, Codex).

## Antes de começar

1. Leia `.kiro/steering/` (produto, stack e estrutura).
2. Leia `docs/ARQUITETURA.md` e `docs/ROADMAP.md`.
3. Leia o fim de `docs/PROGRESSO.md` para saber onde a última sessão parou.

## Como trabalhar

- Trabalhe só na fase atual do roadmap. Não adiante fases.
- Faça passos pequenos. Depois de cada passo rode `swift build` e `scripts/test.sh` (wrapper de `swift test`, ver `docs/decisoes/0003`).
- Não declare uma tarefa pronta com build quebrado ou teste falhando.
- Para testar fluxos, use os agentes falsos de `Tests/Fixtures/`. Não chame CLIs reais de IA em testes automatizados.
- Não adicione dependência sem registrar o motivo em `docs/decisoes/`.
- Não refatore código fora do escopo da tarefa.
- Se uma decisão de arquitetura mudar, atualize `docs/ARQUITETURA.md` no mesmo commit.

## Git

- Commits pequenos, em inglês, no formato Conventional Commits.
- Sem trailers de co-autoria ou de sessão nas mensagens de commit.
- Nunca faça push sem o Breno pedir.

## Ao terminar uma sessão

Adicione uma entrada no fim de `docs/PROGRESSO.md` com
- o que foi feito
- o que ficou pendente
- decisões tomadas
- próximo passo sugerido

Isso permite que outro agente continue o trabalho sem reler o código inteiro.
