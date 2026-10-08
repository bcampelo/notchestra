# Notchestra

App nativo para macOS que faz seus agentes de IA trabalharem juntos.

Um agente executa a tarefa, outro revisa. Se a revisão reprovar, o feedback volta automaticamente para quem executou. Tudo acompanhado numa ilha no notch do Mac.

> Status: em desenvolvimento inicial. Veja `docs/ROADMAP.md`.

## Agentes suportados

Qualquer CLI que aceite prompt em modo não interativo. Configs de exemplo para Kiro CLI, Claude Code e Codex em `examples/`.

## Requisitos

- macOS 14 ou superior
- Xcode 16 ou superior, com o componente Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`)
- As CLIs dos agentes instaladas e logadas

## Rodando o app

```bash
brew install xcodegen
scripts/build-app.sh
open App/build/Build/Products/Debug/Notchestra.app
```

Na primeira abertura o app cria `~/Library/Application Support/Notchestra/agents.json` a partir de `examples/agents.json`.

## Rodando o núcleo pelo terminal

```bash
swift build
swift run notchestra --help
```

## Licença

MIT
