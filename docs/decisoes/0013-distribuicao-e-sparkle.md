# 0013 · Distribuição: DMG, cask e Sparkle adiado

Data: 2026-10-10 · Xcode do `scripts/build-app.sh` · hdiutil, codesign, notarytool e stapler do macOS

## Decisões

- `scripts/release.sh` faz o build Release, monta o DMG com `hdiutil` (app, atalho para Aplicativos e o fundo em `.background/`), assina e notariza só quando as variáveis existem. Nenhum certificado nem perfil fica no repositório.
- Assinatura com `codesign --options runtime --timestamp`, de dentro para fora e sem `--deep`, como a Apple recomenda. O app não precisa de entitlements: sem sandbox, o hardened runtime não impede `Process`, pseudo-terminal nem o PATH do login shell.
- Fundo do DMG desenhado pelo próprio app (`DMGBackgroundView`, mascote e tokens do MASTER, sem imagem) e guardado em `packaging/dmg/` em 1x e 2x. O release junta os dois num TIFF com `tiffutil -cathidpicheck`. Tom bege do tema claro, porque o Finder escreve o nome dos ícones em preto sobre o fundo.
- A janela do DMG (tamanho, posição dos ícones, fundo) é gravada pelo Finder via AppleScript, o caminho padrão sem dependência nova. Precisa de sessão gráfica e da permissão de Automação para o terminal controlar o Finder. Sem resposta em 60 s, o DMG sai sem o layout e o script avisa. Nesta máquina o Finder não respondeu ao shell do agente (a permissão não foi dada), então o layout não foi conferido.
- Cask em `packaging/homebrew/notchestra.rb` com `release_url` como variável e `sha256 :no_check`. O release grava `dist/notchestra.rb` com a versão, o sha256 do DMG e `NOTCHESTRA_RELEASE_URL`, pronto para copiar no tap.

## Sparkle (adiado)

Não integrei agora. O passo pedia integrar só se não quebrasse o build e não exigisse nada do Breno.

- O Sparkle só instala atualização assinada com a chave EdDSA do desenvolvedor (`generate_keys` grava a privada no Keychain do Breno e a pública vai no `SUPublicEDKey` do Info.plist). Sem essa chave a integração fica inerte. Gerar e guardar a chave é coisa do Breno.
- Com o hardened runtime e a validação de bibliotecas da notarização, o Sparkle não carrega num app assinado ad hoc (a documentação manda assinar com Developer ID ou desligar a validação no Debug). Os builds locais de hoje são ad hoc.
- O framework traz helpers e serviços XPC (`Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`) que precisam ser assinados um a um com o Developer ID no release, e não dá para conferir isso sem o certificado.
- Seria uma dependência nova (pacote SPM binário) sem nenhum uso até existir um appcast.

Quando houver Developer ID, chave EdDSA e um lugar para o `appcast.xml`, o caminho é o de `docs/LANCAMENTO.md`: pacote `sparkle-project/Sparkle` com versão exata no `App/project.yml`, `SPUStandardUpdaterController` com o item "Procurar atualizações…", `SUFeedURL` e `SUPublicEDKey` no Info.plist, `SUEnableAutomaticChecks` desligado até o primeiro appcast, e o `generate_appcast` no fim do `scripts/release.sh`.
