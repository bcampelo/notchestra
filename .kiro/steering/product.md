---
inclusion: always
---

# Produto

Notchestra é um app nativo para macOS que coordena agentes de IA de linha de comando (Kiro CLI, Claude Code, Codex/ChatGPT e outros) para que trabalhem juntos sem intervenção manual.

## Problema

Hoje o Breno usa um agente para executar uma tarefa e depois copia o resultado para outro agente validar. Se a validação reprova, ele leva o feedback de volta na mão. Isso se repete várias vezes por dia.

## Solução

O Notchestra automatiza esse ciclo. Um agente executa, outro revisa e devolve um veredito estruturado. Se reprovar, o feedback volta para quem executou. O ciclo para quando aprova ou quando atinge o limite de rodadas.

O status aparece numa ilha no notch do Mac, no estilo da Dynamic Island do iPhone.

## Conceitos

- **Agente**. Qualquer CLI de IA que aceita um prompt em modo não interativo. É descrito em config, sem código específico por fornecedor.
- **Fluxo (workflow)**. Regra de como os agentes colaboram. O primeiro é o `review-loop` (executa e valida).
- **Execução (run)**. Uma rodada completa de um fluxo sobre uma pasta de projeto, com log de tudo.
- **Veredito**. Resposta estruturada do revisor dizendo se aprovou e o que falta.

## Público

1. Primeiro o próprio Breno, que usa vários agentes todo dia.
2. Depois devs que usam mais de um agente e querem automatizar revisão cruzada.

## Princípios

- Visual limpo no padrão Apple. Seguir as Human Interface Guidelines.
- Leve e rápido. Nada de Electron.
- Agnóstico de fornecedor. Nenhum agente é especial no código.
- Tudo local. O app só chama as CLIs que o usuário já tem instaladas e logadas. Não guarda chaves de API.
- Transparente. Toda execução fica registrada e pode ser auditada.
