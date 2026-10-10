# Lançamento

O que só o Breno pode fazer para publicar o Notchestra. O resto está em `scripts/release.sh` e `packaging/`. Decisões em `docs/decisoes/0013-distribuicao-e-sparkle.md`.

## 1. Conta Apple Developer

- Entrar no Apple Developer Program (US$ 99 por ano) em developer.apple.com/programs com o Apple ID que vai assinar o app.
- Anotar o Team ID (Membership details).

## 2. Certificado Developer ID

- Xcode > Settings > Accounts > Manage Certificates > `+` > **Developer ID Application**. Fica no Keychain de login.
- Conferir o nome exato:

```bash
security find-identity -v -p codesigning
# "Developer ID Application: Breno Campelo (TEAMID)"
```

## 3. Perfil do notarytool

Criar uma senha de app em appleid.apple.com (Iniciar sessão e segurança > Senhas de app) e gravar o perfil no Keychain:

```bash
xcrun notarytool store-credentials notchestra --apple-id "email@exemplo.com" --team-id TEAMID --password "senha-de-app"
```

## 4. Gerar o DMG

```bash
export NOTCHESTRA_SIGN_IDENTITY="Developer ID Application: Breno Campelo (TEAMID)"
export NOTCHESTRA_NOTARY_PROFILE=notchestra
scripts/release.sh
```

- Na primeira vez o macOS pergunta se o Terminal pode controlar o Finder. Permita: é o que grava a janela do DMG com o fundo do mascote e os ícones no lugar. Sem isso o script avisa e o DMG sai sem o layout.
- Sai `dist/Notchestra-<versão>.dmg` (assinado, notarizado e grampeado) e `dist/notchestra.rb`.
- Conferir: abrir o DMG (janela bege com o maestro, o app à esquerda, Aplicativos à direita e a seta entre eles), arrastar, abrir o app. `spctl -a -vv -t install dist/Notchestra-*.dmg` deve dizer `Notarized Developer ID`.
- Conferir também com o Mac no modo escuro, se os nomes dos ícones continuam legíveis sobre o fundo.
- A versão vem de `MARKETING_VERSION` em `App/project.yml`. Suba a versão (e `CURRENT_PROJECT_VERSION`) antes de cada release.

## 5. Release no GitHub

```bash
gh release create v0.1.0 dist/Notchestra-0.1.0.dmg --title "Notchestra 0.1.0" --notes "..."
```

O cask aponta por padrão para `https://github.com/bcampelo/notchestra/releases/download/v<versão>/`. Se o DMG for publicado em outro lugar, rode o release com `NOTCHESTRA_RELEASE_URL=https://.../` e o `dist/notchestra.rb` sai com essa URL.

## 6. Tap do Homebrew

```bash
gh repo create bcampelo/homebrew-notchestra --public
git clone https://github.com/bcampelo/homebrew-notchestra && cd homebrew-notchestra
mkdir -p Casks && cp ../Notchestra/dist/notchestra.rb Casks/
git add Casks/notchestra.rb && git commit -m "notchestra 0.1.0" && git push
```

Quem instala:

```bash
brew install --cask bcampelo/notchestra/notchestra
```

A cada versão: rodar o release, publicar o DMG e copiar o `dist/notchestra.rb` novo no tap (versão e sha256 já vêm preenchidos). `brew audit --cask --new bcampelo/notchestra/notchestra` antes do push.

## 7. Atualização automática (appcast)

Ainda não integrada (ADR 0013). Quando quiser:

1. Baixar o Sparkle 2 (sparkle-project.org) e rodar `./bin/generate_keys` uma vez. A chave privada fica no Keychain; guarde um backup (`generate_keys -x arquivo`).
2. Escolher onde fica o `appcast.xml` (GitHub Pages do repositório, por exemplo) e passar a URL e a chave pública para o agente integrar o Sparkle no `App/project.yml`, com o feed desligado até o primeiro appcast.
3. A cada release, `./bin/generate_appcast dist/` gera o appcast assinado; publicar junto com o DMG.

## 8. Vídeo de 30 segundos (modo demo)

O modo demo toca uma orquestra roteirizada com agentes falsos: nada chama IA e nada é gravado em disco. Dura cerca de 40 s. Abre a janela já na orquestra.

- App instalado (Release ou do DMG): `open -a Notchestra --args --demo-orchestra` (feche o Notchestra antes, `open` não passa argumentos para um app aberto).
- Build de Debug: menu da barra > Debug > Orquestra de demonstração, ou ⌥⇧⌘D com a janela na frente.
- Enquanto toca, os agentes do agents.json ficam trocados pelos da demo. Voltam sozinhos no fim (ou ao cancelar), e a lista de orquestras volta quando uma orquestra de verdade começa (ou ao reabrir o app).

Preparação
- Mac com notch, tela limpa, "Não perturbe" ligado, Dock escondido. Janela do Notchestra grande, à direita da tela, com o notch visível em cima.
- Modo claro ou escuro, o que ficar melhor no vídeo (os quadros em `docs/screens/fase-4-2/11` a `14` mostram os dois).
- Gravar com ⇧⌘5 (tela inteira, com o notch) ou QuickTime. Comece a gravar e só depois abra o app com `--demo-orchestra`.

Roteiro (segundos aproximados do modo demo)

| Tempo | Na tela | Legenda sugerida |
|---|---|---|
| 0 a 4 | Pedido de uma linha no topo, maestro planejando | "Um pedido de uma linha." |
| 4 a 8,5 | Plano com 4 tarefas, custo e tempo estimados. Clicar "Aprovar plano" adianta para 8,5 s | "O maestro divide e escolhe o agente mais barato que dá conta." |
| 9 a 15 | Palco: Kiro, Codex, Gemini e Claude tocando ao mesmo tempo, a ilha no notch mostrando o progresso | "Quatro agentes, cada um no seu lugar." |
| 16,6 a 20 | Claude revisa T1 e acha o erro (`✗ gravou a tarefa com prioridade urgente`); T1 reprovada | "Um revisa o outro." |
| 20,6 a 27 | Kiro corrige na rodada 2, aprovada; reverências a cada merge | "O feedback volta sozinho." |
| 27 a 30 | Testes passam no branch de integração | "Testes antes da revisão final." |
| 31 a 35 | Revisão final do maestro, aprovada | |
| 35 a 40 | Partitura e o resumo: 4/4, tempo, custo real, problemas pegos e "Só com Opus" | "Pronto, e quanto você economizou." |

Corte para 30 s no editor (por exemplo, acelerando 9 a 27 s). "Pausar" no cabeçalho congela a demo (e "Retomar" continua de onde parou); "Cancelar" encerra.
