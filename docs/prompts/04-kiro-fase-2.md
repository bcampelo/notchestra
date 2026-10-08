# Prompt 04 · Kiro · Fase 2 (app com notch)

Antes de colar
1. O teste real da Fase 1 (fim do `docs/PROGRESSO.md`) já rodou e funcionou.
2. O Xcode está instalado e foi aberto uma vez para aceitar a licença.
3. Rode `sudo xcode-select -s /Applications/Xcode.app` no terminal.

Abra uma sessão nova do Kiro na pasta do projeto com `kiro-cli chat --trust-all-tools`, escolha o Opus 5.5 em `/model` e cole o bloco abaixo.

---

```
Vamos começar a Fase 2 do Notchestra, o app de macOS com a ilha no notch.

Antes de escrever código, leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md (seção App), docs/ROADMAP.md (Fase 2), docs/decisoes/ e o fim de docs/PROGRESSO.md.

Checagem inicial. Rode xcode-select -p. Se não apontar para o Xcode.app, pare e me avise. Se o xcodegen não estiver instalado, instale com brew install xcodegen.

Ordem de trabalho, com um commit por passo
0. Itens do backlog marcados "antes da Fase 2" no fim de docs/PROGRESSO.md (motivo da falha em agentes JSON e saída limpa no -v), com testes.
1. Estado da execução no núcleo. Crie em NotchestraCore um tipo RunState, puro e testável, que recebe RunEvent e calcula o que a UI mostra (fase atual, rodada, agente ativo e papel, últimas linhas de saída, último veredito, resultado final, tempo decorrido). Testes com swift test cobrindo uma execução aprovada, reprovada, cancelada e com falha.
2. Primeiro uso. Ao abrir, se ~/Library/Application Support/Notchestra/agents.json não existir, copie o exemplo de examples/agents.json (embutido no app como recurso). Faça a CLI usar esse arquivo como padrão quando --agents não for passado.
3. Projeto do app. App/project.yml com XcodeGen, target macOS 14, dependência local do pacote NotchestraCore, sem sandbox, LSUIElement = true (sem ícone no Dock). App que abre e mostra um ícone na barra de menu.
4. Notch. Adicione o DynamicNotchKit com versão fixa. Leia o README e o código público da versão escolhida antes de usar a API. Não chute nomes de métodos. Estados da ilha
   - compacta. Ícone do agente ativo e "rodada 2/5"
   - expandida no hover. Agente ativo e papel, última linha de saída, resumo do último veredito, botão de cancelar
   - resultado. Aprovado ou reprovado com animação curta, some sozinho depois de alguns segundos
   Em Mac sem notch a ilha flutua no topo da tela, o que o DynamicNotchKit já trata.
5. Iniciar execução. No menu da barra, a opção "Nova execução" abre uma janela pequena com pasta do projeto (seletor de pasta), tarefa, critérios (um por linha), executor, revisor e máximo de rodadas. Executor e revisor vêm do agents.json. Um @Observable RunViewModel no app consome o stream do ReviewLoop, alimenta RunState e atualiza o notch.
6. Notificação do sistema ao terminar, com o resultado e o resumo do veredito.

Visual
- Siga as Human Interface Guidelines. SF Symbols, materiais nativos (.ultraThinMaterial no notch), fonte do sistema, animações com spring.
- Visual limpo e discreto. Nada de cores fortes fora dos estados de aprovado (verde) e reprovado (vermelho).
- Suporte a modo claro e escuro.

Regras
- Toda lógica testável fica no NotchestraCore. O app só desenha e encaminha ações.
- Não edite .pbxproj. Sempre regenere com xcodegen.
- Depois de cada passo rode scripts/test.sh e, a partir do passo 3, também xcodebuild do app. Só avance com tudo verde.
- Registre a escolha da versão do DynamicNotchKit em docs/decisoes/0002-dynamicnotchkit.md.
- Não implemente nada das Fases 3 em diante.

Ao final
- Atualize docs/PROGRESSO.md.
- Me passe os comandos exatos para eu gerar o projeto, compilar e abrir o app, e também para abrir no Xcode se eu quiser.
```
