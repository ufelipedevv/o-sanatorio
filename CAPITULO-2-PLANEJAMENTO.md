# O SANATÓRIO — Capítulo 2: planejamento

> Documento de planejamento (25/12/2026). **CONSTRUÍDO na v0.9.0**
> (25/12/2026): capítulo inteiro jogável, dois finais. Divergências do
> plano, decididas na construção: (1) a chave do diretor fica no
> **Quarto 33** — no Tratamento só o chaveiro vazio com o registro de
> que ela foi levada pra lá; (2) a mecânica de congelar ao olhar foi
> **rejeitada pelo Felipe** e substituída por caça por luz/som no jogo
> inteiro (patrulha cantarolando, suspeita, caça silenciosa, busca);
> (3) o corredor alagado barra a parte funda até drenar, e a água rasa
> denuncia com passo molhado alto.
> O capítulo 1 (v0.7) é a base: corredor, 7 salas, 3 atos, elevador.
> Regras do Felipe que valem pro capítulo inteiro: história **só em
> cutscenes** com legenda (sem bilhetes), melhorar = melhorar por
> completo, builds intermediárias por versão, sem APK por enquanto
> (preset Android continua pronto), tela "Vire o celular" em pé e tela
> cheia horizontal deitado. Critério de v1.0 segue: monstro riggado +
> FPS comprovado no moto g05.

## Título provisório

**O SANATÓRIO — Capítulo 2: O Andar de Baixo**

## Premissa e pergunta central

O elevador desce — e para no andar que não existe no painel: o subsolo
de tratamento, onde o Paciente 33 era "tratado" e onde as crianças da
Ala Infantil ouviam a caixinha de música. A energia morre de novo, a
porta do elevador só abre com a chave do diretor, e a única saída é a
escada de serviço do outro lado do andar.

**Pergunta central do capítulo:** *"Quem era o Paciente 33 antes do
jaleco — e por que ele canta?"*
Cada ato responde um pedaço e abre uma pergunta menor, no modelo do
Muse do Stanley (cada ato com uma pergunta clara na cabeça do jogador).

## Estrutura em atos

### Ato 1 — A Descida (pergunta: "onde eu vim parar?")
- Cutscene de abertura: o elevador passa do térreo, a luz morre, a
  caixinha de música toca sozinha dentro da cabine (gancho direto do
  segredo da v0.7; quem não pegou o segredo ouve a melodia igual, sem
  perder história).
- Jogador sai no saguão do subsolo. Objetivo legível: achar a chave do
  diretor na Sala de Tratamento.
- **Ensina a regra nova jogando** (Stanley): o andar é escuro de verdade
  e a lanterna atrai o monstro de longe; nos primeiros minutos ele só
  aparece ao fundo, e o jogo ensina apagar a lanterna e andar no escuro
  guiado pelo som antes de cobrar isso numa caçada.
- Sem caçada ainda: tensão, exploração, primeiro susto em 4 tempos.

### Ato 2 — O Tratamento (pergunta: "o que faziam com ele aqui?")
- Áreas: Sala de Tratamento (macas com correias, aparelho de choque
  procedural), Arquivo Morto (estantes, labirinto curto), Lavanderia
  (tanques, vapor — névoa local barata), Capela (bancos, vitral quebrado
  com a noite azulada), Quarto 33 (a cela dele, cama com correias e a
  caixinha original).
- Mecânica nova em uso pleno (abaixo) + monstro caçando com a evolução
  nova. Objetivo: chave do diretor no Quarto 33, depois de religar a
  bomba da lavanderia pra drenar o corredor alagado (água = som de
  passos denunciando o jogador, risco/recompensa).
- Cutscene do meio: flashback do tratamento, Paciente 33 humano,
  cantando pra não gritar. É aqui que a pergunta central vira empatia.

### Ato 3 — A Escada (pergunta: "eu fujo ou eu liberto ele?")
- Com a chave, volta pelo andar inteiro com o monstro em modo final
  (mais rápido, ouve melhor, mas a regra de congelar continua valendo —
  justiça acima de dificuldade).
- Escolha final jogável, sem menu de diálogo: subir a escada direto
  (fuga) ou voltar ao Quarto 33 e deixar a caixinha de música tocando
  na cama dele (libertação). Duas cutscenes finais curtas, dois fins.
- Gancho pro capítulo 3: na fuga, a melodia sobe a escada atrás de
  você; na libertação, o silêncio — e um nome riscado na parede da
  escada que é o seu.

## Mecânica nova principal

**Escuro de verdade + som como bússola.**
- No subsolo a lanterna é um farol: acesa, o monstro sabe onde você
  está de longe; apagada, você anda quase cego, mas ouve ele (passos,
  respiração, cantarolar desafinado quando está perto) e enxerga o
  contorno fraco das coisas pela luz de emergência.
- Ensina jogando no Ato 1, cobra no Ato 2, decide o Ato 3.
- Som conta metade da história (Stanley): cantarolar = proximidade e
  estado dele (calmo caçando / agitado / cantando pra si = janela pra
  passar). Tudo sintetizado em `audio.gd`, sem arquivos.

## Evolução do monstro

- **Cantarola** a melodia da caixinha quando patrulha (posicional).
- **Aprende**: se o jogador se esconde no mesmo armário 2x, ele confere
  armários próximos na busca (máquina de estados explícita: patrulha,
  suspeita, perseguição, busca, descanso — contribuição do Muse do
  Stanley).
- **Percepção legível**: visão por cone + luz da lanterna, audição por
  ruído com alcance e erro — nunca telepatia.
- **Rig**: o capítulo 2 é o momento de entrar o modelo riggado
  (idle/walk/run/jumpscare) quando o Felipe gerar no Meshy/Tripo; o
  slot já existe (`monster.gd` detecta `AnimationPlayer`). Sem rig, a
  animação por código atual segura, mas o salto de medo é o rig.

## Cutscenes planejadas (função de cada uma)

1. **A Descida** — situar: o elevador errou o andar; a caixinha toca.
2. **Primeira aparição no escuro** — ensinar a regra nova sem texto:
   ele passa ao fundo, a lanterna pisca, ele olha pra luz.
3. **A bomba da lavanderia** — mostrar o corredor drenando e o próximo
   objetivo (água baixando = caminho aberto), como a cutscene da chave
   fez no capítulo 1.
4. **Flashback do tratamento** — empatia e a resposta parcial: ele
   cantava pra aguentar.
5. **Quarto 33** — a cela dele; a caixinha original; ele sabe que você
   entrou (susto em 4 tempos: silêncio, melodia, respiração atrás,
   corte).
6. **Final fuga** / **Final libertação** — desfecho da escolha jogável
   + gancho do capítulo 3.
Todas curtas, legenda sincronizada, botão Pular executando os marcos de
estado mesmo pulando (padrão atual de `cutscenes.gd`).

## O que reaproveita do capítulo 1

- Shell web (tela "Vire o celular", tela cheia, anti-cache), HUD touch,
  save/checkpoint, qualidade automática em degraus, áudio sintetizado.
- World procedural: materiais, MultiMesh, luz por sala, grafo de
  navegação — o subsolo é um segundo mapa no mesmo `world.gd` (ou
  `world2.gd` filho, decidir na construção pra não gerar conflito com a
  branch de performance do Antigravity).
- Props GLB do Felipe (cama, cadeira de rodas, gavetas, mesa) e o
  monstro Meshy. Modelos novos só se o Felipe quiser gerar: aparelho de
  tratamento, estante de arquivo, tanque de lavanderia — mando as
  imagens de referência do mesmo jeito, uma grade só pra economizar
  créditos do Meshy.

## Riscos técnicos e orçamento de performance

- **FPS é o risco nº 1**: capítulo 1 mediu 18 FPS no moto g05 na
  v0.6.1; o Antigravity está na frente de performance. O capítulo 2
  nasce com orçamento fixo: ≤ 12 luzes reais no andar inteiro (fade por
  distância), geometria repetida em MultiMesh, texturas procedurais
  existentes, nenhum prop GLB novo sem otimizar (≤ 10k triângulos).
- Escuro de verdade não pode virar tela preta (bug já visto): brilho
  ambiente mínimo garantido + luz de emergência emissiva nos corredores.
- Água no corredor: plano translúcido simples + som de passo molhado,
  sem shader caro; vapor da lavanderia = névoa local/planos, sem
  partículas pesadas.
- Save precisa migrar: capítulo e ato no JSON, save do capítulo 1
  continua válido (Continuar cai no capítulo certo).

## Ordem de construção (builds intermediárias)

1. **v0.8** — esqueleto do subsolo: saguão + corredor + 2 salas, andar
   jogável vazio, transição pelo elevador do capítulo 1.
2. **v0.9** — Ato 1 completo: cutscene da descida, regra do escuro
   ensinada jogando, susto de apresentação.
3. **v0.10** — Ato 2: tratamento/arquivo/lavanderia/capela/quarto 33,
   bomba e corredor alagado, flashback.
4. **v0.11** — Ato 3: chave, volta pelo andar, escolha final e os dois
   fins; monstro aprendendo armários.
5. **v0.12** — passe de áudio (cantarolar posicional), Game Tester
   zerando os dois fins, vídeo de teste, ajustes de FPS com o que o
   Antigravity entregar.
6. **v1.0** — só com rig + FPS comprovado no moto g05, como combinado.

## Equipe

Programador Godot, Cenário, Animador, Áudio, Otimizador e Game Tester
(fixos do Sanatório), Muse do Stanley como consultor de código e
história, Antigravity como programador de performance em branch
separada. Quem revisa, junta e publica é o Muse.
