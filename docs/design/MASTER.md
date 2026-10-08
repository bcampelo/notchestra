# Notchestra · sistema visual

Fonte única de cores, tipografia, espaçamento e movimento. Toda tela segue este arquivo. As telas de referência estão em `canvas/` (HTML, abra no navegador) e no canvas "Notchestra · Direção visual" do Breno no claude.ai.

## Teses

**Visual.** App moderno da Apple com detalhes de hardware só onde informam: LEDs de estado, medidores de atividade e rótulos em caixa alta pequena. Cada agente é um canal de mixer com sua cor. Base grafite no escuro e bege de console no claro. Um único acento âmbar para o que está vivo.

**Movimento.** Expressivo e rápido. Transições de 200 a 400 ms com springs de leve quique. Painéis crescem de onde foram chamados. Listas e rodadas entram em cascata. Hover com escala 1.02 e borda acesa. Medidores reagem à saída dos agentes como um VU. Toda animação é interrompível.

Proibido: animação em loop em coisa parada, confete, parallax, animação que atrase uma ação.

## Cores

### Superfícies

| Token | Escuro | Claro |
|---|---|---|
| `terminal` | `#0C0C0E` | `#1C1B19` (o terminal é sempre escuro) |
| `window` | `#111114` | `#F4F1EA` |
| `list` | `#131317` | `#EFEBE3` |
| `sidebar` | `#17171B` | `#EBE7DD` |
| `panel` | `#1D1D23` | `#FBFAF6` |
| `control` | `#26262D` | `#E2DDD1` |
| `hairline` | branco 6 a 8% | `#281E14` 9 a 12% |

Painéis levam um brilho interno de 1pt no topo (branco 4 a 5%) no escuro e sombra de 1 a 2pt no claro.

### Texto

| Token | Escuro | Claro |
|---|---|---|
| `text.primary` | `#ECECEF` | `#1A1A1C` |
| `text.secondary` | `#A1A1AA` | `#3A3833` |
| `text.tertiary` | `#8A8A94` | `#6B675F` |
| `text.label` | `#6E6E78` | `#8A867E` |

### Acento e estados

| Token | Valor | Uso |
|---|---|---|
| `accent` | `#F5A524` | Ativo, rodando, botão principal. Texto escuro `#1A1205` sobre ele |
| `accent.text.light` | `#A35F00` | Texto âmbar no tema claro |
| `success` | `#34C77B` (texto `#3FD487` escuro, `#1F8F55` claro) | Aprovado |
| `danger` | `#F0524F` (texto `#FF6B68` escuro, `#C2292E` claro) | Reprovado, falha |
| `idle` | `#5A5A63` | Parado, cancelado |

### Canais (agentes)

| Agente | Cor | Texto no claro |
|---|---|---|
| Kiro | `#8B7CF6` | `#5B48D6` |
| Claude | `#E8795A` | `#B84A28` |
| Gemini | `#4C9AFF` | `#1F6FD6` |
| Codex | `#3CCB9A` | `#14855E` |

A cor do canal aparece no LED, no medidor, no rótulo e na borda do card do agente ativo. Agente parado fica com LED apagado (`#3A3A42` escuro, `#CFC8B9` claro). A cor de cada agente deve ser configurável no agents.json (campo `color`), com estes valores como padrão.

## Tipografia

- Interface em SF Pro (fonte do sistema). Números, tempos, caminhos e terminal em SF Mono.
- Título de tela 24 a 26pt, peso bold, tracking -0.02em.
- Título de seção 17pt bold.
- Corpo 13 a 15pt, entrelinha 1.5.
- **Rótulo serigrafado** 10.5pt, semibold, caixa alta, tracking +0.14em, cor `text.label`. Usado em cabeçalhos de painel e nomes de canal (`KIRO · EXEC`).

## Espaço e forma

- Grid de 8pt. Padding de painel 14 a 18pt. Gap entre painéis 12 a 16pt.
- Raios. Controles 9 a 10pt, linhas e cards 12 a 14pt, painéis grandes 16pt, ilha 28 a 30pt.
- Pills de estado com raio total, ponto de 6pt e texto 11pt semibold em caixa alta.

## Componentes de hardware

- **LED.** Círculo de 7 a 8pt. Aceso tem brilho (`shadow` da própria cor, raio 8 a 12pt). Apagado não tem brilho.
- **Medidor de canal.** 4 a 8 segmentos de 4×12pt (vertical) ou barra de 3 a 4pt (horizontal). Sobe em 80 ms e desce em 600 ms, guiado pelas linhas por segundo do agente.
- **Barra de limite.** 3 a 4pt de altura, trilho `control`, preenchimento na cor do canal, valor em SF Mono à direita, horário de reset embaixo.
- **Pips de rodada.** 14×4pt por rodada na lista. Na linha do tempo, dois segmentos 26×6pt por rodada (executor e revisor).

## Movimento

| Nome | Spring (response · damping) | Uso |
|---|---|---|
| `entrada` | 0.35 · 0.80 | Painéis, folhas, ilha crescendo do notch |
| `resposta` | 0.25 · 1.00 | Hover, pressionar, seleção |
| `troca` | 0.30 · 0.90 | Trocar de execução (desliza na direção da navegação) |
| `cascata` | 30 ms entre itens | Listas, rodadas, critérios |

Com "Reduzir movimento" ligado, tudo vira fade de 150 ms e os medidores ficam estáticos.

## Mascote

O maestro tem a forma do notch (pílula grafite), olhos de LED âmbar, gravata borboleta e batuta. Nome a definir pelo Breno.

| Estado | Olhos | Batuta | Cor |
|---|---|---|---|
| Regendo (executor trabalha) | retângulos olhando para o lado | para cima | âmbar |
| Ouvindo (revisor avalia) | traços horizontais | abaixada | âmbar |
| Pedindo (autorização) | círculos grandes | erguida | âmbar com contorno |
| Bravo (aprovado) | arcos ^ ^ | bem alta | verde |
| Desafinou (reprovado ou falha) | traços caídos | caída | vermelho |

Implementar como `Shape`/`Canvas` do SwiftUI, sem imagem, para animar olhos e batuta. Enquanto rege, a batuta oscila no ritmo da saída do agente (não em loop fixo).

## Ilha no notch

Seis estados, todos no canvas `Notch.dc.html`. Compacta (mascote + LED à esquerda, medidor + `R2/3` à direita), expandida no hover, pedindo autorização (contorno âmbar), aprovado (contorno verde, some em 5 s), sem aprovação (contorno vermelho, fica até decidir) e parada com os limites.
