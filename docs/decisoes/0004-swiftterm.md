# 0004 · SwiftTerm para os terminais interativos

**Status** aceita (Fase 3.2)

**Decisão** usar `migueldeicaza/SwiftTerm` só no app, para as sessões interativas dos agentes (`claude`, `kiro-cli chat`, `agy`). Versão fixa **1.20.0** (`exactVersion` no `App/project.yml`, commit `5d14406`, ago/2026), a mais recente na data. O `NotchestraCore` continua sem dependências.

**Motivo** um terminal de verdade precisa de pseudo-terminal, emulação VT100/xterm (cores, cursor, tela alternativa, mouse, bracketed paste) e desenho rápido. O SwiftTerm faz tudo isso em Swift nativo, com licença MIT. Escrever um emulador do zero não é o foco do produto.

**O que foi conferido no código da 1.20.0**
- `LocalProcessTerminalView` (NSView). `startProcess(executable:args:environment:execName:currentDirectory:)` faz `forkpty` e `execve`. O `execve` não procura no PATH, então o app passa o caminho absoluto do executável (resolvido pelo núcleo com o PATH do login shell). `environment` nil usa um conjunto mínimo sem PATH; o app passa o ambiente inteiro.
- `processDelegate` (`LocalProcessTerminalViewDelegate`): `sizeChanged`, `setTerminalTitle`, `hostCurrentDirectoryUpdate` e `processTerminated(source:exitCode:)`. Os callbacks chegam na fila principal. O `exitCode` é o status cru do `waitpid` (não passa por `WEXITSTATUS`); o núcleo decodifica (`SessionExit`).
- `terminate()` manda SIGTERM só para o pid do filho e cancela o monitor do processo, então `processTerminated` não é chamado depois dele. O app trata o Encerrar por conta própria.
- `send(txt:)` escreve no processo (precisa ser chamado na thread principal). `terminal.bracketedPasteMode` diz se o programa ligou o bracketed paste.
- Aparência: `font`, `nativeForegroundColor`, `nativeBackgroundColor`, `caretColor`, `installColors(_:)` (16 cores ANSI, `SwiftTerm.Color(red:green:blue:)` em 16 bits).
- O pacote declara Swift 5 e plataformas a partir do macOS 11. Dependências transitivas: `swift-argument-parser` (já usado pela CLI) e `swift-docc-plugin`.

**Consequências**
- O pacote tem um plugin de build (`SwiftTermBuildInfoPlugin`, gera a versão a partir do git) e um shader Metal. `scripts/build-app.sh` passa `-skipPackagePluginValidation` para o `xcodebuild`, e o Xcode precisa do componente Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`, uma vez por máquina). Versões anteriores à 1.12 não têm o shader, mas ficariam sem oito meses de correções (por exemplo, na 1.11.2 o monitor do processo é ativado antes de ter o handler, e `processTerminated` se perde quando o filho sai muito rápido, como um agente que não abre).

**Revisar se** o pacote parar de ser mantido, ou se o desenho com Metal der problema em Macs sem GPU dedicada.
