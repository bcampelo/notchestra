# Prompt 07 · Kiro · Fase 3.3 (limites de uso)

Sessão nova com `kiro-cli chat --trust-all-tools`, repositório no `main` e limpo.

```
Vamos fazer a Fase 3.3 do Notchestra, limites de uso de cada agente.

Leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md, docs/ROADMAP.md (Fase 3.3), docs/design/MASTER.md (barra de limite) e o fim de docs/PROGRESSO.md.

Objetivo. Ver quanto de cota cada agente ainda tem antes de começar uma execução, sem abrir cada CLI.

Escopo
1. Núcleo. Tipo `UsageSnapshot` por agente (janelas com percentual usado, horário de reset, origem do dado e quando foi lido) e um protocolo `UsageSource` por fornecedor. Testes com arquivos de exemplo.
2. Claude. O Claude Code entrega `rate_limits.five_hour` e `rate_limits.seven_day` (used_percentage, resets_at em epoch) no JSON da status line, só em assinatura Pro ou Max e depois da primeira resposta da sessão. Crie um script pequeno de status line que grava esse JSON em ~/Library/Application Support/Notchestra/usage/claude.json e imprime uma linha curta. Em Ajustes, botão "Ativar limites do Claude" que configura a status line no ~/.claude/settings.json. Antes de gravar, mostre o que vai mudar. Se já existir uma status line, não sobrescreva: ofereça encadear (o script chama a anterior e devolve a saída dela). Faça backup do arquivo antes.
3. Codex, Kiro e Gemini. Investigue por no máximo 15 minutos cada se existe um jeito local e oficial de ler a cota (arquivos de sessão, comando da CLI, settings). Implemente só o que for confiável. O que não der, registre em docs/decisoes/0005-limites-de-uso.md com o que foi tentado. Nunca chame APIs privadas nem leia tokens de login.
4. App. Seção "Limites" no fim da sidebar, ilha parada mostrando os limites no hover e aviso no compositor quando o revisor ou o executor passar de 80% ("Claude está em 85% da janela de 5h, reseta às 23:40"). Dado velho (mais de 30 min) aparece em cinza com "atualizado há X".
5. CLI. `notchestra usage` imprime a tabela.

Regras
- Lógica no NotchestraCore. A UI usa o visual atual. O visual novo é a Fase 3.4.
- Um commit por item. scripts/test.sh e scripts/build-app.sh verdes. Snapshots em docs/screens/fase-3-3/.
- Qualquer teste ou investigação que trave por mais de 15 minutos, pare, anote como não verificado e siga.

Ao final, atualize docs/PROGRESSO.md com o roteiro do que eu preciso conferir na tela.
```
