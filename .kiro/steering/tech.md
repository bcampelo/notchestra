---
inclusion: always
---

# Stack técnica

- **Linguagem**. Swift 6 com strict concurrency.
- **Plataforma mínima**. macOS 14 (Sonoma), para usar o framework Observation.
- **UI**. SwiftUI, com AppKit só onde for necessário (janela do notch, NSPanel, NSStatusItem).
- **Notch**. Pacote [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit). Referência visual: [boring.notch](https://github.com/TheBoredTeam/boring.notch).
- **Build do núcleo**. Swift Package Manager (`swift build`, `swift test`).
- **Projeto do app**. XcodeGen (`App/project.yml`). Nunca editar `.pbxproj` na mão.
- **Testes**. Swift Testing (`import Testing`).
- **Execução de processos**. `Foundation.Process` com leitura assíncrona de stdout e stderr.
- **Config**. JSON com `Codable`. Arquivos do usuário em `~/Library/Application Support/Notchestra/`.

## Regras

- O módulo `NotchestraCore` não tem dependências externas e não importa SwiftUI nem AppKit.
- Dependência nova só com justificativa registrada em `docs/decisoes/`.
- O app é distribuído fora da App Store, sem sandbox, porque precisa executar CLIs do sistema.
- Prefira async/await e `AsyncStream` em vez de callbacks e Combine.

## CLIs de agentes (referência inicial)

Confirme sempre com `--help` antes de fixar flags no código. Os comandos ficam em config, então errar aqui não quebra o núcleo.

| Agente | Comando base | Observação |
|---|---|---|
| Kiro | `kiro-cli chat --no-interactive --trust-all-tools "{prompt}"` | Executor |
| Claude Code | `claude -p "{prompt}" --output-format json` | Revisor. Limitar ferramentas a leitura com `--allowedTools` |
| Codex | `codex exec "{prompt}"` | Revisor. Usar `--sandbox read-only` quando revisar |
| Gemini (Antigravity CLI) | `agy -p "{prompt}"` | Revisor com `--mode plan`. Como executor, liberar permissões com allow list em `~/.gemini/antigravity-cli/settings.json`. Timeout padrão do modo headless é 5 min, aumentar com `--print-timeout` |

## Comandos úteis

```bash
swift build
scripts/test.sh          # swift test com ajuste para Command Line Tools (ver decisoes/0003)
swift run notchestra --help
scripts/build-app.sh     # xcodegen + xcodebuild do app (App/build/...)
```

Sem Xcode instalado, `swift test` puro pode terminar "verde" sem rodar nenhum teste. Use sempre `scripts/test.sh` e confira a linha `Test run with N tests`.
