# 0010 · Roteador por eficiência e custo

Data: 2026-10-10 · Fase 4.1, passo 8

## Contexto

O roteador pegava o primeiro agente disponível do routing.json para o tipo e a complexidade. O Breno quer o modelo que faz bem pelo menor custo, sem nunca trocar qualidade por economia. Também: um revisor que só roda o build reescrevia um lock (Package.resolved) e a revisão aprovada falhava, e erros de serviço das CLIs ("dispatch failure") encerravam a execução.

## Decisão

- Perfil por agente em `models.json` (padrão embutido, exemplo em `examples/models.json`): nível 1 a 3 por tipo, custo por milhão de tokens de entrada e saída, unidade (dólar ou créditos) e velocidade. Sem dependência nova.
- Ordem da escolha do executor: nível exigido (complexidade) → menor custo → melhor histórico → mais rápido → sugestão do maestro → ordem do routing.json. A sugestão do maestro só desempata; quem decide o nível é a complexidade. Sem ninguém capaz, os sem perfil e só depois o mais forte abaixo do nível, com o motivo dizendo isso.
- Revisor: nível antes de família. Um revisor fraco de outra família deixa passar problema; um forte da mesma família ainda é outro agente.
- Custo comparável = 80% entrada e 20% saída por milhão de tokens. Só serve para ordenar; o passo 9 traz a estimativa por tarefa.
- Créditos do Kiro a US$ 0,02 (plano Pro, 1.000 créditos por US$ 20). Os créditos por milhão de tokens das variantes seguem os multiplicadores do Kiro (Auto 1x, Opus 2,2x, Sonnet 1,3x, Haiku 0,4x). São estimativas, editáveis em `models.json`.
- Kiro Auto nível 2 em tudo: o modelo varia por pedido, então não se promete nível 3.
- Histórico: aprovação = aprovado em qualquer rodada. Aprovar na rodada 1 desempata. Só falha do executor, aprovação e "sem aprovação" contam; falha do revisor, veredito inválido, cancelamento e resolução de conflito não dizem nada do executor.
- routing.json padrão virou lista de permissão larga (todos os Kiro e Gemini executam, todos os revisores numa regra). Um routing.json antigo, por complexidade, continua valendo: o perfil decide dentro dele.
- `ignoredPaths`: entrada com `/` é pasta de ferramenta (não conferida, não commitada); sem `/` é arquivo (lock). Arquivo mudado pelo revisor volta como estava e vira aviso, sem reprovar. Arquivos continuam nos commits, porque o lock é do projeto e o executor pode precisar mudá-lo.
- Erro de serviço da CLI: lista de padrões no núcleo, até 2 repetições da mesma chamada com 1 minuto de espera, sem rodada nova, com aviso na execução.

## Consequências

- O `settings.json` de quem já salvou a lista de caminhos ignorados fica com a lista antiga. "Restaurar padrão" em Ajustes traz os locks.
- Uma entrada sem `/` que era pasta (`tmp/cache`) agora é tratada como arquivo: o guard devolve e avisa em vez de ignorar, e ela entra nos commits. Para pasta, termine com `/`.
