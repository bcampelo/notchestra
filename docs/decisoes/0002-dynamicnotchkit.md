# 0002 · DynamicNotchKit para a ilha

**Status** aceita (aplicada na Fase 2)

**Decisão** usar `MrKai77/DynamicNotchKit` no app para desenhar e animar a ilha no notch. Versão fixa **1.1.0** (`exactVersion` no `App/project.yml`, commit `cd0b3e5`, fev/2026), a mais recente na data.

**Motivo** resolve posicionamento no notch, fallback para Macs sem notch e animações. Escrever isso do zero tomaria tempo sem diferencial.

**O que foi conferido no código da 1.1.0**
- API usada: `DynamicNotch(hoverBehavior:style:expanded:compactLeading:compactTrailing:)`, `expand(on:)`, `compact(on:)`, `hide()`, `isHovering` (`@Published`, lido com `$isHovering.values`) e `transitionConfiguration` (`skipIntermediateHides: true` para ir direto de compacta a expandida).
- O conteúdo é avaliado uma vez no `init`. Por isso as views leem o `RunViewModel` (`@Observable`) e trocam de layout sozinhas.
- No estilo `notch` a lib pinta o fundo de preto para se fundir com o notch físico. No estilo `floating` (Mac sem notch) usa material nativo `.popover`. Não usamos `.ultraThinMaterial` no notch: material sobre o notch preto destoaria do hardware. No notch o conteúdo é forçado para o esquema escuro. Na ilha flutuante segue claro/escuro do sistema.
- No estilo `floating` não existe estado compacto (`compact()` esconde a janela). O app mostra o layout compacto dentro da janela expandida nesse caso.
- Dependência transitiva: `swift-docc-plugin` (só plugin de documentação, não entra no binário).

**Revisar se** a biblioteca parar de ser mantida ou limitar o visual que queremos.
