#!/bin/bash
# Usa o próprio Notchestra para construir a Fase 3, passo a passo.
# Para cada passo: Kiro executa, Claude revisa, repete até aprovar (máx. 3 rodadas).
# Se um passo não for aprovado, o script para e não segue para o próximo.
#
# Uso: scripts/autopilot-fase3.sh [passo_inicial] [passo_final]   (padrão 3 8)
set -uo pipefail
cd "$(dirname "$0")/.."

START="${1:-3}"
END="${2:-8}"
BIN="$HOME/bin/notchestra-stable"
AGENTS="scripts/dev-agents.json"

if [ -n "$(git status --porcelain)" ]; then
    echo "O repositório tem mudanças sem commit. Faça commit antes de rodar."
    exit 2
fi

# Cópia estável do binário, porque o Kiro vai recompilar o projeto durante o trabalho.
swift build -q || exit 2
mkdir -p "$HOME/bin" && cp .build/debug/notchestra "$BIN"

task_for() {
    case "$1" in
        3) echo "detalhe da execução com cabeçalho, linha do tempo das rodadas e painéis de veredito, arquivos alterados e avisos. Inclua também os ajustes visuais anotados no fim de docs/PROGRESSO.md (ícones da sidebar e botão Nova execução em destaque)" ;;
        4) echo "terminal ao vivo com abas por agente, aba do prompt, busca com ⌘F, rolagem automática que pausa ao rolar para cima, stderr destacado e botão copiar, usando NSTextView" ;;
        5) echo "diff dos arquivos alterados, com linhas adicionadas em verde e removidas em vermelho, aberto ao clicar num arquivo do painel" ;;
        6) echo "compositor de nova execução substituindo o formulário antigo, com projetos recentes, estado do git da pasta, editor grande de tarefa, critérios editáveis, pickers com status dos agentes, stepper de rodadas, modelos salvos e ⌘↩ para iniciar" ;;
        7) echo "página de agentes com status do executável, versão, botão Testar e edição dos campos com validação" ;;
        8) echo "integrações: clique na ilha abre a janela na execução atual, atalho global configurável em Ajustes (padrão ⌥⌘N) e ícone no Dock só com a janela aberta" ;;
        *) return 1 ;;
    esac
}

for n in $(seq "$START" "$END"); do
    desc="$(task_for "$n")" || { echo "Passo $n não existe."; exit 2; }
    echo
    echo "════════ Fase 3 · passo $n ════════"
    "$BIN" run --agents "$AGENTS" --executor kiro --reviewer claude \
        --dir "$PWD" --max-rounds 3 -v \
        --task "Implemente somente o passo $n da Fase 3 do Notchestra: $desc. Antes, leia AGENTS.md, .kiro/steering/, docs/prompts/05-kiro-fase-3.md (especificação completa) e o fim de docs/PROGRESSO.md. Rode scripts/test.sh e scripts/build-app.sh até ficarem verdes. Gere os snapshots do passo com scripts/snapshots.sh em docs/screens/fase-3/. No fim, adicione uma entrada curta em docs/PROGRESSO.md e faça commit de tudo." \
        --criteria "scripts/test.sh passa sem falhas" \
        --criteria "scripts/build-app.sh compila sem erros" \
        --criteria "O passo $n descrito em docs/prompts/05-kiro-fase-3.md está implementado por completo" \
        --criteria "Os snapshots do passo existem em docs/screens/fase-3/ e seguem a seção Visual da especificação. Abra os PNGs e confira" \
        --criteria "Nenhum passo posterior ao $n foi implementado e a lógica testável está no NotchestraCore" \
        --criteria "docs/PROGRESSO.md tem uma entrada para o passo $n"
    status=$?
    if [ $status -ne 0 ]; then
        echo
        echo "Passo $n não foi aprovado (código $status). Parando aqui."
        echo "Veja os detalhes com: $BIN runs show last"
        exit 1
    fi
done

echo
echo "Passos $START a $END aprovados. Para levar ao main:"
echo "  git switch main && git merge --ff-only \$(git rev-parse --abbrev-ref HEAD@{-1})"
