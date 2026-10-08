# 0006 · Limites de uso: de onde vem a cota de cada agente

Data: 2026-10-08 · Claude Code 2.1.294, agy 1.3.1, kiro-cli 2.28.0, Codex (só os arquivos de sessão, a CLI não está instalada nesta máquina)

## Regra

Só fontes locais e oficiais: arquivos que a própria CLI grava ou comandos que ela responde sem gastar cota. Nunca APIs privadas nem tokens de login (`~/.codex/auth.json`, keychain e afins não são lidos).

## Resultado por agente

| Agente | Fonte | Janelas | Implementado |
|---|---|---|---|
| Claude Code | `rate_limits` do JSON da status line, gravado pelo script do Notchestra em `usage/claude.json` | 5h e 7 dias (e `spend_limit`, se vier) | Sim (`ClaudeUsageSource`) |
| Codex | Último evento `token_count` com `rate_limits` em `~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl` (`$CODEX_HOME`) | `primary` e `secondary` com `window_minutes` | Sim (`CodexUsageSource`) |
| Gemini (agy) | `agy -p /usage --output-format json` | Por grupo de modelos, semanal | Sim (`AgyUsageSource`) |
| Kiro | `kiro-cli chat --no-interactive /usage` (texto) | Créditos do mês | Sim (`KiroUsageSource`) |

## O que foi tentado

**Claude.** O JSON da status line traz `rate_limits.five_hour` e `seven_day` (`used_percentage`, `resets_at` em epoch) só para Pro e Max, e só depois da primeira resposta da sessão. Não há comando nem arquivo que guarde isso. Por isso existe o script (ver `ARQUITETURA.md`, Limites de uso). Sem a status line ligada, a fonte responde "não ativado", mesmo que exista um `claude.json` antigo.

**Codex.** A CLI grava eventos `token_count` com `rate_limits` nos arquivos de sessão depois de cada resposta. Nos arquivos desta máquina (plano free) aparece só `primary` de 43.200 min (30 dias). Planos pagos trazem 5h em `primary` e semana em `secondary`. Versões antigas usam `resets_in_seconds`, contado a partir do `timestamp` do evento. Há eventos com `limit_id: "premium"` e janelas nulas, que são ignorados. São lidos os 10 arquivos mais novos pelo nome, e vence o evento mais recente, porque uma sessão aberta antes pode continuar escrevendo. O dado só existe depois de usar o Codex, então pode estar velho; a UI mostra "atualizado há X". Não conferido: o formato com a CLI atual instalada, porque o `codex` não está no PATH desta máquina. A fonte só lê arquivos, então funciona mesmo assim.

**Gemini (agy).** O print mode responde `/usage` sem abrir turno do modelo (`num_turns: 0`, `total_tokens: 0`, `conversation_id` vazio, cerca de 8 s). `command.data.groups[].buckets[]` tem `remaining_fraction`, `window` e `reset_time` (ISO 8601). O percentual usado é `(1 − remaining_fraction) × 100`. Hoje são dois grupos semanais, "Gemini Models" e "Claude and GPT models".

**Kiro.** `kiro-cli chat --no-interactive /usage` responde o comando sem chamar o modelo (cerca de 7 s, sem texto de resposta):
```
Estimated Usage | resets on 2026-11-01 | KIRO POWER
Credits (1100.27 of 10000 covered in plan), 11.0%
```
Não existe saída em JSON (`--format json` só vale para listas, `--output-format stream-json` é para turnos). O parser lê o percentual (ou calcula pelos créditos), a data do reset (meia-noite, hora local) e o plano. Se o texto mudar, a fonte responde "saída não reconhecida" em vez de inventar números. Não verificado: se o `/usage` gasta crédito. Entre duas leituras os créditos subiram 1,7, mas esta sessão também rodava no Kiro, então a diferença não prova nada. Por segurança, o app lê no máximo a cada 10 minutos.

## Frequência

Arquivos (Claude, Codex) são lidos a cada minuto, comandos (agy, Kiro) a cada 10 minutos ou quando a seção Limites é aberta (`UsageReader.refreshInterval`). Se uma leitura falhar, o último dado continua aparecendo, em cinza depois de 30 minutos (`UsageBoard`).

## Outros agentes

Agentes que não são de nenhum desses fornecedores aparecem como "sem fonte de limites". Um campo de config para o comando de uso fica para depois, se alguém pedir.
