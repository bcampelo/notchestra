# 0009 · Saída ao vivo com `stream-json` (Claude e agy)

Data: 2026-10-09 · claude 2.1.295 · agy 1.3.2

## Contexto

Com `--output-format json`, `claude -p` e `agy -p` só imprimem no fim. O terminal e o palco ficavam vazios enquanto eles trabalhavam (docs/ORQUESTRA.md, "Saída ao vivo").

## O que foi conferido

- `claude --help`: `--output-format stream-json`; no `-p` exige `--verbose`. Chamada real curta (pasta git temporária, `cat a.txt`): eventos `system` (init e hooks), `assistant` com blocos `thinking`, `text` e `tool_use` (`name`, `input.command`), `user` com `tool_result` (`is_error`), `rate_limit_event` e `result` no fim, com `result`, `is_error` e `permission_denials` como no `json`.
- `agy --help`: aceita `stream-json` (texto, json, stream-json). Chamada real curta: formato próprio, com a chave `event` em vez de `type`. `step_update` com `step_type` `agent_response` (a resposta chega em pedaços, `text_delta`) e `tool` (`tool_name`, `tool_info.parameters.CommandLine`; estado `ACTIVE`, `DONE` ou `ERROR` com `tool_info.error.message`), e `{"event": "result", "result": {"status", "response", "denied_actions"}}`. Uma segunda chamada sem `--dangerously-skip-permissions` confirmou que a recusa aparece como passo `ERROR` e em `result.denied_actions`.

## Decisão

- `OutputSpec.streamJSON(textPath:errorPath:permissionDenialsPath:)` (`"format": "stream-json"`). Os caminhos valem para o último evento `result` (`type` ou `event` igual a `result`).
- `StreamJSONParser` reconhece os dois formatos pelas chaves, sem olhar o id nem o executável do agente. Linha que não é JSON vira texto.
- Claude: `-p {prompt} --output-format stream-json --verbose`, mantendo `--allowedTools` e `--disallowedTools` do ADR 0008. Caminhos `result`, `is_error`, `permission_denials`.
- agy passa para `stream-json` também. Caminhos `result.response` e `result.denied_actions`. Continua com `--dangerously-skip-permissions` (ADR 0005).
- Sem evento `result` (agente morto, formato novo), o texto é o que o agente mostrou como texto ao longo do stream, para o parser do veredito ainda ter o que ler.

## Para o Breno

O agents.json em Application Support não foi alterado. Para ver a saída ao vivo, copie de `examples/agents.json` as entradas `claude*` e `gemini*` (argumentos e `output`).
