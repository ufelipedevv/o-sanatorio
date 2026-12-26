# O SANATÓRIO — Não Olhe Para Trás (Godot)

Jogo de terror 3D em primeira pessoa, refeito do zero no **Godot 4.3** a pedido do Felipe,
depois que a versão em artefato web ficou com animações travadas, jumpscare ruim e
cutscenes incompreensíveis. Publicado na web (GitHub Pages, export single-thread).
O mesmo código está configurado para gerar **APK Android no futuro** (preset pronto),
sem fork — agora a entrega é só web.

## Como jogar
- **Celular (horizontal):** joystick esquerdo anda, arrastar na direita olha,
  botões MÃO (interagir/esconder), CORRER, AGACHAR, LUZ (lanterna), pausa.
- **PC:** WASD + mouse, Shift corre, C/Ctrl agacha, E interage, F lanterna, Esc pausa.
- **Ele caça por luz e som** (v0.9, pedido do Felipe — olhar não congela
  mais): lanterna acesa chama ele de longe, correr chama, apagar a
  lanterna + agachar + ficar quieto faz ele perder o rastro. Ele patrulha
  **cantarolando** a melodia da caixinha; se parar e errar a nota, percebeu
  algo; se o cantarolar **parar**, ele está caçando. A lanterna pisca
  quando ele está perto.
  Ache 3 fusíveis → religue o painel na Sala de Energia → pegue a chave na
  Enfermaria → fuja pelo elevador... que erra o andar e desce pro
  **Capítulo 2: O Andar de Baixo** (subsolo de tratamento: Tratamento,
  Arquivo Morto, Lavanderia, Capela, Quarto 33, corredor alagado e escada
  de serviço, com **dois finais** — fuga ou libertação). Dá pra começar
  direto no capítulo 2 pelo menu. História só em cutscenes (com botão Pular).

## Equipe fixa do jogo (subagentes)
| Papel | Responsabilidade |
|---|---|
| Programador Godot | gameplay, IA do monstro, sistemas, saves/checkpoints |
| Artista de Cenário | level design, iluminação, props, atmosfera |
| Animador | animação do monstro, cutscenes, jumpscare |
| Áudio | ambiente, efeitos, batimento, sustos (tudo sintetizado em `scripts/audio.gd`) |
| Otimizador | performance no moto g05, qualidade adaptativa, tamanho do export |
| Game Tester | avaliação crítica independente, relatório direto pro Felipe, sem passar pano |
| Muse do Stanley (consultor) | consultor de código Godot e história/roteiro das cutscenes; contribuições chegam em texto pela conversa da conexão e a equipe integra — ele não edita o mesmo projeto ao mesmo tempo |
| Antigravity (programador) | entrou pra equipe em 25/12/2026 focado em performance/FPS numa branch separada; quem revisa, junta e publica é o Muse |

## Estrutura (escalável)
```
scripts/main.gd       gerenciador: menu, atos, objetivos, jumpscare, qualidade
scripts/world.gd      cenário procedural + itens + grafo de navegação da IA
scripts/player.gd     primeira pessoa, lanterna/pilha, touch + desktop
scripts/monster.gd    IA + animação (riggada se houver, senão por código)
scripts/cutscenes.gd  cutscenes dirigidas por dados (planos + legendas)
scripts/hud.gd        menu/HUD/touch/morte/pausa/FPS
scripts/audio.gd      áudio 100% sintetizado, sem arquivos
assets/modelos/       GLBs (monstro + props substituíveis)
scenes/main.tscn      cena principal (monta tudo por código)
```
Capítulo 2 = novas salas em `world.gd`, novas cenas em `cutscenes.gd`, novos atos em `main.gd`.

## Modelos 3D (Meshy / Tripo)
O Felipe gera modelos no **Meshy** e no **Tripo 3D** a partir de imagens de referência
(`~/workspace/jogo-terror/modelos-referencia/`).

- **Monstro (v0.8.1):** `assets/modelos/monstro-esqueleto.glb` — asset
  **"Skeleton Zombie", de Blaine Ritz / Winged Relay Asset Studio**
  (fonte: https://ritzman99.itch.io/free-skeleton-zombie, baixado em
  25/12/2026). Licença do asset: uso livre em jogos comerciais e não
  comerciais, com modificação, crédito apreciado mas opcional; proibido
  revender/redistribuir o asset sozinho. Esqueleto pálido curvado de
  roupas rasgadas, **com rig (21 ossos) e animações**
  (ZombieWalk/ZombieRun/ZombieSwipe/ZombieBite), 14,6k triângulos,
  texturas 1024 em JPEG, GLB de 1,8MB sem decoder; animações mapeadas
  por estado da IA com velocidade casada com o deslocamento, material
  dessaturado pra combinar com o terror hospitalar. O Felipe rejeitou
  o "Demon" estilizado do Quaternius da v0.8 ("que monstro feio");
  **Demon e Meshy ficaram guardados** em `assets/modelos/reserva/`
  (fora do export) pra voltar trocando o MODEL_PATH se ele quiser.
  Se um dia vier o Paciente 33 riggado do Meshy/Tripo, o slot é o mesmo.
- **Props substituíveis:** coloque o GLB na pasta com o nome certo e reexporte;
  o jogo usa ele no lugar do prop procedural, já escalado:
  - `assets/modelos/cama.glb` — cama hospitalar enferrujada
  - `assets/modelos/cadeira_rodas.glb` — cadeira de rodas antiga
  - `assets/modelos/gavetas_morgue.glb` — gavetas do morgue
  - `assets/modelos/mesa_cirurgia.glb` — mesa de cirurgia com luminária
  - Dica: gere, baixe em GLB, otimize pra poucos MB / dezenas de milhares de
    triângulos (modelo pesado trava no moto g05) e coloque no Drive que a gente integra.

## Publicação web (GitHub Pages)
Push na `main` → GitHub Actions baixa Godot 4.3 + templates, decodifica os
`*.glb.b64` (binário não entra pelo conector), importa, exporta Web single-thread
e publica no Pages. URL: https://ufelipedevv.github.io/o-sanatorio/

## APK Android (futuro, já configurado)
Preset "Android" pronto em `export_presets.cfg`: app **O SANATÓRIO**, pacote
`com.ufelipedevv.osanatorio`, arm64, landscape (orientação em `project.godot`),
renderer Compatibility, permissões mínimas (nenhuma), controles touch já no jogo.
Pra gerar: instalar templates Android + SDK, configurar a keystore de debug/release
no editor (Editor Settings → Export → Android) e exportar o preset. **Não gerado
nesta entrega, a pedido do Felipe.**

## Qualidade / performance
Renderer Compatibility, qualidade Automático/Alto/Médio/Baixo (resolução 3D,
sombra da lanterna, partículas de poeira, névoa). Automático mede o FPS e ajusta
sozinho. Contador de FPS opcional no menu de pausa.

## Changelog / builds intermediárias
O Felipe pediu builds jogáveis por versão, sem esperar o jogo inteiro:
- **v0.1** — cenário + controles (corredor, salas, joystick/teclado, lanterna)
- **v0.2** — monstro/IA (modelo Meshy, congela encarado, corre de costas, armários)
- **v0.3** — cutscenes + jumpscare + atos/objetivos + qualidade adaptativa
- **v0.3.1** — correção urgente: botões respondem ao toque no celular
  (`emulate_mouse_from_touch` ligado; labels/barras não bloqueiam toque;
  toque nos botões não vira joystick/olhar) + botão Tela cheia no menu
- **v0.3.2** — tocar em JOGAR entra em tela cheia de verdade (esconde a barra
  do navegador) e trava a orientação em horizontal quando o navegador permite
  (`screen.orientation.lock('landscape')`, com fallback silencioso); botão
  Tela cheia do menu faz o mesmo; HTML com anti-cache pra não ficar preso em
  versão velha
- **v0.3.3** — só horizontal, regra do Felipe: com o celular em pé, o jogo
  inteiro gira 90° no shell HTML e preenche a tela deitado, sem ele precisar
  girar o aparelho, sem faixas pretas e sem tela pedindo pra girar; toques,
  botões e joystick acompanham a rotação (coordenadas traduzidas no shell);
  tela cheia sem barra do navegador continua
- **v0.3.4** — correção do layout em retrato sem tela cheia: o canvas
  girado agora é dimensionado e centrado pela área realmente visível da
  página (`visualViewport`, já descontando a barra do navegador), sem
  corte e sem metade preta; recalcula em resize/orientação/fullscreen
- **v0.3.5** — só horizontal em TODAS as telas e momentos: trava de
  rotação já no CSS do shell (canvas, carregamento e avisos nascem
  deitados desde o primeiro desenho, antes do JavaScript), sem piscar
  em vertical ao abrir, girar o aparelho ou entrar/sair da tela cheia
- **v0.4** — os 4 modelos 3D do Felipe integrados e otimizados (cama,
  cadeira de rodas, armário de gavetas, mesa de autópsia; 26,7MB → 2,2MB);
  animação do monstro por código com peso (passo casado com o deslocamento,
  respiração, tremor, cabeça seguindo o jogador), passos/respiração
  posicionais, grito de jumpscare refeito, visão pelas frestas do armário
  + graça ao sair, seta de objetivo discreta/opcional, cutscenes com tempo
  de leitura e letterbox, MultiMesh na geometria repetida, sangue/papel de
  borda irregular
- **v0.5** — correções do relatório do Game Tester: elevador entrável e
  jogo zerável de ponta a ponta, colisão das camas/props GLB nos lugares
  certos, monstro anti-travamento e só caça após a apresentação, checkpoint
  na chave + save persistente com Continuar, jumpscare encarando a câmera,
  pilha com reserva que ainda congela, audição sem telepatia, interação com
  linha de visão, cutscenes ~30% mais curtas, pausa completa com volume
- **v0.6** — feedback do Felipe na v0.5 (30 FPS caindo pra 28, gráficos
  ruins, cutscenes "ruinzinhas"): passe visual completo (texturas
  procedurais por superfície com mipmaps, azulejo, piso xadrez, portas,
  cartazes, luz por sala; draw calls do corredor 113 → 72, mesmo nº de
  luzes reais), cutscenes redirigidas (enquadramento, luz por plano,
  ritmo mais curto, Paciente 33 de frente) e **mudança pedida pelo
  Felipe: removida a rotação de 90°** — com o celular em pé aparece a
  tela "Vire o celular" (ícone animado) e o jogo pausa sem perder
  estado; deitado, some sozinha e joga em tela cheia sem barra do
  navegador. Isso substitui a regra dos 90° só neste jogo web.
- **v0.6.1** — elevador corrigido de verdade (o Felipe ficou preso no
  "chamar elevador" na v0.5: o prompt do item era reescrito a cada
  frame e apagava qualquer resposta — "sem energia", "precisa da
  chave", "abriu, entre!"). Agora o elevador tem etapas claras
  (Chamar → Aguarde… → Entre no elevador!), mensagens com prioridade
  que não são apagadas, área de toque generosa sem precisar mirar no
  botão lateral, e o prompt "chamar" some pra sempre depois de abrir.
  Qualidade Automática em 5 degraus finos reagindo antes de cair
  abaixo de 30 FPS (janela curta + média móvel, cooldown pra não
  piscar). Game over corrigido: depois do jumpscare a tela ficava
  preta travada (o fade opaco cobria o painel de morte) — agora
  aparece "VOCÊ MORREU" com Continuar do checkpoint / Voltar ao
  menu, sem tela preta em nenhum caminho; monstro pega quem anda de
  costas (caça não volta mais pro nó de navegação atrás dele).
  Teste de integração cobre elevador pelo toque no MÃO e o fluxo de
  morte completo.
- **v0.7** — expansão do capítulo 1: **Ala Infantil** aberta no bolsão
  norte do corredor (porta entre o Quarto 102 e a Enfermaria), com
  caminhas, cavalinho de balanço, desenhos na parede, armário pra se
  esconder e pilha. Segredo opcional: a **caixinha de música** — pegar
  destrava cutscene extra de história e enche a pilha, mas a música
  chama o monstro pra porta da ala. Primeira entrada na ala tem susto
  sonoro (a caixinha toca sozinha). Área leve (MultiMesh, materiais
  existentes, 1 luz fraca piscante) pra não piorar o FPS; o
  Antigravity cuida da performance numa branch separada.
  Planejamento do capítulo 2 em `CAPITULO-2-PLANEJAMENTO.md`.
- **v0.7.1** — botões redesenhados (feedback do Felipe vendo os
  screenshots: "tão feios"): HUD touch com círculos translúcidos
  escuros, borda fina clara, ícone + rótulo, estado ativo aceso nos
  toggles CORRER/AGACHAR/LUZ, feedback vermelho ao tocar, MÃO maior
  pro polegar e sem sobreposição; joystick circular de verdade (era
  quadrado); botões de menu/morte/pausa/fim com o mesmo visual
  profissional de terror. Posições e funções mantidas.
- **v0.8** — pedidos do Felipe: **monstro com rig de verdade** (asset
  CC0 do Quaternius, ver seção Modelos 3D; idle/andar/correr/ataque
  por estado, sem deslizar, jumpscare com Punch, modelo Meshy guardado
  na reserva pra voltar se ele não aprovar o visual), **menu
  redesenhado** (título forte com sombra vermelha, fio vermelho, como
  jogar expansível, monstro em Idle ao fundo com luz piscando sutil) e
  **músicas e sons**: trilha tensa de menu e tensão musical que sobe
  com a caça/proximidade e acalma quando ele some, tudo sintetizado
  por código (sem arquivos nem licença de terceiros), som de toque nos
  botões, volume/mudo na pausa pelo botão Volume. Download não cresce:
  o GLB novo (540KB) substitui o antigo (2,5MB) no export.
- **v0.8.1** — o Felipe rejeitou o Demon estilizado da v0.8 ("que
  monstro feio") e pediu outro asset mais assustador: monstro trocado
  pelo **Skeleton Zombie** (esqueleto pálido curvado, rig + animações
  de andar/correr/atacar, ver seção Modelos 3D), material dessaturado
  pro clima hospitalar, jumpscare com ZombieSwipe, parado/congelado
  com balanço lento + tremor. Demon e Meshy guardados na reserva.
- **v0.8.2** — auditoria sênior de level design e UI pedida pelo Felipe
  (documento completo em `AUDITORIA-LEVEL-UI.md`), só cirurgia sem
  refazer nada: HUD contextual (objetivo desbota, itens só ao mudar,
  barras finas só quando importam, sem rótulo "Lanterna"), textos
  secos de 1–4 palavras, botões de placa esmaltada (verde-azulejo
  escuro, borda osso, canto quase reto; vermelho só alerta), portas
  em ângulos diferentes por sala, simetria do corredor quebrada
  (cadeiras/macas fora do par, maca leste vira gargalo, cartazes
  tortos, papéis agrupados perto de portas, sangue alongado, gaveta
  do morgue fora do centro, geradores assimétricos, Ala Infantil
  dessaturada), brilho/flutuação de item reduzidos e, ao religar a
  energia, a luz do centro do corredor volta fraca e piscando.
  Custo de performance zero: nenhuma luz/textura nova.
- **v0.8.3** — feedback do Felipe no moto g05, três frentes:
  (1) **preso na Ala Infantil**: o monstro chamado pela caixinha
  nascia na porta e congelado virava parede viva — jogador e monstro
  agora colidem só com o cenário (camadas separadas, captura segue
  por distância), o monstro nasce ao lado da porta com graça curta;
  (2) **pular cutscene deixava tudo preto**: o tween de fade do
  encerramento continuava rodando depois do pulo e cobria a tela —
  fade novo mata o anterior e o fim da cutscene nunca devolve o
  controle com fade pendente; (3) **"parecido com Minecraft"**:
  contraste do xadrez/azulejo/forro derrubado (sem grade dura),
  chanfros 45° nas molduras, cantos de batente arredondados,
  cabos caídos
  em curva, placas de forro caídas, entulho inclinado, brinquedos
  tombados e ambiente dessaturado com névoa de profundidade.
  Tudo MultiMesh, nenhuma luz nova.
- **v0.9.0** — **Capítulo 2: O Andar de Baixo** jogável de ponta a ponta
  (subsolo completo: saguão, Tratamento com aparelho de choque, Arquivo
  Morto, Lavanderia com bomba e vapor, Capela com vitral quebrado,
  Quarto 33, corredor alagado que drena, escada de serviço; 7 cutscenes
  novas; dois finais pela escolha jogável de deixar ou não a caixinha na
  cama dele; botão Capítulo 2 no menu; save v2 com capítulo/ato, save do
  cap.1 continua válido) + **mecânica nova pedida pelo Felipe**: olhar
  NÃO congela mais — ele caça por luz e som (patrulha cantarolando,
  suspeita erra a nota, caça em silêncio, busca e desiste se você quebrar
  a visão no escuro quieto; lanterna pisca com ele perto) no jogo inteiro
  + elevação visual/sonora: pós leve de cinema (vinheta/grão adaptativo),
  escuro de verdade no subsolo com luz de emergência, cantarolar
  posicional, goteira, passo molhado denunciando na água, menu pôster.
  Decisão da chave: no Tratamento só o **chaveiro vazio** (a chave foi
  levada pro Quarto 33, onde ela está). 8 luzes reais no subsolo,
  geometria MultiMesh, nenhuma textura nova.
- **v0.9.1** — pedido do Felipe ("tire os bugs e otimize igual aqueles
  jogos que quando você não olha pra coisa ela não existe mais"):
  **culling** (occlusion culling com occluders nas paredes + MultiMesh
  fatiado por região — o outro capítulo e o que está atrás da
  câmera/parede não são desenhados) + **carregamento**: pacote do jogo
  de 16,0MB pra ~4,6MB (texturas lossy, resíduo de modelo antigo fora;
  o motor wasm de 35MB é o piso do Godot web) com barra de progresso
  com % e MB reais. **Monstro novo do Felipe** (scary_monster.glb do
  Drive, rig Mixamo, otimizado de 14MB pra 1,2MB) com animação
  procedural nos ossos: cabeça torta com snap, mandíbula, braços
  arrastando fora de ritmo, passo quebrado claudicando. **Jumpscare
  cru**: corte seco, silêncio, rosto já na cara, grito distorcido sem
  música, sacudida quantizada ~12fps, lanterna morrendo.
  *(build atual, versão visível no menu)*
- **v1.0** — completa: modelo riggado quando o Felipe conseguir gerar,
  performance comprovada no moto g05
Cada build publica no mesmo link do GitHub Pages, atualizando a versão no menu.

## Otimização — culling + carregamento (frente v0.9.1)

- **Culling**: `rendering/occlusion_culling/use_occlusion_culling=true`;
  paredes sólidas ≥2m ganham `OccluderInstance3D`/`BoxOccluder3D`
  recuado 2–3cm por face (nunca esconde nada visível). O MultiMesh do
  `world.gd` deixou de ser 1 lote por material cobrindo os dois
  capítulos (AABB gigante = nada era cortado) e passou a ser fatiado
  por região (capítulo × faixa de ~13m × corredor/salas; fila pequena
  só por capítulo): 206 regiões, mesmas 2.155 instâncias,
  `visibility_range_end=42` corta o outro capítulo. Props GLB com
  `visibility_range_end=36`. Luzes secundárias já não projetavam
  sombra (só a lanterna); explícito também nas vermelhas.
- **Carregamento**: texturas dos GLBs estavam importadas em *lossless*
  (JPG de 121KB virava ctex de 947KB). Agora *lossy* q0.8–0.9 (normal
  map q0.9; metallic-roughness do esqueleto limitado a 512). Resíduo
  `monstro_*.jpg`/`monstro-meshy-original_*.jpg` (9,0MB em ctex, sem
  referência) e o `monstro-esqueleto*` (substituído) saíram do export
  nos presets Web e Android. `.pck` local medido: 20.571.584 →
  4.700.144 bytes já incluindo o `scary-monster.glb` (cujas texturas
  também foram postas em lossy). O `index.wasm` (35,4MB) segue sendo
  o maior download; sem `content-encoding` no Pages, é ele que manda
  no tempo de primeira carga.
- **Shell**: barra de carregamento com % e MB reais (`onProgress`),
  tela "vire o celular" intacta.
