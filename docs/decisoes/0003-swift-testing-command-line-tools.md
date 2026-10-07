# 0003 · Swift Testing com apenas Command Line Tools

**Status** aceita

**Contexto** na máquina do Breno só as Command Line Tools estão ativas (sem Xcode). Nesse cenário o SwiftPM não passa `-F` para o `Testing.framework`. O resultado é `no such module 'Testing'` ou, pior, um `swift test` que compila e termina com sucesso sem rodar nenhum teste, porque o runner gerado pelo SwiftPM não enxerga o módulo. Também falta o `rpath` para `lib_TestingInterop.dylib`.

Ajustar só o `Package.swift` não resolve, porque o runner gerado não recebe as flags dos targets.

**Decisão** rodar os testes com `scripts/test.sh`. O script detecta se o diretório de desenvolvedor ativo é o das Command Line Tools e, só nesse caso, adiciona `-F` e `-rpath`. Com Xcode selecionado ele chama `swift test` puro. Argumentos extras são repassados (`scripts/test.sh --filter Verdict`).

**Consequência** em máquinas só com CLT, `swift test` direto não é confiável. Quando o Xcode for instalado (necessário na Fase 2) o script continua funcionando e pode ser removido.
