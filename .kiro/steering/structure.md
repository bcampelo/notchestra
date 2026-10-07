---
inclusion: always
---

# Estrutura do repositório

```
Notchestra/
├── AGENTS.md                 Regras de trabalho para qualquer agente de código
├── CLAUDE.md                 Aponta para AGENTS.md
├── README.md
├── Package.swift             Pacote SPM (núcleo + CLI)
├── Sources/
│   ├── NotchestraCore/       Lógica pura. Sem UI.
│   │   ├── Agents/           AgentDefinition, AgentRunner, saída e parsing
│   │   ├── Workflows/        Workflow, ReviewLoop, prompts dos fluxos
│   │   ├── Runs/             Run, RunEvent, RunStore (logs em disco)
│   │   └── Config/           Carregamento e validação de JSON
│   └── NotchestraCLI/        Executável `notchestra` para testar pelo terminal
├── Tests/
│   ├── NotchestraCoreTests/
│   └── Fixtures/             Agentes falsos (scripts shell) para testar sem gastar tokens
├── App/                      App macOS (fase 2 em diante)
│   ├── project.yml           XcodeGen
│   └── Notchestra/           Código SwiftUI/AppKit
├── examples/                 Configs de exemplo (agents.json, workflows)
└── docs/
    ├── ARQUITETURA.md
    ├── ROADMAP.md
    ├── PROGRESSO.md          Diário de sessões. Atualizar ao fim de cada sessão.
    ├── MONETIZACAO.md
    ├── decisoes/             Registros de decisão (ADR) curtos
    └── prompts/              Prompts prontos para o Breno colar nos agentes
```

## Convenções

- Código, nomes de tipos e commits em inglês. Docs em português.
- Um tipo principal por arquivo, com o mesmo nome do tipo.
- Testes espelham a pasta do código testado.
- Commits pequenos no formato Conventional Commits (`feat:`, `fix:`, `test:`, `docs:`, `refactor:`).
