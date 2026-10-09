# 0008 · Revisor Claude pode rodar comandos

**Data**. 2026-10-08

## Contexto

O Claude revisor rodava com `--allowedTools "Read,Grep,Glob,Bash(git diff:*),Bash(git log:*),Bash(swift build:*),…"`. Qualquer comando fora da lista (`python3 hello.py`, `node a.js`, um `git diff …; python3 -c …` composto) era recusado no modo `-p`. Os vereditos da orquestra `20261008-221003-7fe3` dizem "rodar o script foi bloqueado pelas permissões" e aprovam lendo o código.

A lista existia para o revisor não mexer no projeto. Desde a 3.3 o `WorkspaceGuard` faz isso para qualquer revisor e para o maestro: guarda o estado antes, desfaz o que o revisor criou, alterou, commitou ou trocou, e falha a revisão com a lista.

## Decisão

As entradas Claude de `examples/agents.json` (`claude`, `claude-opus`, `claude-sonnet`, `claude-haiku`) passam a usar

```
--allowedTools "Read,Grep,Glob,Bash" --disallowedTools "Edit,Write,NotebookEdit"
```

Bash sem filtro de comando, para rodar o código e os testes. As ferramentas de edição ficam fora, para o revisor não "corrigir" o que deveria só apontar.

## Consequências

- O revisor pode escrever arquivos pelo Bash (`echo > x`, testes que geram saída). O `WorkspaceGuard` desfaz e a revisão falha com "O revisor alterou arquivos". Pastas de ferramentas (`ignoredPaths`) e o `PYTHONDONTWRITEBYTECODE=1` evitam os falsos alarmes mais comuns.
- O Bash não fica restrito à pasta do projeto. O revisor roda com as permissões do usuário, como o executor. O Notchestra não é sandbox; quem quer isolamento usa o Codex com `--sandbox read-only`.
- Conferido com `claude --help` (2.x): `--disallowedTools` existe. Numa chamada real no notchestra-teste o Claude rodou `python3 hello.py` e não teve o Write disponível.
- Um agents.json já copiado não muda sozinho. O do Breno teve só os argumentos do `claude` trocados nesta sessão, com backup em `Notchestra/backups/agents.json.before-0008-*`.
- Revisão real (`notchestra review --reviewer claude` no notchestra-teste, `20261008-225246-b86e` e `20261008-225442-1502`): aprovou citando a saída de `python3 hello.py`, `permission_denials` vazio, `git status` igual ao de antes.
