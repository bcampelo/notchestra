# Agentes conhecidos

O assistente de primeiro uso (Ajustes > "Configurar agentes de novo") procura estes CLIs no PATH do shell de login. Para cada um lê a versão, confere o login e lista os modelos sem gastar turno de modelo (`KnownCLI` no núcleo, `notchestra agents detect` no terminal).

Só entram no agents.json os CLIs com argumentos conferidos por `--help` nesta máquina. As entradas vêm de `examples/agents.json`, sem as variantes de modelo que o CLI não lista.

## Conferidos (2026-10-10)

| CLI | Versão conferida | Login | Modelos |
|---|---|---|---|
| `kiro-cli` | 2.29.0 | `kiro-cli whoami` (código 0) | `kiro-cli chat --list-models --format json` (`models[].model_id`) |
| `claude` | 2.1.295 | `claude auth status --json` (`loggedIn`; mostra `authMethod` e `subscriptionType`, nunca o e-mail) | sem comando; `--model` aceita `opus`, `sonnet`, `haiku` |
| `codex` | 0.162.0 | `codex login status` (código 0) | sem comando |
| `agy` | 1.3.3 | `agy models` respondeu com modelos (sem resposta não dá para saber se é login ou rede) | `agy models` (primeira coluna) |

Argumentos de execução: ver a tabela de `.kiro/steering/tech.md` e `examples/agents.json`.

## Não conferidos

Não estão instalados nesta máquina. O assistente mostra quando encontra, com a versão, mas não coloca no agents.json. Os argumentos abaixo vêm da documentação de cada projeto e precisam ser conferidos com `--help` antes de virar entrada em `examples/agents.json` e `verified: true` em `KnownCLI`.

| CLI | Executável | Execução esperada (não conferido) | Login esperado (não conferido) |
|---|---|---|---|
| Cursor CLI | `cursor-agent` (novo nome `agent`) | `cursor-agent -p --output-format text --force "{prompt}"`; revisor com `--mode ask` | `cursor-agent status`, `cursor-agent login` |
| Aider | `aider` | `aider --message "{prompt}" --yes-always --no-pretty --no-stream` | chaves de API no ambiente, sem comando de login |
| OpenCode | `opencode` | `opencode run "{prompt}"` | `opencode auth list`, `opencode auth login` |
| Amp | `amp` | `amp -x "{prompt}" --dangerously-allow-all` | `amp login` |
