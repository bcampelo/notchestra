# Controle remoto e aprovações

Status. Ideia aprovada pelo Breno, para depois da Fase 3. Não implementar antes.

## Objetivo

Quando um agente ou o próprio Notchestra precisar de uma decisão humana, o Breno recebe o pedido no celular e responde de lá. Exemplos
- o agente quer rodar um comando que não está liberado
- o loop atingiu o limite de rodadas e precisa decidir se continua
- o revisor reprovou várias vezes seguidas
- a execução terminou e o resultado precisa de um ok

## Dois tipos de aprovação

**1. Pontos de decisão do Notchestra.** O próprio fluxo pausa e pergunta. Não depende de fornecedor e é o mais fácil de fazer. Começar por aqui.

**2. Permissão de ferramenta dentro do agente.** Em modo headless os agentes não conseguem perguntar nada. O Kiro, por exemplo, trata toda pergunta como negação. Para interceptar isso, cada CLI tem um mecanismo próprio
- Claude Code tem `--permission-prompt-tool`, que delega a decisão a uma ferramenta MCP, e hooks `PreToolUse`
- Kiro tem hooks de ferramenta e regras em `permissions.yaml`
- Antigravity e Codex precisam ser verificados

A ideia é que esses hooks chamem o Notchestra por um socket local e esperem a resposta. Confirmar a viabilidade em cada CLI antes de implementar.

## Arquitetura

```
Agente (hook) ──► Notchestra ApprovalCenter ──► canais
                         ▲                      ├─ notch (Mac)
                         │                      ├─ Discord (bot com botões)
                         └──── primeira resposta ┴─ app iOS (futuro)
```

- `ApprovalCenter` no núcleo recebe `ApprovalRequest` e espera a primeira resposta de qualquer canal.
- Novo evento `RunEvent.approvalRequested` e `RunEvent.approvalResolved`.
- Protocolo `ApprovalChannel` para cada canal. Notch, Discord e celular são implementações diferentes.

## Canais

**Discord primeiro.** O bot roda no próprio Mac e se conecta ao Discord por conexão de saída. Não precisa de servidor nem abrir porta no roteador. Mensagem com botões Aprovar e Negar, já funciona no celular. O Breno já tem experiência com bots (campelodev-discord).

**App iOS depois.** Exige conta Apple Developer para push e um servidor intermediário, porque o celular não alcança o Mac diretamente. Só vale com o produto maduro. Uma alternativa barata no meio do caminho é ntfy ou Telegram.

## Segurança

Aprovar pelo celular equivale a executar comandos no Mac à distância.
- Aceitar respostas só do ID de usuário do Breno no Discord, em DM ou servidor privado.
- Timeout com negação automática.
- A mensagem mostra o comando exato, a pasta e o agente.
- Comandos perigosos (rm, push, deploy) nunca são liberados com "sempre permitir".
- Tudo registrado no log da execução.
