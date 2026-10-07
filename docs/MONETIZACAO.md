# Monetização

Ainda não é prioridade. A ordem é resolver o problema do Breno, depois validar interesse, e só então cobrar. Este documento serve para as decisões técnicas de agora não fecharem portas depois.

## Cenário

- Já existem apps de notch para agentes (CodeIsland, ClaudeNotch, MioIsland). Pelo que se vê, mostram status. Não orquestram agentes de fornecedores diferentes.
- Ferramentas de orquestração existentes são de terminal ou web. Nenhuma nativa de Mac com esse visual.
- O público que usa vários agentes ao mesmo tempo é técnico, pequeno e paga por ferramenta que economiza tempo.
- O Breno já tem audiência em vídeo. Isso reduz o custo de divulgação.

## Modelo recomendado · open core com versão Pro

**Grátis e open source (MIT)**
- Núcleo e CLI
- Review-loop entre dois agentes
- Ilha no notch com status
- Histórico básico

**Pro (licença paga, pagamento único com 1 ano de atualizações)**
- Fluxos avançados (plan-execute-review, dual-review, parallel-best-of)
- Editor visual de fluxos
- Agentes ilimitados e perfis por projeto
- Histórico completo com diff por rodada e busca
- Estimativa de custo e tempo por execução
- Fila de tarefas e agendamento

Preço inicial para testar. US$ 19 a 29 no lançamento, depois US$ 39. Renovação de atualizações opcional pela metade do preço.

Por que pagamento único. Dev rejeita assinatura em app local que não tem custo de servidor. E pagamento único combina com o público de Mac.

Plataforma de venda. Lemon Squeezy, Paddle ou Polar. Funcionam como merchant of record, cuidam de imposto internacional e geram chave de licença.

### Ponto de atenção do open core

Com o código aberto, qualquer um pode remover a checagem de licença. Duas saídas.
1. Aceitar. Quem paga está pagando pela conveniência do app assinado, atualizações e suporte. Funciona bem quando a comunidade gosta do projeto.
2. Manter os recursos Pro num módulo fechado, fora do repositório público. Dá mais controle, mas complica o build.

Recomendação. Começar com a opção 1. Separar o código Pro em pastas próprias desde a Fase 4, para que a opção 2 continue possível.

## Outras fontes de receita

- **Conteúdo**. Construir em público. Série de vídeos mostrando os agentes trabalhando no notch. Esse é o canal com maior chance de retorno rápido, porque gera audiência para tudo o resto.
- **GitHub Sponsors**. Receita pequena, mas ajuda a medir quem apoia o projeto.
- **Pacotes de fluxos**. Fluxos prontos por nicho (landing page, revisão de PR, testes, conteúdo de marketing). Pode ser parte do Pro ou vendido à parte.
- **Agência**. Usar o Notchestra internamente na agência e oferecer automação com agentes como serviço.
- **Versão para equipes** (bem mais tarde). Fluxos compartilhados, histórico do time e execução em servidor. Exige backend e muda o projeto de escala. Só considerar com demanda clara.

## Como validar antes de cobrar

1. Fase 2 pronta → gravar vídeo curto do notch funcionando.
2. Página simples com lista de espera e link para o GitHub.
3. Métricas para olhar. Inscritos na lista, estrelas no GitHub, issues abertas por gente de fora.
4. Se a lista passar de algumas centenas de pessoas, vale lançar o Pro.

## Custos

- Conta Apple Developer. US$ 99 por ano. Necessária para assinar e notarizar o app. Sem ela o macOS mostra aviso ao abrir. Só pagar quando for distribuir para outras pessoas.
- Domínio e página. Baixo.
- Taxa da plataforma de venda. Em torno de 5% por venda.

## Cuidados

- O app não revende acesso a modelos. Ele só chama CLIs que o usuário já instalou e paga. Isso evita problema com os termos de uso dos fornecedores.
- Não usar marcas de terceiros (Claude, ChatGPT, Kiro) no nome ou no ícone do app. Pode citá-las como integrações.
