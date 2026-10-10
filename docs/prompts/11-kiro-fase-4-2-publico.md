# Prompt 11 · Kiro · Fase 4.2 (palco de orquestra e pronto para o público)

Passos 12 a 15 do `scripts/autopilot-noite.sh`, depois dos passos 8 a 11 do prompt 10. As regras do prompt 09 valem aqui, com snapshots em `docs/screens/fase-4-2/`.

Objetivo. Um programador baixa o app, abre, vê os agentes que já tem prontos para uso, roda uma orquestra, vê cada agente trabalhando no seu lugar como numa orquestra e termina com um PR e um resumo do que ganhou. Tudo sem editar JSON.

## Passo 12 · Palco como orquestra

O Breno quer ver cada agente trabalhando no seu lugar, como músicos numa orquestra.

- No topo do Palco, um palco desenhado em SwiftUI (`Shape` e `Canvas`, sem imagens, no mesmo estilo do mascote). O maestro (mascote do passo 6) fica à frente, no centro. Os agentes ficam sentados em semicírculo, cada um num lugar fixo.
- Cada músico é um agente (Kiro, Claude, Gemini, Codex e outros), na cor do seu canal, com um instrumento simples diferente por agente e o rótulo serigrafado com o nome e o modelo. Lugar e instrumento são estáveis entre orquestras. Agente que não participa desta orquestra não aparece. Agente com duas tarefas ao mesmo tempo mostra dois selos `T2` `T5`.
- Estados, todos derivados do estado das tarefas no núcleo, com testes:
  - tocando (executando), com o movimento no ritmo das linhas por segundo do agente, nunca em loop fixo;
  - ouvindo (revisando), cabeça inclinada e instrumento abaixado;
  - mão levantada (precisa de decisão), contorno âmbar;
  - parado (esperando dependência ou sem tarefa), sem movimento;
  - reverência rápida quando a tarefa é aprovada e mesclada, e depois parado.
- O maestro rege acompanhando o conjunto: batuta no ritmo somado dos agentes.
- Clique num músico abre a janela de terminal daquele agente (do passo 10). O hover mostra a tarefa e a última ação.
- A grade de tiles continua embaixo. O palco pode ser recolhido para dar espaço.
- "Reduzir movimento" deixa tudo estático, com o estado mostrado por LED e pose.
- Snapshots do palco com quatro agentes em estados diferentes, claro e escuro.

## Passo 13 · Primeiro uso sem configurar nada

- Na primeira abertura (e em Ajustes > "Configurar agentes de novo"), um assistente de três telas.
  1. Detecta os CLIs instalados no PATH do shell de login: kiro-cli, claude, codex, agy, e também cursor-agent, aider, opencode e amp. Para cada um, versão e se está logado, com o jeito mais barato de conferir (sem gastar turno de modelo quando der). Mostra o que achou com o LED de cada um.
  2. Monta agents.json, routing.json e models.json com o que existe, incluindo as variantes de modelo que cada CLI aceita. Mostra o resumo antes de gravar, com backup do que já existia. Oferece ativar os limites do Claude (a folha que já existe).
  3. Oferece uma orquestra de exemplo num repositório de demonstração criado em `~/Notchestra-demo` (um projeto pequeno em Python com um README e testes), com um pedido pronto. O Breno pode pular.
- Agentes novos (Cursor CLI, Aider, OpenCode, Amp). Só entram com argumentos conferidos por `--help` nesta máquina. Os que não estiverem instalados ficam documentados em `docs/AGENTES.md` com os argumentos esperados e "não conferido".
- Detecção, montagem dos arquivos e backup no núcleo, com testes usando executáveis falsos.
- Snapshots das três telas, claro e escuro.

## Passo 14 · PR, portão de testes e resumo

- Portão de testes. Antes da revisão final, o Notchestra roda os testes do projeto no branch de integração. Detecta o comando (`swift test`, `npm test` ou o script `test` do package.json, `pytest`, `cargo test`, `go test ./...`, `make test`) ou usa o que estiver configurado para o projeto. Falha vira uma onda de correção, e depois decisão do usuário. Sem testes detectados, aparece "sem testes" e segue.
- Abrir PR. No fim, o botão "Abrir PR" envia o branch de integração e cria o PR com `gh`, se o `gh` estiver instalado e logado e o remoto for GitHub. Corpo do PR com o pedido, o plano, quem fez cada tarefa e com qual modelo, os vereditos, o resultado dos testes e o custo. Nada é enviado sem o clique. Uma opção em Ajustes abre o PR sozinho, desligada por padrão. Sem `gh`, o botão explica o que falta.
- Resumo da orquestra. Um cartão no fim com tarefas, tempo, custo estimado e real, problemas pegos pelos revisores e quanto custaria só com o modelo mais caro usado. Botão "Copiar imagem" para compartilhar.
- Testes no núcleo com repositório temporário e um `gh` falso. Nenhum teste faz push de verdade.
- Snapshots do resumo e do botão de PR, claro e escuro.

## Passo 15 · Distribuição e modo demo

- `scripts/release.sh`. Build Release, DMG com `hdiutil` e o fundo do mascote. Assina se `NOTCHESTRA_SIGN_IDENTITY` estiver definido e notariza com `xcrun notarytool` se `NOTCHESTRA_NOTARY_PROFILE` estiver definido. Sem isso, gera o DMG sem assinatura e diz o que falta.
- Cask do Homebrew em `packaging/homebrew/notchestra.rb`, pronto para um tap, com a URL do release como variável.
- Atualização automática. Integre o Sparkle só se não quebrar o build e não exigir nada do Breno agora; feed desligado até existir um appcast. Se não der, documente e pule.
- Modo demo para gravar o vídeo de 30 segundos. Menu Debug (e `--demo-orchestra` na linha de comando) toca uma orquestra roteirizada com agentes falsos: pedido de uma linha, plano, aprovação, quatro agentes tocando no palco, um revisor pegando um problema, merge e o resumo. Duração entre 30 e 45 segundos, sem chamar IA.
- `docs/LANCAMENTO.md` com o que só o Breno pode fazer: conta Apple Developer, certificado Developer ID, perfil do notarytool, criar o tap do Homebrew, appcast, e um roteiro de gravação da demo.
- Snapshot de quadros do modo demo, claro e escuro.
