# Prompt 06 · Kiro · Fase 3.2 (terminais interativos)

Sessão nova com `kiro-cli chat --trust-all-tools`, repositório no `main` e limpo.

```
Vamos fazer a Fase 3.2 do Notchestra, terminais interativos dentro do app.

Leia AGENTS.md, .kiro/steering/, docs/ARQUITETURA.md, docs/ROADMAP.md (Fase 3.2), docs/decisoes/ e o fim de docs/PROGRESSO.md.

Objetivo. Hoje eu uso o Claude, o Kiro e o agy em abas do Terminal. Quero fazer isso dentro do Notchestra, com a mesma experiência de um terminal de verdade, e ligar esse trabalho manual ao review-loop.

Escopo
1. Dependência. Adicione o SwiftTerm (github.com/migueldeicaza/SwiftTerm) com versão fixa, só no app. Registre em docs/decisoes/0004-swiftterm.md. Leia a API da versão escolhida antes de usar (LocalProcessTerminalView). Não chute nomes.
2. Sessões. Na sidebar, uma seção "Sessões" com as abertas e um botão "Nova sessão". Nova sessão pede o agente (lista do agents.json, com um campo opcional `interactiveArguments` para o modo interativo, padrão sem argumentos) e a pasta (projetos recentes). Abre o executável do agente num pseudo-terminal real, com o PATH do login shell que o núcleo já resolve, na pasta escolhida.
3. Tela da sessão. Terminal ocupando o detalhe, com SF Mono, cores do tema escuro do terminal e cursor. Cabeçalho com agente (LED na cor do canal enquanto o processo vive), pasta, branch e tempo. Botões Reiniciar, Encerrar e "Mandar para revisão".
4. Mandar para revisão. Abre um painel com o diff atual da pasta (arquivos e +/-), a tarefa (texto livre, preenchido com o que eu digitar), critérios e o revisor. Ao confirmar, roda só o revisor uma vez (sem executor) contra as mudanças não commitadas ou contra os commits desde um commit base que eu escolho. Mostra o veredito no próprio painel. Isso pede um fluxo novo no núcleo, `review-once`, testável com os agentes falsos.
5. Devolver o feedback. Se o veredito reprovar, botão "Colar no terminal" que escreve o resumo e as issues formatadas no terminal da sessão, sem apertar Enter.
6. Vida útil. Fechar a janela não mata as sessões. Sair do app pergunta se encerra as sessões abertas. Processo que morre mostra o código de saída e um botão Reiniciar.

Regras
- Lógica testável no NotchestraCore (sessão como modelo, review-once, formatação do feedback). A UI só desenha e encaminha.
- Nada de visual novo nesta fase. A identidade visual é a Fase 3.4. Use o que já existe.
- Um commit por item. scripts/test.sh e scripts/build-app.sh verdes a cada passo. Snapshots em docs/screens/fase-3-2/.
- Se algum teste automático de interação travar por mais de 15 minutos, desista dele, anote como não verificado e siga.

Ao final, atualize docs/PROGRESSO.md com o que eu preciso conferir na tela.
```
