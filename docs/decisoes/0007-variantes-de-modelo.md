# 0007 · Variantes de modelo no agents.json

Data: 2026-10-08 · claude 2.1.295, kiro-cli 2.28.0, agy 1.3.1

## Contexto

A orquestra (Fase 4) escolhe agente e modelo por tarefa. O núcleo só conhece agentes do agents.json, então cada modelo precisa ser uma entrada.

## O que foi conferido

- `claude --help`: `--model <model>` aceita alias (`opus`, `sonnet`, `haiku`) ou nome completo.
- `kiro-cli chat --help`: `--model <MODEL>` por chamada. `kiro-cli chat --list-models` lista os nomes (`auto` é o padrão, `claude-opus-5`, `claude-sonnet-5`, `claude-haiku-4.5`, `gpt-5.6-*` etc.).
- `agy --help`: `--model` por sessão. `agy models` lista os nomes (`gemini-3.1-pro-high`, `gemini-3.8-flash-medium` etc.).
- Uma chamada real curta de cada um com `--model` respondeu `ok` (kiro com `claude-haiku-4.5`, claude com `haiku`, agy com `gemini-3.8-flash-medium`).

## Decisão

- Uma entrada por modelo, com o mesmo executável e `--model` nos argumentos (também em `interactiveArguments`). As entradas antigas (`kiro`, `claude`, `codex`, `gemini`) continuam iguais, porque execuções passadas e modelos salvos se referem a elas pelo id.
- Novas entradas: `claude-opus`, `claude-sonnet`, `claude-haiku`, `kiro-opus`, `kiro-sonnet`, `kiro-haiku`, `gemini-pro`, `gemini-flash`. Codex não ganhou variantes (a CLI não está instalada nesta máquina para conferir).
- Dois campos opcionais no agents.json: `model` (o que a tela mostra) e `family` (`anthropic`, `google`, `openai`, `kiro`). O roteador usa `family` para pôr um revisor de outra família. Sem o campo, `AgentFamily.of` deduz pelo executável. Kiro no modo `auto` fica com a família `kiro`, porque o modelo muda por tarefa.
- As variantes do Claude mantêm o `--allowedTools` só de leitura do `claude`. Servem para maestro e revisor, não para executor.
- Variantes da mesma CLI dividem a cota. O app lê os limites uma vez por CLI e aplica o resultado em todas (`UsageSources.groups`), e a sidebar mostra uma linha por CLI.

## Consequências

- Os nomes de modelo do Kiro e do agy mudam com o tempo. Ficam no JSON, então trocar não exige código.
- Quem já tem `~/Library/Application Support/Notchestra/agents.json` não recebe as entradas novas (o app nunca sobrescreve o arquivo do usuário). É preciso copiar de `examples/agents.json`.
