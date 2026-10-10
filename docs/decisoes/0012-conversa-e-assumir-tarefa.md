# 0012 · Conversa com o maestro e assumir uma tarefa

Data: 2026-10-10 · claude 2.1.295 · kiro-cli 2.29.0 · agy 1.3.3 · codex (só `--help`)

## O que cada CLI permite (conferido com `--help`)

| CLI | Instrução de sistema | Primeira mensagem | Continuar a conversa de uma execução headless |
|---|---|---|---|
| Claude | `--append-system-prompt <texto>` e `--add-dir <pasta>` | posicional (`claude "<texto>"`) | `--resume <session_id>`; o `session_id` vem em todo evento do stream-json |
| Kiro | não tem | posicional (`kiro-cli chat [INPUT]`) | `--resume` retoma a conversa mais recente da pasta. `kiro-cli chat --list-sessions -f json` mostrou que as execuções `--no-interactive` ficam salvas por pasta, então no worktree da tarefa a mais recente é a do executor. `--resume-id` existe, mas a saída em texto não imprime o id |
| agy | não tem; `--add-dir` existe | `-i <texto>` (`--prompt-interactive`) | `--conversation <id>`; o `conversation_id` vem nos eventos do stream-json |
| Codex | não tem | posicional (`codex [PROMPT]`) | `codex resume` existe, mas não conferi se pega as sessões do `codex exec`. Fica como sessão nova |
| Outro | — | digitada no terminal (colagem e Enter, 1,5 s depois de abrir) | não |

Fica no núcleo em `AgentConversation`, pelo nome do executável, como `UsageSources`.

## Decisões

- Conversa. Claude recebe as instruções por `--append-system-prompt`, a pasta do maestro por `--add-dir` e o pedido (se houver) como primeira mensagem. Os outros recebem as instruções como primeira mensagem. O maestro grava o plano em `orchestras/<id>/maestro/score.json` (JSON puro; o bloco `NOTCHESTRA_SCORE` e cerca ```json também valem). As instruções ficam em `maestro/conversation-instructions.md`.
- O app relê o arquivo a cada 0,5 s (`ScoreFileWatcher`, por SHA-256), valida com o `ScoreParser` e roteia. Aprovar encerra a sessão do maestro e começa a orquestra com o mesmo id, com `OrchestraConfig.plan`: sem chamada de planejamento, com a aprovação registrada no canal `window`.
- `ReadOnlyGuard` (o `WorkspaceGuard` público) grava o projeto ao abrir a conversa e desfaz o que mudou a cada plano gravado, ao fechar a sessão e ao aprovar. Não é contínuo: uma edição do usuário no projeto durante a conversa também seria desfeita nesses momentos.
- Assumir. Tarefa rodando (trabalho próprio, não resolução de conflito) para o agente (`RunSession.cancel`); tarefa que falhou e espera decisão responde o pedido com a opção nova `takeOver`. O worktree fica, a tarefa vira `takenOver` e não ocupa vaga de agente. A sessão abre com o executor da tarefa.
- Saídas (`TaskHandBack`). Revisão: commit do worktree e um review-loop com `reviewFirst` (rodada 1 só o revisor) e `baseCommit` no ponto em que o branch da tarefa saiu da integração, para revisar a tarefa inteira. Pronta: commit e merge como aprovada. Descartar: `reset --hard` e `clean` no worktree (pastas de ferramenta ficam) e um review-loop novo no mesmo worktree, começando pelo executor.
- A CLI `orchestrate` esconde a opção `takeOver` (não tem sessão interativa).
