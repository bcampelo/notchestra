# 0005 · agy como revisor: `--dangerously-skip-permissions` em vez de allow list

Data: 2026-10-08 · agy 1.3.1

## Contexto

No modo headless (`agy -p`) qualquer ferramenta que pediria confirmação é recusada sem perguntar, e a resposta inteira sai vazia (`"response": ""`, `denied_actions`, aviso no stderr). Um revisor precisa pelo menos de `git status`, `git diff`, `git log` e `git show`. A correção a6e372e passou a rodar o agy com `--dangerously-skip-permissions`, que libera tudo, inclusive escrever no projeto.

A pergunta era se dá para liberar só leitura e esses comandos do git.

## O que foi testado

Repositório temporário com uma mudança não commitada, `~/.gemini/antigravity-cli/settings.json` com backup e restaurado byte a byte depois de cada teste.

1. `permissions.allow` com `command(git diff)`, `command(git status)`, `command(git log)` e `command(git show)`, sem a flag. O agy rodou os quatro comandos, leu o arquivo (leitura no workspace é liberada por padrão) e respondeu certo. Pedir para criar um arquivo foi recusado (`denied_actions: write_file`). A pasta não precisa estar em `trustedWorkspaces`.
2. Controle, sem a allow list e sem a flag: resposta vazia, `denied_actions: command`.
3. Allow list e um prompt que também pedia `touch probe.txt` e `git diff … | wc -l`: os comandos fora da lista foram recusados e a resposta inteira saiu vazia, sem o que o agy já tinha revisado.
4. Não há flag nem variável de ambiente para apontar outro settings.json ou passar regras por execução (`agy --help`, changelog, `strings` do binário). As regras ficam no settings.json global, em `~/.gemini/config/projects/` (por projeto do Antigravity, não por pasta) ou nas regras compartilhadas com o Antigravity. Pela [issue #548](https://github.com/google-antigravity/antigravity-cli/issues/548), versões antigas ignoravam a allow list no headless. Na 1.3.1 ela funciona.

## Decisão

O agents.json padrão mantém `--dangerously-skip-permissions` no agy, e a segurança vem da proteção do núcleo (`WorkspaceGuard`, em `docs/ARQUITETURA.md`). Se o revisor mexer no projeto, a revisão falha e as mudanças dele são desfeitas.

Motivos:
- A allow list só existe na config global do usuário. O Notchestra teria que editar um arquivo que também vale para o agy interativo, e o produto não mexe em config de agente sem pedir.
- Uma recusa zera a resposta. Revisores costumam querer rodar testes, `ls`, `cat` ou um pipe. Com a lista, isso deixa de ser uma revisão parcial e vira uma revisão perdida (`.reviewerFailed`, "answered with nothing").
- A lista não impede que o modelo tente sair dela, só faz a execução falhar. Já o `WorkspaceGuard` vale para qualquer revisor, inclusive os que ignoram o "Do not modify any files" do prompt.

## Para quem prefere a allow list

Funciona, com a troca descrita acima. Em `~/.gemini/antigravity-cli/settings.json`:

```json
"permissions": {
  "allow": ["command(git diff)", "command(git status)", "command(git log)", "command(git show)"]
}
```

e tire `--dangerously-skip-permissions` dos argumentos do agente `gemini` no agents.json. Se as revisões começarem a sair vazias, o aviso "comandos negados" no painel mostra o que faltou liberar.

## Rever quando

O agy ganhar flag de permissões por execução (algo como `--allowedTools` do Claude) ou parar de zerar a resposta quando recusa uma ferramenta.
