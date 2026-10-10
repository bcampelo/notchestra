# 0011 · Custo estimado e real

Data: 2026-10-10 · claude 2.1.295 · agy 1.3.2

## O que foi conferido

Chamada real curta de cada CLI ("Reply with the single word hi"), numa pasta temporária.

- `claude -p ... --output-format stream-json --verbose`. O evento `result` traz `total_cost_usd` e `usage` com `input_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens` e `output_tokens`, contados separados (2 + 32.799 + 8.503 de entrada numa resposta de uma palavra).
- `agy -p ... --output-format stream-json`. `{"event": "result", "result": {..., "usage": {"input_tokens", "output_tokens", "thinking_tokens", "cache_read_tokens", "total_tokens"}}}`. Sem preço. `total_tokens` é entrada mais saída, então o cache lido já está dentro de `input_tokens` e o raciocínio dentro de `output_tokens`.
- `kiro-cli chat --no-interactive` e `codex exec` imprimem texto. Não há gasto por chamada na saída.

## Decisão

- `TokenUsage` lê o último `result` (stream-json) ou o objeto (json), pelas chaves, sem olhar o fornecedor. Claude: entrada = as três somadas, cache = `cache_read_input_tokens`. agy: entrada = `input_tokens`, cache = `cache_read_tokens`.
- Cada chamada vira um `AgentCall` (evento `agentUsage`, `run.json` em `calls`). Custo: o `total_cost_usd` quando vem; senão os tokens vezes o perfil do `models.json`; senão nada. Kiro e Codex ficam "não medido", sem número.
- Token de cache custa 10% da entrada (`TokenUsage.cachedInputPriceShare`). Estimativas e histórico usam "entrada efetiva" (sem cache mais 10% do cache), que multiplica o preço do perfil direto.
- Estimativa por tarefa (`ScoreTask.estimate`): tokens por papel, tipo e complexidade (`TokenEstimate.standard`), trocados pela média real do agente naquele balde (`RoutingHistory.tokens`) ou, sem ela, pela média dos outros agentes. Só entram execuções terminadas, não canceladas, com todas as chamadas do papel medidas.
- O roteador compara o custo estimado da tarefa no lugar da mistura fixa 80/20 do passo 8. Como agentes leem muito mais do que escrevem, o preço de entrada pesa mais: refatoração difícil passou de Kiro · Opus para Gemini · Pro (os dois nível 3).
- Resumo (`CostSummary`) por agente e por tarefa, estimado e real, com as chamadas do maestro. Fica em `orchestra.json` (`costs`, `maestroCalls`, `tasks.*.calls`).

## Limites

- Os padrões de tokens são chutes razoáveis até haver histórico. Preços e créditos continuam estimativa (ADR 0010).
- Uma tarefa trocada de agente depois de falhar mantém a estimativa do plano aprovado.
