# Prompt 05 · Kiro · Fase 3 (janela principal e visibilidade)

Antes de colar
1. O repositório está no `main` e limpo (`git status` sem nada).
2. Abra uma sessão nova com `kiro-cli chat --trust-all-tools` e escolha o Opus 5.5 em `/model`.

A fase é grande. Se o contexto encher, encerre e continue com o prompt 02.

---

```
Vamos fazer a Fase 3 do Notchestra. O foco é visibilidade. Hoje o app é um menu e um formulário pequeno. Quero uma janela principal onde eu acompanho tudo o que os agentes fazem, como num terminal, e escrevo prompts com conforto.

Antes de escrever código, leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md, docs/ROADMAP.md (Fase 3), docs/decisoes/ e o fim de docs/PROGRESSO.md.

## Layout da janela

NavigationSplitView em três colunas, estilo apps nativos da Apple (Mail, Xcode, Ajustes).

Sidebar
- Botão "Nova execução" no topo (⌘N)
- Em andamento
- Recentes, agrupadas por projeto (nome da pasta)
- Agentes
- Ajustes

Lista (coluna do meio)
- Execuções do item selecionado. Cada linha mostra tarefa resumida, projeto, executor → revisor, rodadas, resultado (ícone colorido) e há quanto tempo.

Detalhe
1. Cabeçalho. Tarefa, caminho do projeto (clicável, abre no Finder), pill de status, rodada atual de N, tempo decorrido, botões Cancelar, Abrir pasta e Abrir no terminal.
2. Linha do tempo das rodadas. Uma coluna por rodada com executor e revisor, cada um com ícone de estado (rodando, ok, falhou, reprovado, aprovado). Clicar numa rodada filtra o resto da tela para ela.
3. Área principal dividida em duas partes redimensionáveis
   - Esquerda, terminal. Abas por agente da rodada (ex. "kiro · executor", "claude · revisor"). Fonte monoespaçada, fundo escuro, rolagem automática que pausa quando eu rolo para cima e volta com um botão "ir para o fim". Busca com ⌘F. stderr em vermelho discreto. Botão copiar tudo. Também uma aba "Prompt" mostrando o prompt exato que o agente recebeu.
   - Direita, painéis empilhados. Veredito (aprovado ou reprovado, resumo, issues com severidade e arquivo). Arquivos alterados desde o commit base, com contagem +/-; clicar abre o diff do arquivo com linhas verdes e vermelhas. Avisos (comandos negados ao revisor via permission_denials, rodada sem nenhuma mudança, motivo de falha).

## Nova execução (compositor)

Não é mais um formulário pequeno. É uma tela no detalhe ou uma janela própria, confortável para escrever.
- Projeto. Seletor com projetos recentes e "Escolher pasta". Mostrar nome da pasta, branch atual e se está limpa. Bloquear com mensagem clara se estiver suja. Avisar se a pasta escolhida for o próprio repositório do Notchestra.
- Tarefa. Editor grande, multilinha, fonte do sistema, com contador de caracteres.
- Critérios. Lista editável, um por linha, com adicionar e remover.
- Executor e revisor. Pickers mostrando o status do agente (instalado ou não encontrado).
- Rodadas. Stepper.
- Modelos. Salvar a combinação atual como modelo com nome e carregar modelos salvos.
- ⌘↩ inicia. Ao iniciar, a tela vai direto para o detalhe da execução.

## Agentes

Página com a lista de agentes do agents.json. Para cada um, nome, comando, executável encontrado ou não (e caminho), versão (`--version` quando existir) e botão "Testar" que roda um prompt curto e mostra se respondeu ou o erro (por exemplo sessão expirada). Edição simples dos campos com validação e salvamento no agents.json. Abrir o arquivo no editor como alternativa.

## Integrações

- Clique na ilha do notch abre a janela na execução atual.
- Item no menu da barra "Abrir Notchestra" (⌘0) e atalho global configurável em Ajustes (padrão ⌥⌘N).
- Com a janela aberta o app aparece no Dock. Ao fechar, volta a ser só barra de menu.

## Núcleo (testável, sem UI)

- Transcript completo por agente e por rodada. Hoje RunState guarda só as últimas linhas. Crie um tipo que acumula todas as linhas com stream (stdout/stderr) e permite filtrar por rodada e agente. Na UI, limite a renderização, mas o arquivo em disco tem tudo.
- Leitura do histórico. RunStore lista execuções e reconstrói o estado de uma execução antiga a partir de events.jsonl e dos arquivos da rodada, para a mesma tela de detalhe funcionar com execuções passadas.
- Git. Funções para arquivos alterados entre commit base e HEAD de um branch (com +/-), e diff de um arquivo.
- Avisos. Extrair permission_denials do JSON do Claude (campo opcional no OutputSpec, como foi feito com errorPath) e detectar rodada sem mudança.
- Modelos de execução salvos em ~/Library/Application Support/Notchestra/templates.json.
- Projetos recentes.

## Desempenho

O terminal pode receber milhares de linhas. Não renderize tudo como Text do SwiftUI. Use NSTextView em NSViewRepresentable (ou equivalente performático) com append incremental.

## Visual

- Human Interface Guidelines. SF Symbols, fonte do sistema e SF Mono no terminal, materiais nativos na sidebar, modo claro e escuro.
- Cores só com significado. Verde aprovado, vermelho reprovado ou falha, laranja aviso, azul rodando.
- Espaçamento generoso, nada apertado. Deve parecer um app da Apple, não um painel de admin.

## Ordem de trabalho, um commit por passo

1. Núcleo. Transcript, leitura do histórico, funções git, avisos, modelos e projetos recentes, com testes.
2. Esqueleto da janela. Três colunas, sidebar, lista lendo o histórico real, Dock aparecendo com a janela aberta.
3. Detalhe. Cabeçalho, linha do tempo e painéis da direita.
4. Terminal ao vivo com abas, busca, rolagem e aba de prompt.
5. Diff dos arquivos.
6. Compositor de nova execução, substituindo o formulário antigo.
7. Página de agentes com teste.
8. Integrações (clique na ilha, atalhos, Ajustes).

## Regras

- Lógica testável no NotchestraCore. A UI só desenha e encaminha ações.
- Depois de cada passo rode scripts/test.sh e scripts/build-app.sh. Só avance com tudo verde.
- A cada passo de UI, gere snapshots PNG das telas (claro e escuro) em docs/screens/fase-3/ com a ferramenta de snapshot que já existe, usando a demo. É assim que eu e o Claude vamos revisar o visual.
- Não edite .pbxproj. Não implemente nada das Fases 3.5 em diante.

Ao final, atualize docs/PROGRESSO.md, liste o que eu preciso conferir na tela e me passe os comandos para abrir o app.
```
