# Auditoria de level design e UI — O SANATÓRIO (v0.8.1 → v0.8.2)

Direção sênior de level design e UI/UX, jogo em produção. Nada aqui propõe
mecânica, inimigo, sala ou reconstrução de mapa. Só cirurgia: props, luz,
som, gatilhos existentes, enquadramento, HUD, estilo e texto. Nomes de nós,
IDs, sinais e referências preservados.

## Contexto real (preenchido)

- **Visual/ambiente:** sanatório abandonado, texturas procedurais (reboco,
  azulejo verde, piso xadrez, forro infiltrado), props GLB do Felipe
  (camas, cadeira de rodas, gavetas, mesa de autópsia) + monstro esqueleto
  com rig aprovado pelo Felipe na v0.8.1.
- **Câmera/ritmo:** primeira pessoa, lento, sem combate; exploração e fuga.
  O monstro congela encarado com a lanterna e corre quando o jogador vira
  as costas. 3 atos, história só em cutscenes, Ala Infantil com segredo,
  elevador, game over com checkpoint, save.
- **Engine:** Godot 4.3, Compatibility, web (GitHub Pages), preset Android
  pronto sem APK. HUD touch (joystick + MÃO/CORRER/AGACHAR/LUZ/pausa),
  tela "Vire o celular" em pé, tela cheia deitado.
- **Travado, não muda:** geometria (corredor reto de 40 m, 7 salas),
  progressão (3 fusíveis → painel → chave → elevador), IA do monstro,
  cutscenes, controles, save/checkpoints.
- **Restrição dura:** 18 FPS medidos no moto g05 do Felipe. Nenhuma
  mudança pode adicionar luz real, draw call relevante ou textura nova.
  Tudo abaixo é reposicionamento, cor, intensidade e texto — custo zero
  ou negativo.
- **Proibido nesta cirurgia:** borda neon, glassmorphism, gradiente
  roxo/ciano, ícone sci-fi, fonte futurista, escuridão total escondendo
  cenário vazio, frase melodramática de terror.

## Diagnóstico em 6 linhas

1. O mapa é um corredor reto com salas espelhadas norte/sul. A simetria é
   o maior cheiro de "gerado": portas em pares, cartazes em pares,
   extintores nas duas pontas, macas e cadeiras em pares, luzes a cada
   8 m idênticas. O jogador decora o padrão em 1 minuto e para de olhar.
2. Sangue em círculo perfeito na parede e papéis cinza uniformes
   espalhados por sorteio no meio do corredor: decoração sem causa.
   Num hospital real, papel acumula perto de porta e balcão, não no
   centro da passagem.
3. Itens flutuando e girando com brilho forte (fusível, chave) são
   linguagem de jogo mobile genérico, não de terror. O olho vai neles,
   não no corredor.
4. HUD conta a mesma coisa três vezes: "Objetivo: Encontre os 3 fusíveis
   (0/3)" + seta + "Fusíveis: 0/3", tudo permanente, mais duas barras
   coloridas (amarela/verde) e o rótulo "Lanterna". É painel de
   aplicativo, não interface de terror.
5. Menu com botões largos arredondados translúcidos e linha de versão em
   amarelo propaganda ("monstro de terror de verdade") é cara de template.
6. O que já está certo e não se mexe: placas de sala legíveis, relógio
   parado no centro, gaveta do morgue aberta com lençol, cortina da
   enfermaria, cavalinho da Ala Infantil, luz com cor por sala, visão
   pelas frestas do armário, prompts do elevador por etapa.

---

## Maior impacto, menor esforço (ordem de aplicação)

| # | Mudança | Esforço | Motivo em 1 frase |
|---|---|---|---|
| 1 | HUD contextual: objetivo sem prefixo e desvanecendo, itens só ao mudar, barras finas e só quando importam, sem rótulo "Lanterna" | [Rápido: < 30 min] | Remove a cara de aplicativo sem tirar informação nenhuma |
| 2 | Textos secos de 1–4 palavras em objetivo, prompts, mensagens, menu, pausa e morte | [Rápido: < 30 min] | Frase longa e melodramática é o clichê mais barato de cortar |
| 3 | Botões viram placa esmaltada: canto quase reto, fundo opaco verde-escuro, borda osso fina; vermelho só no toque/alerta | [Rápido: < 30 min] | Arredondado translúcido = template mobile |
| 4 | Sangue alongado e papéis agrupados perto de portas/paredes, menos no centro | [Rápido: < 30 min] | Decoração com causa lê como lugar real |
| 5 | Folhas de porta em ângulos diferentes por sala (uma bem aberta, outra quase fechada) | [Rápido: < 30 min] | Quebra o espelhamento sem tocar na geometria |
| 6 | Props fora do par: cadeiras de rodas e macas em ângulos/posições assimétricos | [Rápido: < 30 min] | Par simétrico é assinatura de cenário gerado |
| 7 | Brilho de item reduzido, flutuação e giro quase parados | [Rápido: < 30 min] | Item de terror se acha olhando, não pelo neon |
| 8 | Luz do corredor com intensidade variada por trecho; centro morre ao religar a energia | [Rápido: < 30 min] | Respiro e ponto cego com a luz que já existe |
| 9 | Cartazes em alturas e inclinações diferentes, um caído a mais, um removido | [Rápido: < 30 min] | Parede de hospital não é galeria alinhada |
| 10 | Seta de objetivo menor, cor osso, some mais cedo | [Rápido: < 30 min] | GPS de shopping mata o medo de se perder |

Itens 1–10 aplicados na v0.8.2. O restante está classificado abaixo.

---

## Parte 1 — Cirurgia de level design, sala por sala

Regra geral: um landmark por área, reaproveitando prop existente. O
jogador se orienta por "a sala do relógio", "a gaveta aberta", não pela
seta. Sightline principal é o corredor: quem quebra a linha reta de
40 m são as macas e cadeiras — hoje elas estão encostadas e em pares,
não quebram nada.

### Corredor (a espinha do jogo)

- **Genérico:** simetria total. Luzes idênticas a cada 8 m, vigas a cada
  4 m, cartazes espelhados, extintores nas duas pontas, armários em
  pares, sangue em círculo, papel sorteado no meio.
- **Landmarks que já existem, destacar:** relógio parado no centro
  (x=0, norte) é o marco do meio; placa SAÍDA + luz vermelha no oeste;
  elevador + luz vermelha no leste. Não criar marco novo: apagar o
  resto ao redor deles.
- [Rápido: < 30 min] Papéis: sair do centro, agrupar em 4 montes perto
  de portas (101, energia, enfermaria, morgue) e encostados na parede.
  Papel no meio da passagem só onde houve arrasto: perto da maca leste.
- [Rápido: < 30 min] Sangue na parede: alongar na vertical (escorrido),
  reduzir opacidade aparente pela escala, tirar o círculo perfeito de
  x=-3. Mancha redonda é carimbo.
- [Rápido: < 30 min] Maca leste (x=12,5) girada ~10° invadindo 0,4 m da
  passagem: cria gargalo visual e ponto cego curto antes do elevador,
  sem fechar rota nem navegação. Maca oeste encostada de vez na parede.
- [Rápido: < 30 min] Cadeira de rodas leste virada de frente pra parede
  (quem sentava olhava pra parede), oeste torta no meio do nada perto
  do Quarto 102. Par desfeito.
- [Rápido: < 30 min] Cartazes: alturas variadas (±0,15 m), inclinação
  de 2–5° em dois deles, remover o `poster_cross` de x=13,5 (terceiro
  igual no mesmo lado) e deixar só o caído no chão ali perto.
- [Rápido: < 30 min] Luz: intensidades 0,95 / 1,05 / 0,90 / 1,05 / 0,95
  de oeste a leste. Trecho do relógio (x=0) é o respiro; trechos
  x=-8 e x=8 já piscam e viram ponto cego relativo.
- [Rápido: < 30 min] **Alteração sutil em trecho revisitado:** ao
  religar a energia (gatilho `set_power` existente), a luz do centro
  (x=0, a do relógio) volta fraca e piscando — o respiro do meio do
  corredor deixa de existir na volta pra Enfermaria. Nenhum sistema
  novo: é a mesma luz, com energia menor e flicker ligado.
- [Médio: 1–2 h] Som posicional de goteira perto do tubo com válvula
  (x=4, sul) e rangido de maca ao passar do gargalo leste, usando os
  players existentes de `audio.gd`. Marco sonoro por trecho.
- [Médio: 1–2 h] Uma folha de porta do corredor (Quarto 103) fecha
  sozinha com som quando o jogador volta do morgue com o fusível
  (gatilho de proximidade existente da Ala Infantil como modelo).
  Não tranca, só fecha: na volta, a sala conhecida está diferente.

### Quarto 101 (início)

- **Genérico:** duas camas paralelas iguais, mesa e criado-mudo
  alinhados na parede do fundo. É o primeiro quarto que o jogador vê:
  se ele lê "quarto de jogo", o resto inteiro lê assim.
- **Landmark:** cama com sangue (já existe). É ela que conta que algo
  aconteceu aqui — destacar, não adicionar.
- [Rápido: < 30 min] Cama limpa girada 4° pra fora da parede, criado-
  mudo afastado da mesa (hoje os dois disputam o mesmo canto).
- [Rápido: < 30 min] Porta do 101 quase fechada (ângulo menor de
  todas): o jogador sai empurrando com o olho, e o corredor aparece
  em fatia antes de aparecer inteiro.
- [Médio: 1–2 h] Luz da janela (noite azulada) como única fonte
  aparente antes da energia: baixar a luz de teto do 101 e deixar a
  janela mandar no enquadramento inicial.

### Quarto 102

- **Genérico:** três camas, uma atravessada no meio sem motivo — lê
  como obstáculo de level design, não como quarto.
- **Landmark:** suporte de soro (IV) ao lado da cama do fundo.
- [Rápido: < 30 min] Cama atravessada girada mais 10° e encostada na
  parede leste: vira cama empurrada pra abrir espaço, não barreira.
  O fusível continua nela, agora achado por olhar, não por tropeçar.
- [Rápido: < 30 min] Porta bem aberta (ângulo maior): contraste com
  o 101, o jogador aprende que ângulo de porta varia e passa a ler
  porta como informação.

### Quarto 103

- **Genérico:** espelho do 101 (camas no fundo, mesa, criado-mudo,
  soro). Quem jogou o 101 já viu o 103.
- **Landmark:** armário dentro da sala, perto da porta — único quarto
  com esconderijo interno. É a sala de se esconder, não de loot.
- [Rápido: < 30 min] Inverter o peso: cama com sangue perto da porta
  (primeira coisa vista), cama limpa no fundo. Entrar no 103 vira
  decisão, não rotina.
- [Médio: 1–2 h] Porta que fecha sozinha na volta (item do corredor)
  é aqui: o armário interno ganha função na mesma hora.

### Enfermaria

- **Genérico:** cortina, duas camas, mesas e prateleira alinhados;
  a chave brilhando na mesa do fundo entrega o objetivo de longe.
- **Landmark:** cortina de leito. Atrás dela é o único lugar do jogo
  que o jogador não vê da porta — usar isso.
- [Rápido: < 30 min] Brilho da chave reduzido (item 7 da lista): ela
  se acha chegando perto da mesa, não da porta.
- [Rápido: < 30 min] Cama com sangue girada 8°, bandeja de frascos
  fora do centro da mesa lateral.
- [Médio: 1–2 h] Cortina entreaberta de um lado só (hoje é parede
  reta): sightline parcial pra cama de trás, o jogador escolhe
  contornar pela esquerda ou pela direita sem saber o que tem atrás.

### Morgue

- **Genérico:** parede de gavetas perfeitamente regular (6×3) com uma
  aberta exatamente no meio — simetria de vitrine.
- **Landmark:** a gaveta aberta com lençol. Já é o melhor prop da sala.
- [Rápido: < 30 min] Gaveta aberta fora do centro: mover o vão pra
  coluna 4, fileira de baixo, e abrir uma segunda gaveta só 15 cm na
  coluna 1. Regularidade quebrada com o mesmo banco.
- [Rápido: < 30 min] Mesa de autópsia do fundo girada 6°, ralo fora
  do eixo das mesas.
- [Médio: 1–2 h] Luz fria do morgue com queda mais forte (attenuation
  maior): fundo da sala legível, cantos não. Sem luz nova.

### Sala de Energia

- **Genérico:** dois geradores idênticos lado a lado, painel na parede
  oposta à porta — o jogador entra, lê tudo em 2 segundos, sai.
- **Landmark:** painel de fusíveis com faixa zebrada no chão. Já manda
  na sala; o problema é o resto competir.
- [Rápido: < 30 min] Um gerador 0,3 m mais pra frente que o outro e
  girado 3°: manutenção interrompida, não showroom.
- [Rápido: < 30 min] Ao religar, luz sódio da sala sobe e a do centro
  do corredor morre (alteração sutil acima): a sala vira o respiro
  novo, o corredor perde o dele. Troca de função sem mapa novo.

### Ala Infantil

- **Genérico:** é a sala mais bem resolvida; o risco é o excesso de
  "fofo sinistro" (blocos coloridos saturados, tapete vermelho vivo).
- **Landmark:** cavalinho de balanço. Não mexer na posição.
- [Rápido: < 30 min] Dessaturar blocos e tapete usando materiais já
  existentes mais apagados (madeira, papel, vermelho escuro): brinquedo
  velho não tem cor de loja.
- [Rápido: < 30 min] Um desenho caído no chão perto da porta, os da
  parede em alturas irregulares de verdade (hoje alternam 2 alturas).
- [Médio: 1–2 h] Cavalinho balança 2 ciclos quando o jogador pega a
  caixinha (animação de rotação no nó existente, gatilho existente).
  Susto sem jumpscare, sem som novo.

### Elevador

- **Genérico:** cabine de metal lisa com luz vermelha genérica; o
  momento final merece leitura instantânea: "é aqui, entra".
- **Landmark:** indicador vermelho sobre a porta, visível do corredor
  inteiro. Já funciona como farol do objetivo final.
- [Rápido: < 30 min] Indicador apaga com a energia desligada e acende
  osso quente com ela ligada (material já trocado em `set_power`):
  estado do elevador legível de longe, sem prompt.
- [Rápido: < 30 min] Prompt seco por etapa (Parte 2): "Chamar
  elevador" → "Aguarde…" → "Entrar". A etapa já existe; só o texto
  encolhe.
- [Médio: 1–2 h] Dentro da cabine, luz de teto acende só com a porta
  aberta (emissivo existente): entrar é sair do escuro, não entrar
  nele. Inverte o clichê e fecha o capítulo com respiro.

---

## Parte 2 — Cirurgia de UI

### O que ocultar sem quebrar lógica

Nada é removido do código; só deixa de ser permanente na tela. Todos os
nós, sinais e referências continuam existindo.

- [Rápido: < 30 min] **Itens** ("Fusíveis: 0/3 | Chave | Segredo"):
  aparece ao mudar, some em 5 s. A informação mora no objetivo e no
  mundo; o contador permanente é planilha.
- [Rápido: < 30 min] **Objetivo:** sem o prefixo "Objetivo:", fonte
  menor, desbota pra 35% após 6 s e volta ao mudar. Quem sabe o que
  fazer não precisa ler de novo a cada segundo.
- [Rápido: < 30 min] **Barra de pilha:** só aparece abaixo de 45%.
  Acima disso, a lanterna acesa já diz que tem pilha; abaixo, a barra
  vira aviso. O rótulo "Lanterna" some de vez (nó mantido, oculto).
- [Rápido: < 30 min] **Barra de fôlego:** só aparece abaixo de 99%.
  Parado ou andando, ela não existe; correndo, ela é o limite.
- [Rápido: < 30 min] **Seta:** menor, cor osso, some a 6 m do alvo
  (hoje 3 m). Continua desligável na pausa.
- [Rápido: < 30 min] **Mira (crosshair):** menor e mais fraca. Não há
  tiro; ela só marca o centro pra encarar o monstro.
- [Rápido: < 30 min] **Joystick:** sem cruzeta, base e botão mais
  transparentes. Ele aparece sob o polegar; não precisa desenhar alvo.
- [Médio: 1–2 h] **Botões touch contextuais:** MÃO só acende (opacidade
  cheia) quando há interagível perto; LUZ/CORRER/AGACHAR em 40% fora
  de uso. Exige ligar o estado que `main.gd` já calcula (`near_item`)
  ao HUD — sem sistema novo, mas é fiação, por isso médio.
- [Médio: 1–2 h] **Objetivo só na pausa e ao mudar de ato**, com o
  mundo carregando a leitura (placas, landmarks, luz). É a versão
  completa do item 1; só depois que os landmarks provarem que seguram
  a orientação sem seta.

### Direção visual

Material físico do mundo: **placa esmaltada de hospital** — fundo
verde-escuro quase preto, borda fina cor de osso, canto quase reto
(raio 6, não 16), sem transparência de vidro, sem brilho. Botão touch
continua circular porque polegar não lê canto, mas perde o brilho e a
borda clara forte.

Paleta (3 + 1):

1. **Osso** `#E8E2D0` — texto, borda, placa.
2. **Verde-azulejo escuro** `#14201C` — fundo de botão e painel.
3. **Preto quente** `#0B0A09` — véu, sombra, letterbox.
4. **Alerta: vermelho sangue** `#8C1D18` — só perigo, morte, botão
   pressionado e indicador do elevador. Se tudo é vermelho, nada é.

Tipografia: a fonte padrão do Godot em caixa alta com espaçamento é o
mais perto de placa pintada que dá sem arquivo novo. Nada de fonte
futurista, nada de serifada de pôster de terror. Título mantém o nome
do jogo; subtítulo perde o vermelho e o tamanho — nome do jogo não é
frase de efeito e não precisa gritar.

### Textos secos (1–4 palavras), sem mudar chaves nem IDs

| Onde | Antes | Depois |
|---|---|---|
| Objetivo ato 1 | Objetivo: Encontre os 3 fusíveis (0/3) | Achar fusíveis (0/3) |
| Objetivo ato 2 | Leve os fusíveis à Sala de Energia e religue o painel | Religar o painel |
| Objetivo ato 2 | Pegue a chave do elevador na Enfermaria | Chave: Enfermaria |
| Objetivo ato 2 | Vá ao elevador, no fim do corredor | Elevador: fim do corredor |
| Objetivo ato 3 | Entre no elevador e fuja | Entrar no elevador |
| Itens | Fusíveis: 0/3 \| Chave do elevador \| Segredo: caixinha de música | Fusíveis 0/3 · Chave · Caixinha |
| Prompt fusível | Pegar fusível (Morgue) | Pegar fusível |
| Prompt chave | Pegar chave do elevador | Pegar chave |
| Prompt caixinha | Pegar a caixinha de música | Pegar caixinha |
| Prompt armário | Esconder no armário | Esconder-se |
| Prompt painel | Painel de fusíveis | Painel |
| Prompt elevador | Chamar o elevador | Chamar elevador |
| Msg fusível | Você pegou um fusível (1/3) | Fusível (1/3) |
| Msg pilha | Pilha nova na lanterna. | Pilha nova. |
| Msg chave | Chave do elevador! Agora fuja. | Chave do elevador. |
| Msg painel | O painel já está ligado. / Faltam fusíveis. Você tem X de 3. | Painel ligado. / Faltam fusíveis (X/3). |
| Msg elevador | Sem energia. Religue o painel na Sala de Energia. | Sem energia. |
| Msg elevador | Trancado. Precisa da chave da Enfermaria. | Trancado. Sem chave. |
| Msg elevador | Elevador chamado. Aguarde… / O elevador abriu! Entre! | Aguarde… / Entre no elevador. |
| Msg armário | Escondido no armário. Mão/E para sair. | Escondido. Mão/E: sair. |
| Msg ala | Uma caixinha de música toca sozinha na Ala Infantil… | A caixinha tocou sozinha. |
| Msg segredo | Segredo encontrado. A música chamou ele. Corra ou se esconda! | A música chamou ele. |
| Menu | ▶ JOGAR / ↻ Continuar (save) / ⛶ Tela cheia | Jogar / Continuar / Tela cheia |
| Menu | v0.8.1 — monstro de terror de verdade (esqueleto com rig) | v0.8.2 |
| Menu (regra) | Ele congela quando você olha. Ele corre quando você vira as costas. | Olhe: ele para. Vire: ele corre. |
| Morte | ELE TE PEGOU. Não olhe para trás... mas também não tire os olhos dele. Você volta ao último checkpoint e mantém seus itens. | Ele te pegou. Itens mantidos. |
| Morte | Continuar do checkpoint / Voltar ao menu | Continuar / Menu |
| Pausa | PAUSADO / Reiniciar o jogo / Voltar ao menu / Seta de objetivo: Discreta / Mostrar FPS: Não | Pausa / Reiniciar / Menu / Seta: Discreta / FPS: Não |
| Fim | O elevador desce. Atrás da porta, algo arranha o metal... Obrigado por jogar | Capítulo 1 concluído. |
| Pular | Pular ▸▸ | Pular |

Ícones de emoji nos botões touch (✋ ☀) saem: texto seco MÃO / LUZ /
CORRER / AGACHAR, pausa mantém ❚❚ por ser símbolo de aparelho, não
desenho. Seta de objetivo perde o amarelo e vira osso.

### O que NÃO fazer (registrado pra não voltar)

- Não voltar com barra permanente "pra ajudar": ajuda que não some
  vira ruído e o jogador para de ler o cenário.
- Não escurecer o jogo pra "ficar mais terror": o Felipe já mediu
  18 FPS e já reclamou de tela preta. Leitura vem de contraste entre
  trechos, não de apagar tudo.
- Não trocar o monstro de novo por estética: candidato 1 aprovado.
- Não adicionar marcador, minimapa ou seta maior: os landmarks acima
  existem pra aposentar a seta, não pra conviver com ela pra sempre.

## Aplicado na v0.8.2

Itens 1–10 da lista de maior impacto + textos secos + paleta de placa
esmaltada + portas em ângulos variados + gaveta do morgue fora do
centro + geradores assimétricos + blocos da Ala Infantil dessaturados
+ luz do centro morrendo ao religar a energia. Custo de performance:
zero luz nova, zero textura nova, draw calls iguais ou menores
(cartaz removido). Ficou pra depois, classificado [Médio: 1–2 h]:
marcos sonoros por trecho, porta do 103 que fecha sozinha, cortina
entrebeta da enfermaria, cavalinho que balança, luz da cabine do
elevador, botões touch contextuais e objetivo só na pausa.
