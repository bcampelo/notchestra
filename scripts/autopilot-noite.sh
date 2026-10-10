#!/bin/bash
# Usa o próprio Notchestra para fechar a Fase 4, fazer a Fase 3.4 e a Fase 4.1, passo a passo.
# Para cada passo o Kiro executa e o Claude revisa, até 3 rodadas.
# Se um passo não for aprovado, o script para e não segue para o próximo.
# Especificação dos passos 1 a 7 em docs/prompts/09-kiro-palco-e-fase-3-4.md e 8 a 11 em docs/prompts/10-kiro-fase-4-1-eficiencia.md.
#
# Uso: caffeinate -dims scripts/autopilot-noite.sh [passo_inicial] [passo_final]   (padrão 1 11)
set -uo pipefail
cd "$(dirname "$0")/.."

START="${1:-1}"
END="${2:-11}"
BIN="$HOME/bin/notchestra-stable"
AGENTS="scripts/dev-agents.json"
LOG="$HOME/Projetos/autopilot-noite-$(date +%Y%m%d-%H%M).log"

notify() {
    osascript -e "display notification \"$1\" with title \"Notchestra autopilot\"" >/dev/null 2>&1 || true
}

if [ -n "$(git status --porcelain)" ]; then
    echo "O repositório tem mudanças sem commit. Faça commit antes de rodar."
    exit 2
fi

# Cópia estável do binário, porque o Kiro vai recompilar o projeto durante o trabalho.
swift build -q || exit 2
mkdir -p "$HOME/bin" && cp .build/debug/notchestra "$BIN"

title_for() {
    case "$1" in
        1) echo "Saída ao vivo (stream-json, role e why)" ;;
        2) echo "Palco da orquestra" ;;
        3) echo "Tokens e componentes da Fase 3.4" ;;
        4) echo "Janela principal no visual novo" ;;
        5) echo "Orquestra no visual novo" ;;
        6) echo "Mascote e ilha" ;;
        7) echo "Movimento" ;;
        8) echo "Roteador por eficiência e custo" ;;
        9) echo "Custo estimado e real" ;;
        10) echo "Tela simples e terminal separado" ;;
        11) echo "Maestro em conversa e assumir uma tarefa" ;;
        *) return 1 ;;
    esac
}

spec_for() {
    if [ "$1" -le 7 ]; then echo "docs/prompts/09-kiro-palco-e-fase-3-4.md"; else echo "docs/prompts/10-kiro-fase-4-1-eficiencia.md"; fi
}

shots_for() {
    case "$1" in
        1|2) echo "docs/screens/fase-4/" ;;
        8|9|10|11) echo "docs/screens/fase-4-1/" ;;
        *) echo "docs/screens/fase-3-4/" ;;
    esac
}

echo "Log em $LOG"
echo "Início $(date '+%d/%m %H:%M') · passos $START a $END · branch $(git rev-parse --abbrev-ref HEAD)" | tee -a "$LOG"

for n in $(seq "$START" "$END"); do
    title="$(title_for "$n")" || { echo "Passo $n não existe."; exit 2; }
    shots="$(shots_for "$n")"
    SPEC="$(spec_for "$n")"
    echo | tee -a "$LOG"
    echo "════════ Passo $n · $title · $(date '+%H:%M') ════════" | tee -a "$LOG"

    "$BIN" run --agents "$AGENTS" --executor kiro --reviewer claude \
        --dir "$PWD" --max-rounds 3 -v \
        --task "Implemente somente o passo $n ($title) de $SPEC. Antes, leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md, as regras de docs/prompts/09-kiro-palco-e-fase-3-4.md, $SPEC inteiro (o passo $n), as seções de docs/ORQUESTRA.md e docs/design/MASTER.md que o passo cita, o fim de docs/PROGRESSO.md e o git log. Rode scripts/test.sh e scripts/build-app.sh até ficarem verdes. Gere os snapshots do passo com scripts/snapshots.sh em $shots, claro e escuro, abra os PNGs e compare com o canvas indicado. No fim, adicione uma entrada curta em docs/PROGRESSO.md e faça commit de tudo, sem trailer de co-autoria." \
        --criteria "scripts/test.sh passa sem falhas" \
        --criteria "scripts/build-app.sh compila sem erros" \
        --criteria "O passo $n descrito em $SPEC está implementado por completo, item por item" \
        --criteria "As regras do prompt 09 foram seguidas: scripts/dev-agents.json e scripts/autopilot-noite.sh não mudaram, a lógica testável está no NotchestraCore com testes e nenhum passo posterior ao $n foi implementado" \
        --criteria "Os snapshots do passo existem em $shots nos modos claro e escuro e seguem o MASTER e o canvas citado. Abra os PNGs existentes para conferir. Não rode scripts/snapshots.sh. Na revisão, rode só scripts/test.sh, scripts/build-app.sh e os scripts/check-*.sh. Não rode swift package resolve, update ou clean nem nada que altere arquivos versionados (Package.resolved inclusive), porque qualquer arquivo alterado durante a revisão faz a revisão falhar" \
        --criteria "docs/PROGRESSO.md tem uma entrada para o passo $n com o que o Breno precisa conferir na tela" \
        2>&1 | tee -a "$LOG"
    status=${PIPESTATUS[0]}

    if [ "$status" -ne 0 ]; then
        echo | tee -a "$LOG"
        echo "Passo $n não foi aprovado (código $status) às $(date '+%H:%M'). Parando aqui." | tee -a "$LOG"
        echo "Branch atual: $(git rev-parse --abbrev-ref HEAD)" | tee -a "$LOG"
        echo "Detalhes: $BIN runs show last" | tee -a "$LOG"
        notify "Passo $n ($title) não foi aprovado. Parou."
        exit 1
    fi
    echo "Passo $n aprovado às $(date '+%H:%M') no branch $(git rev-parse --abbrev-ref HEAD)" | tee -a "$LOG"
done

echo | tee -a "$LOG"
echo "Passos $START a $END aprovados às $(date '+%H:%M'). Branch final: $(git rev-parse --abbrev-ref HEAD)" | tee -a "$LOG"
echo "Para levar ao main: git switch main && git merge --ff-only $(git rev-parse --abbrev-ref HEAD)" | tee -a "$LOG"
notify "Passos $START a $END aprovados."
