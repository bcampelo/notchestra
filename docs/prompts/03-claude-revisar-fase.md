# Prompt 03 · Claude Code · Revisar o que o Kiro fez

Use no Claude Code (`claude` no terminal, na pasta do projeto) quando o Kiro disser que terminou uma fase. Quando a Fase 1 estiver pronta, o próprio Notchestra passa a fazer isso.

```
Revise o trabalho feito no Notchestra na última sessão.

Leia AGENTS.md, docs/ARQUITETURA.md, docs/ROADMAP.md e o fim de docs/PROGRESSO.md.

Depois
1. Rode swift build e swift test.
2. Compare o código com a arquitetura. Aponte divergências.
3. Procure bugs reais, principalmente em AgentRunner (Process, PATH, timeout, cancelamento) e no parser de veredito.
4. Verifique se os testes cobrem os casos listados na arquitetura.

Não altere arquivos. Responda com
- aprovado ou reprovado
- lista de problemas por gravidade (alta, média, baixa), com arquivo e o que corrigir

Seja direto. Só reprove por problema real, não por estilo.
```

Se reprovar, cole a lista de problemas no Kiro com "Corrija estes problemas apontados na revisão" e rode a revisão de novo.
