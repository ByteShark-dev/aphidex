#!/usr/bin/env python3
"""Lotes de revisión editorial explícita de fuentes y familias pt-BR."""
import argparse
from collections import Counter
import re

import pt_br_localization as pt
from pt_br_combat_reviews import COMBAT_REVIEWS
from pt_br_creature_reviews import EDITORIAL as CREATURE_EDITORIAL, NATIVE as CREATURE_NATIVE
from pt_br_loot_reviews import LOOT_REVIEWS
from pt_br_item_reviews import NATIVE_ITEMS

# Cada par se revisó en la familia indicada. Las coincidencias en otras
# familias, los textos nativos y las notas pendientes quedan fuera del lote.
REVIEWS = {
    "g1/loot/notes": {"NG+2": "NG+2"},
    "g2/infusions/combatTips": {
        "Fresh is the cleanest elemental answer if the creature lets you hold the tempo.":
            "O dano fresco é a melhor resposta elemental se a criatura permitir manter o ritmo.",
    },
    "g2/infusions/name": {"Spicy": "Picante"},
    "g2/infusions/recommendations": {
        "Do not depend on spicy damage while this infusion is active.":
            "Não dependa de dano picante enquanto esta infusão estiver ativa.",
    },
    "g2/infusions/specialTraits": {
        "All direct hits also apply 20 Sizzle buildup.":
            "Todos os golpes diretos também aplicam 20 de acúmulo de calor abrasador.",
    },
    "g2/loot/item": {
        "Ogrr Gland": "Glândula O.G.R.R.", "Web": "Teia", "Pollen": "Pólen",
        "Scorpion Venom": "Veneno de escorpião",
        "Scorpion Northern Chunk": "Pedaço de escorpião-do-norte",
        "Scorpion Striped Chunk": "Pedaço de escorpião-listrado",
        "Toe Biter Claw": "Garra de barata-d'água",
        "Toe Biter Shell": "Carapaça de barata-d'água",
        "Acid Gland": "Glândula ácida",
    },
    "g1/loot/item": {"Acid Gland": "Glândula ácida", "Fungal Growth": "Crescimento fúngico"},
    "g2/advancedLootTable/item": {
        "Earwig Pincer": "Pinça de tesourinha", "Wasp Part": "Parte de vespa",
        "Wasp Leg": "Perna de vespa", "Tarantula Chunk": "Pedaço de tarântula",
        "Pollen": "Pólen", "Boss Centipede Chunk": "Pedaço de centopeia chefe",
        "Ant Part Black": "Parte de formiga-preta", "Bombardier Part": "Parte de bombardeiro",
        "Sphere Bot Parts": "Peças de robô esférico", "Spider Chunk": "Pedaço de aranha",
        "Ant Part": "Parte de formiga", "Snail Slime": "Gosma de caracol",
        "Toe Biter Claw": "Garra de barata-d'água", "Pond Jockey Meat": "Carne de jóquei da lagoa",
        "Stink Bug Gas Sack Super": "Bolsa de gás de percevejo-fedorento super",
        "Stinkbug Part Green Shield": "Parte de percevejo-verde", "Lizard Scale": "Escama de lagarto",
        "Toe Biter Venom": "Veneno de barata-d'água", "Algae": "Alga", "Bee Fuzz": "Penugem de abelha",
        "Bombardier Exp Gland": "Glândula explosiva de bombardeiro",
        "Boss Centipede Leg": "Perna de centopeia chefe", "Mosquito Blood Sack": "Bolsa de sangue de mosquito",
        "Termite Chompers": "Mandíbulas de cupim", "Potato Beetle Shell": "Carapaça de besouro-da-batata",
        "Stink Bug Feelers": "Antenas de percevejo-fedorento", "Butterfly Blue Scale": "Escama de borboleta-azul",
        "Stink Bug Gas Sack": "Bolsa de gás de percevejo-fedorento", "Ladybug Shell": "Carapaça de joaninha",
        "Mosquito Beak Tiger": "Bico de mosquito-tigre", "Spider Wolf Chunk": "Pedaço de aranha-lobo",
        "Honeydew": "Melada", "Firefly Scale": "Escama de vaga-lume", "Larva Spike": "Espinho de larva",
        "Aphid Meat": "Carne de pulgão",
    },
    "g1/advancedLootTable/item": {"Termite Part": "Parte de cupim"},
    "g2/environments": {
        "Greenhouse": "Estufa", "Greenhouse MIX.R": "MIX.R da estufa",
        "Minor Caves": "Cavernas menores", "Croquet Court MIX.R": "MIX.R da quadra de croqué",
        "Picnic O.R.C. Waves": "Ondas O.R.C. no piquenique", "Network Center": "Centro de rede",
        "After releasing the O.G.R.Rs. in the Scarecrow Lab":
            "Após libertar os O.G.R.R. no laboratório do espantalho",
    },
    "g1/environments": {
        "Central Grasslands": "Campos de grama centrais", "Brawny Boy Bin": "Lixeira Brawny Boy",
    },
    "g2/appearanceCondition": {
        "Locked by story progress": "Bloqueado pelo progresso da história",
        "OGRR creatures can be released from the scarecrow laboratory. Afterwards they may appear in different areas, mainly at night.":
            "As criaturas O.G.R.R. podem ser libertadas no laboratório do espantalho. Depois disso, podem aparecer em diferentes áreas, principalmente à noite.",
    },
    "g2/abilities/name": {
        "Bite": "Mordida", "Charged Bite": "Mordida carregada", "Blocking Stance": "Postura de bloqueio",
        "3-Hit Combo": "Combo de 3 golpes", "5-Hit Combo": "Combo de 5 golpes",
        "3-Combo Bite": "Combo de 3 mordidas",
    },
    "g2/attacks/name": {
        "Right Strike": "Golpe à direita", "Left Strike": "Golpe à esquerda", "Combo 2": "Combo 2",
        "Combo 3": "Combo 3", "Combo 4": "Combo 4", "Combo 5 A": "Combo 5 A",
        "Melee": "Corpo a corpo", "Melee Left": "Corpo a corpo à esquerda",
        "Melee Right": "Corpo a corpo à direita", "Spray": "Jato", "Bite L": "Mordida à esquerda",
        "Bite R": "Mordida à direita", "Leap": "Salto",
    },
    "g1/attacks/name": {"Stunning Bite": "Mordida atordoante"},
    "g2/attacks/notes": {"Unidentified": "Não identificado"},
    "g2/encounterVariants/weakpoints": {"Butt": "Parte traseira", "Eyes": "Olhos", "Stinger": "Ferrão"},
    "g2/contextVariants/weakpoints": {"Butt": "Parte traseira", "Eyes": "Olhos"},
    "g2/specialTraits": {
        "Its combat affinities depend on the active infusion. Select the flavor to review the current immunities, weaknesses, and applied effects.":
            "Suas afinidades de combate dependem da infusão ativa. Selecione o sabor para conferir as imunidades, fraquezas e efeitos aplicados.",
    },
    "g2/lesserMutations": {
        "Attack Up: increases attack damage by 33%.": "Ataque aumentado: eleva o dano de ataque em 33%.",
        "The Quickness: increases movement speed by 200%.": "Rapidez: aumenta a velocidade de movimento em 200%.",
        "Damage Resist: reduces all incoming damage by 25%.": "Resistência a dano: reduz todo o dano recebido em 25%.",
        "Life Steal: heals for 150% of the damage it deals.": "Drenagem de vida: cura o equivalente a 150% do dano causado.",
        "Blastwave: on hit, it has a 33% chance to trigger an unblockable extra blast for 50 explosive damage and a long stun.":
            "Onda explosiva: ao acertar, tem 33% de chance de causar uma explosão adicional impossível de bloquear, com 50 de dano explosivo e um atordoamento longo.",
        "Shockwave: on hit, it has a 75% chance to fire an extra wave for 50 shock damage. Weapons do not block it, but shields do.":
            "Onda de choque: ao acertar, tem 75% de chance de disparar uma onda adicional com 50 de dano elétrico. Armas não a bloqueiam, mas escudos sim.",
        "Summon Ally: on hit, it has a 75% chance to summon a faction ally: Spiderling (25 HP) if it is a spider, Northern Scorpling (200 HP) if it is a scorpion, or Mini Larva (75 HP) otherwise.":
            "Invocar aliado: ao acertar, tem 75% de chance de invocar um aliado da facção. Invoca um filhote de aranha (25 de vida) se for uma aranha, um filhote de escorpião-do-norte (200 de vida) se for um escorpião ou uma minilarva (75 de vida) nos demais casos.",
    },
    "g2/lesserMutationsDescription": {
        "Besides the main infusion, it can also spawn with a random lesser mutation. That roll is independent from the active flavor and stays separate from the selector.":
            "Além da infusão principal, também pode surgir com uma mutação menor aleatória. Essa escolha é independente do sabor ativo e permanece separada do seletor.",
    },
}

# Botín editorial. Cada traducción corresponde al nombre de objeto en esta
# familia. Las etiquetas nativas conservan su memoria y procedencia propias.
LOOT_REVIEW = {
    "Accessory Earwig": "Acessório de tesourinha",
    "Accessory Scorpion Finale Venom": "Acessório de veneno do ataque final do escorpião",
    "Algae": "Alga", "Cockroach Part": "Parte de barata", "Earwig Head": "Cabeça de tesourinha",
    "Earwig Part": "Parte de tesourinha", "Earwig Pincer": "Pinça de tesourinha",
    "Termite Part": "Parte de cupim", "Wasp Leg": "Perna de vespa", "Wasp Part": "Parte de vespa",
    "Bombardier Exp Gland": "Glândula explosiva de bombardeiro",
    "Food Apple": "Maçã", "Food Cookie Sandwich": "Sanduíche de biscoito",
    "Food Hot Dog": "Cachorro-quente", "Mosquito Blood Sack": "Bolsa de sangue de mosquito",
    "Spider Chunk": "Pedaço de aranha", "Stink Bug Gas Sack": "Bolsa de gás de percevejo-fedorento",
    "Accessory Toenail": "Acessório de unha do pé", "Cockroach Head": "Cabeça de barata",
    "Food Rotten": "Comida podre", "Koi Fish Scale": "Escama de carpa-koi",
    "Spoiled Meat": "Carne estragada", "Termite Chompers": "Mandíbulas de cupim",
    "Toe Biter Head": "Cabeça de barata-d'água", "Toe Biter Venom": "Veneno de barata-d'água",
    "Ant Head": "Cabeça de formiga", "Ant Head Black": "Cabeça de formiga-preta",
    "Ant Part": "Parte de formiga", "Ant Part Black": "Parte de formiga-preta",
    "Butterfly Blue Chunk": "Pedaço de borboleta-azul", "Butterfly Blue Scale": "Escama de borboleta-azul",
    "Butterfly Blue Wing": "Asa de borboleta-azul", "Cricket Drumstick": "Baqueta de grilo",
    "Cricket Head": "Cabeça de grilo", "Cricket Part": "Parte de grilo",
    "Ladybug Head": "Cabeça de joaninha", "Ladybug Shell": "Carapaça de joaninha",
    "Mantis Green Chunk": "Pedaço de louva-a-deus-verde", "Mantis Green Claw": "Garra de louva-a-deus-verde",
    "Mantis Green Head": "Cabeça de louva-a-deus-verde", "Mosquito Beak Tiger": "Bico de mosquito-tigre",
    "Pond Jockey Meat": "Carne de jóquei da lagoa",
    "Ant Mandibles Black": "Mandíbulas de formiga-preta", "Boss Centipede Venom": "Veneno de centopeia chefe",
    "Cockroach Milk": "Leite de barata", "Diving Bell Spider Chunk": "Pedaço de aranha-mergulhadora",
    "Lizard Horn": "Chifre de lagarto", "Mite Tick Fang": "Presa de ácaro-carrapato",
    "Mosquito Beak": "Bico de mosquito", "Scorpion Northern Claw": "Garra de escorpião-do-norte",
    "Scorpion Striped Claw": "Garra de escorpião-listrado", "Sphere Bot Diode": "Diodo de robô esférico",
    "Spider Venom": "Veneno de aranha", "Spider Wolf Fang": "Presa de aranha-lobo",
    "Termite Part King": "Parte do Rei dos Cupins", "Caterpillar Goop": "Gosma de lagarta",
    "Fuzz Aphid Woolly": "Penugem de pulgão-lanoso", "Grub Hide": "Pele de larva",
    "Orchid Mantis Chunk": "Pedaço de louva-a-deus-orquídea", "Tarantula Talon": "Garra de tarântula",
    "Tarantula Venom": "Veneno de tarântula", "Ant Mandibles": "Mandíbulas de formiga",
    "Bee Stinger": "Ferrão de abelha", "Boss Spider Venom": "Veneno de aranha chefe",
    "Grub Goop": "Gosma de larva", "Lizard Stone": "Pedra de lagarto",
    "Potato Beetle Head": "Cabeça de besouro-da-batata", "Spider Fang": "Presa de aranha",
    "Termite Larva Hide": "Pele de larva de cupim", "Water Boatman Fin": "Nadadeira de notonecta",
}
for game in ("g1", "g2"):
    for field in ("loot/item", "advancedLootTable/item"):
        REVIEWS.setdefault(f"{game}/{field}", {}).update(LOOT_REVIEW)

REVIEWS["g2/attacks/name"].update({
    "Combo 3 X": "Combo 3 X", "Praying Mantis Powerattack": "Ataque forte de louva-a-deus",
    "Buck": "Coice", "Combo Stab": "Combo de estocadas", "Dive Bomb": "Mergulho explosivo",
    "Fart": "Flatulência", "Ranged": "A distância", "Sting Charged": "Ferrão carregado",
    "Tail Whip": "Chicote de cauda", "Combo 5 B": "Combo 5 B", "Karate Kick Left": "Chute de caratê à esquerda",
    "Karate Kick Right": "Chute de caratê à direita", "Multistrike": "Golpes múltiplos",
    "Smash": "Esmagamento", "Termite Soldier Multi Strike": "Golpes múltiplos de cupim-soldado",
    "Back Kick": "Chute para trás", "Combo 3 XRange": "Combo 3 X a distância",
    "Combo 5 X": "Combo 5 X", "Combo 5 XRange": "Combo 5 X a distância",
    "Double Bite": "Mordida dupla", "Earwig Range Attack": "Ataque a distância de tesourinha",
    "Gas": "Gás", "Ladybug Melee": "Corpo a corpo de joaninha",
    "Ladybug Power Attack": "Ataque forte de joaninha", "Leap Dodge": "Esquiva com salto",
    "Leap Of Faith": "Salto de fé", "Mosquito Tiger Dodge": "Esquiva de mosquito-tigre",
    "Praying Mantis Pounce": "Bote de louva-a-deus", "Praying Mantis Slash": "Corte de louva-a-deus",
    "Praying Mantis Stealth Jump Attack": "Ataque de salto furtivo de louva-a-deus",
    "Sonic Screech": "Guincho sônico", "Spider Jump Attack": "Ataque com salto de aranha",
    "Spider Wolf": "Aranha-lobo", "Spider Wolf Flurry": "Sequência rápida de aranha-lobo",
    "Spider Wolf Riposte Stance": "Postura de resposta de aranha-lobo",
    "Wasp Drone Heal": "Cura de vespa operária", "Wasp Drone Stinger Shot": "Disparo de ferrão de vespa operária",
})
REVIEWS["g2/abilities/name"].update({
    "3-Bite Combo": "Combo de 3 mordidas", "3-Hit Combo Bite": "Combo de 3 mordidas",
    "Back Buck": "Coice traseiro", "Charged Pinch": "Pinçada carregada", "Sting": "Ferroada",
    "Stinger Shot": "Disparo de ferrão", "2-Hit Combo": "Combo de 2 golpes",
    "Burrow Strike": "Golpe subterrâneo", "Charged Sting": "Ferroada carregada",
    "Claw Slash": "Corte de garra", "Close-Range Spray": "Jato de curto alcance",
    "Running Charge": "Investida correndo", "Side Hit": "Golpe lateral", "Claw Slam": "Impacto de garra",
    "Combo Bite": "Combo de mordidas", "Headless Ram": "Investida sem cabeça",
    "Jump Attack": "Ataque com salto", "Ranged Shot": "Disparo a distância", "Side Kick": "Chute lateral",
    "Stunning Bite": "Mordida atordoante", "Tail Whip": "Chicote de cauda", "Back Kick": "Chute para trás",
    "Charged Headbutt": "Cabeçada carregada", "Charged Strike": "Golpe carregado",
    "Chilling Gust": "Rajada gelada", "Divebomb Headbutt": "Cabeçada em mergulho",
    "Leap of Faith": "Salto de fé", "Pounce": "Bote", "Rock Throw": "Arremesso de pedra",
    "Slash": "Corte", "Vertical Shockwave": "Onda de choque vertical",
    "2-Combo Bite": "Combo de 2 mordidas", "3 Upwards Shot": "3 disparos para cima",
    "3-Combo Poke": "Combo de 3 estocadas", "3-Hit Combo Slash": "Combo de 3 golpes com corte",
    "3-Hit Mandible Combo": "Combo de mandíbulas de 3 golpes", "4-Hit Spin Combo": "Combo giratório de 4 golpes",
    "5-Combo Bite": "Combo de 5 mordidas",
})

# Primer lote de señales y esquivas G1. Se mantienen las condiciones y las
# indicaciones de bloqueo del texto fuente.
REVIEWS["g1/attacks/howToAvoid"] = {
    "Block it or step off the rim before giving it a clean angle.": "Bloqueie ou saia da borda antes de oferecer um bom ângulo de ataque.",
    "Block it whenever possible; the damage is high even on the roamer.": "Bloqueie sempre que possível. O dano é alto até na variante que perambula.",
    "The moment it burrows, sprint away; standing still almost always means eating the pop-up.": "Assim que ela se enterrar, corra para longe. Ficar parado quase sempre faz você receber o golpe quando ela emerge.",
    "Sidestep it and do not simply backpedal across the sand.": "Desvie de lado em vez de apenas recuar pela areia.",
    "Do not stand planted near the inner rim. Back off or jump away from the sweep.": "Não fique parado perto da borda interna. Recue ou pule para longe da varredura.",
    "Do not fight from the middle of the pit; keep moving or leave entirely.": "Evite lutar no meio do fosso. Continue se movendo ou saia dele.",
    "Strafe sideways and use lab cover if available.": "Mova-se de lado e use a cobertura do laboratório, se houver.",
    "Block it or stay far enough away to force its ranged game.": "Bloqueie ou fique longe o bastante para forçá-lo a usar ataques a distância.",
    "Back away as soon as you see the charge-up; the radius is short but punishing.": "Recue assim que perceber a carga. O raio é curto, mas causa bastante dano.",
    "It is not meant to be reliably blocked; the right answer is leaving the line.": "Não é um ataque que se possa bloquear com segurança. Saia da linha.",
    "N/A (booster will appear). Prepare for new enemies in the area": "Não se aplica. Um reforço aparecerá. Prepare-se para novos inimigos na área.",
    "Run in a zigzag or jump between lasers so they don't hit; blocking is impossible": "Corra em zigue-zague ou pule entre os lasers para evitá-los. Não é possível bloqueá-los.",
}
REVIEWS["g1/attacks/tell"] = {
    "If you stand near the pit rim, it throws a dead black worker ant at you.": "Se você ficar perto da borda do fosso, ela arremessa uma formiga-operária preta morta em sua direção.",
    "It snaps forward with a direct bite once it gets into range.": "Avança com uma mordida direta assim que chega ao alcance.",
    "The roaming variant burrows down and bursts back up under the player's position.": "A variante que perambula se enterra e emerge violentamente sob a posição do jogador.",
    "It coils up before a deeper, harder lunge.": "Encolhe o corpo antes de uma investida mais profunda e forte.",
    "If you stay too close inside the pit, it whips its head violently to sweep the area.": "Se você ficar perto demais dentro do fosso, ela chicoteia a cabeça violentamente para varrer a área.",
    "From the pit, it spits sand to slow you and drag you deeper.": "Do fosso, cospe areia para desacelerar você e puxá-lo para mais fundo.",
    "It holds the charge longer before releasing a much stronger bolt.": "Mantém a carga por mais tempo antes de disparar um raio muito mais forte.",
    "It closes the distance and strikes with a short contact arm.": "Aproxima-se e golpeia com um braço curto de contato.",
    "If you stay too close, it stores energy and bursts in a close-range shockwave.": "Se você ficar perto demais, ele acumula energia e libera uma onda de choque de curto alcance.",
    "It charges a static ball and fires it toward your position.": "Carrega uma esfera estática e a dispara em direção à sua posição.",
    "Makes an animation of pressing a button on his chest, making a beeping sound": "Faz o gesto de apertar um botão no peito e emite um bipe.",
    "The Assistant Manager raises his arm and activates three laser beams in rapid succession": "O Gerente Assistente ergue o braço e ativa três feixes de laser em rápida sucessão.",
}

REVIEWS["g2/abilities/description"] = {
    "Three consecutive, readable bites; one of the best moments to counterattack comes right after it ends.": "Três mordidas seguidas e fáceis de prever. Um dos melhores momentos para contra-atacar vem logo após a sequência.",
    "It shakes violently to throw off anyone who stays on its back for too long.": "Sacode-se violentamente para derrubar quem fica nas suas costas por tempo demais.",
    "A quick blockable bite used to start pressure.": "Uma mordida rápida que pode ser bloqueada e inicia a pressão.",
    "In later phases it covers a lot of ground instantly and completely resets positioning.": "Nas fases posteriores, percorre uma grande distância instantaneamente e muda por completo de posição.",
    "The heaviest follow-up in the combo string. If you read it well, it leaves a short punish window.": "O golpe seguinte mais pesado do combo. Se você prever bem o movimento, terá uma breve oportunidade de contra-atacar.",
    "An area pulse used to push you out from under the body and stop free damage.": "Um pulso em área usado para empurrar você para fora debaixo do corpo e impedir que continue causando dano sem reação.",
    "It lifts one leg and slams it into the ground. This move is better dodged than blocked.": "Ergue uma perna e a golpeia contra o chão. É melhor esquivar desse movimento do que bloqueá-lo.",
    "Minor contact damage while it repositions, but still enough to finish you if you stay underneath.": "Causa pouco dano de contato ao se reposicionar, mas ainda pode acabar com você se ficar embaixo dela.",
    "A basic close-range attack that can be blocked.": "Um ataque básico de perto que pode ser bloqueado.",
    "It winds up and then charges straight forward with its stinger out until it connects or runs out of distance.": "Prepara-se e avança em linha reta com o ferrão exposto até acertar ou atingir o limite da investida.",
    "It chains together three quick, blockable stings.": "Encadeia três ferroadas rápidas que podem ser bloqueadas.",
    "It shakes itself and leaves behind a lingering pollen cloud that reduces player movement speed by 50%.": "Sacode o corpo e deixa uma nuvem de pólen persistente que reduz a velocidade de movimento do jogador em 50%.",
}
REVIEWS["g2/description"] = {
    "A thousand generations in The Abyss have made these shrimp tougher and stranger than ever. They drop pond jockey meat on death.": "Mil gerações no Abismo tornaram esses camarões mais resistentes e estranhos do que nunca. Ao morrer, deixam carne de jóquei da lagoa.",
    "A tiny harmless sausage-shaped bug found in grassy areas around the park. Becomes raw aphid meat on death.": "Um inseto pequeno e inofensivo, em forma de salsicha, encontrado nas áreas gramadas do parque. Ao morrer, deixa carne crua de pulgão.",
    "Axl roams the park. Drops tarantula chunks, fangs, talon and venom on death.": "Axl percorre o parque. Ao morrer, deixa pedaços, presas, garra e veneno de tarântula.",
    "Drops raw snail meat and slime. Bust the shell to collect garden snail fragments.": "Deixa carne crua de caracol e gosma. Quebre a concha para coletar fragmentos de caracol-de-jardim.",
    "A noble creature that surveys most of the park looking for nectar from flowering plants. Can drop bee fuzz, bee stinger and pollen on death.": "Uma criatura nobre que percorre boa parte do parque à procura de néctar de plantas floridas. Ao morrer, pode deixar penugem, ferrão e pólen de abelha.",
    "Guards areas with high human-made resources and their home, the black ant hill. Can drop black ant head, black ant mandibles, and black ant part on death.": "Protege áreas com muitos recursos feitos por humanos e sua casa, o formigueiro de formigas-pretas. Ao morrer, pode deixar cabeça, mandíbulas e partes de formiga-preta.",
    "A heartier ant that patrols the vegetable garden and lives in the black anthill. Can drop black ant head and black ant part on death.": "Uma formiga robusta que patrulha a horta e vive no formigueiro de formigas-pretas. Ao morrer, pode deixar cabeça e partes de formiga-preta.",
    "Floats around flower beds and milkweeds. Can drop butterfly fuzz and scales on death.": "Flutua ao redor dos canteiros de flores e das asclépias. Ao morrer, pode deixar penugem e escamas de borboleta.",
    "A beetle with a big blasting booty that patrols the park. A highly volatile boiling gland and bombardier part can be dropped on death.": "Um besouro com uma traseira explosiva que patrulha o parque. Ao morrer, pode deixar uma glândula fervente altamente volátil e partes de bombardeiro.",
    "A heavy Buggy that recycles biomass from defeated enemies to fuel its biological-waste cannon.": "Uma montaria pesada que recicla a biomassa de inimigos derrotados para alimentar seu canhão de resíduos biológicos.",
}
REVIEWS["g1/environments"] = {
    "Assistant Manager Fight": "Combate contra o Gerente Assistente",
    "Feeding the Black Ant Queen": "Ao alimentar a rainha das formigas-pretas",
    "Feeding the Fire Ant Queen": "Ao alimentar a rainha das formigas-de-fogo",
    "Feeding the Red Ant Queen": "Ao alimentar a rainha das formigas-vermelhas",
    "Sparsely In Most Areas": "Raramente na maioria das áreas",
    "New Game+ cycles": "Ciclos de Novo Jogo+",
    "Dimensional anomalies and high-tier encounters": "Anomalias dimensionais e encontros de patamar elevado",
    "Yard O.R.C. events": "Eventos O.R.C. no quintal",
    "Castle Moldorc and Ominent labs": "Castelo Moldorc e laboratórios da Ominent",
    "Backyard bases": "Bases no quintal", "Waft Emitter": "Emissor de Brisa",
    "Fire Anthill": "Formigueiro de formigas-de-fogo", "Lawnmower MIX.R": "MIX.R do cortador de grama",
    "Mant Fight": "Combate contra o Mant", "Undershed Lab": "Laboratório sob o galpão",
    "Upper Grasslands MIX.R": "MIX.R dos campos de grama superiores",
    "Flooded Zone (Night)": "Zona alagada (à noite)", "Flower Bed (Night)": "Canteiro de flores (à noite)",
    "Flooded Zone": "Zona alagada", "Moldorc MIX.R": "MIX.R de Moldorc", "Caverns": "Cavernas",
    "Spider Caves": "Cavernas de aranhas", "Anthills with an Infected Ant Queen": "Formigueiros com uma rainha de formigas infectadas",
    "Anthills in New Game+": "Formigueiros em Novo Jogo+", "Infected Broodmother Fight": "Combate contra a Mãe da Ninhada Infectada",
    "After Sealing Weed Killer": "Após vedar o herbicida", "Haze Lab": "Laboratório da névoa",
    "Haze MIX.R": "MIX.R da névoa", "JavaMatic": "JavaMatic", "BBQ Spill": "Derramamento de churrasco",
    "Northern Grasslands": "Campos de grama do norte", "Hedge MIX.R": "MIX.R da sebe",
    "Larva Cave": "Caverna das larvas", "Wire Cave": "Caverna dos fios",
    "Backyard MIX.R and SUPER MIX.R sites": "Locais de MIX.R e SUPER MIX.R no quintal",
    "JavaMatic defense": "Defesa da JavaMatic", "Woodpile": "Pilha de madeira", "Hedge Lab": "Laboratório da sebe",
    "Red Anthill": "Formigueiro de formigas-vermelhas", "Anthills": "Formigueiros", "Hedge Outpost": "Posto da sebe",
    "Termite Den": "Covil de cupins", "EverChar Coal Bag at the BBQ Spill": "Saco de carvão EverChar no derramamento de churrasco",
    "Hedge Outposts": "Postos da sebe", "Termite Cave": "Caverna dos cupins",
    "Wasp Queen Fight": "Combate contra a Rainha das Vespas", "After Disturbing The Hive": "Após perturbar a colmeia",
}
REVIEWS["g2/environments"].update({
    "Battlefield 1992": "Campo de batalha 1992", "Axl's Den": "Covil de Axl", "StatueArea": "Área da estátua",
    "Most Park Areas": "Maioria das áreas do parque", "Rocky Outcrops": "Afloramentos rochosos",
    "Garden Caves": "Cavernas do jardim", "War-Torn Anthill": "Formigueiro devastado pela guerra",
    "Black Anthills": "Formigueiros de formigas-pretas", "Hatchery": "Incubadora",
    "Cabbage leaves in the Greenhouse": "Folhas de repolho na estufa", "Beneath BURG.L's body": "Sob o corpo de BURG.L",
    "Red Anthills": "Formigueiros de formigas-vermelhas", "Axl Fight": "Combate contra Axl",
    "Termite Nest — deepest arena": "Ninho de cupins — arena mais profunda", "Cabbage Patch Cave": "Caverna da horta de repolho",
    "Toxic Anthill": "Formigueiro tóxico", "Scarecrow": "Espantalho", "Stolen Optical Disk Cave": "Caverna do disco óptico roubado",
    "Fallen Ice Cream Truck": "Caminhão de sorvete tombado", "King Dozer's Den": "Covil de King Dozer",
    "Lab Cave": "Caverna do laboratório", "Ominent Onboarding Facility": "Instalação de integração da Ominent",
    "Areas with Masked Stranger-linked O.R.C. pressure": "Áreas com pressão O.R.C. ligada ao Estranho Mascarado",
    "Pinch Whacker Cave": "Caverna do Pinch Whacker", "Ice Cream Cart": "Carrinho de sorvete",
    "Augusta Main — underwater encounter": "Augusta Main — confronto subaquático",
    "Solar Panel above Pumpkin Patch": "Painel solar acima da plantação de abóboras",
    "On top of the Picnic Table": "Em cima da mesa de piquenique", "Lime Tree Seed": "Semente de limeira",
    "Inside the Scarecrow Pumpkin": "Dentro da abóbora do espantalho",
    "Cave between the Statue Shrubs and the Greenhouse": "Caverna entre os arbustos da estátua e a estufa",
    "Candy Lab": "Laboratório de doces", "Shelves with Empty Jars near King Dozer": "Prateleiras com potes vazios perto de King Dozer",
    "Northern Blueberry Shrubs near the Metal Bench": "Arbustos de mirtilo ao norte, perto do banco de metal",
    "Boom Stick Cave": "Caverna do graveto explosivo", "Spider Den Anthill": "Formigueiro do covil de aranhas",
    "Sinkhole Anthill": "Formigueiro da dolina", "Candy Stash Cave": "Caverna do esconderijo de doces",
    "O.R.C. Caves": "Cavernas O.R.C.", "Scarlet Aegis Cave": "Caverna da Égide Escarlate",
    "Bale Scale Cave": "Caverna da balança de fardos", "Hatchery Anthill": "Formigueiro da incubadora",
    "Playgrounds": "Playgrounds", "Wither Sting Cave": "Caverna do Ferrão da Ruína",
    "Termite Nest — deepest chamber": "Ninho de cupins — câmara mais profunda",
    "Brawny Boy Bin": "Lixeira Brawny Boy", "Moldorc Highlands": "Terras altas de Moldorc",
    "Upper Grasslands": "Campos de grama superiores", "Wasp Queen Fight": "Combate contra a Rainha das Vespas",
    "After Disturbing The Hive": "Após perturbar a colmeia", "Eastern Flooded Zone": "Zona alagada oriental",
    "Flower Bed": "Canteiro de flores",
})

SURFACE_REVIEWS = {
    "g2/equipment": {
        "Acorn Armor": "Armadura de bolota", "Ant Armor": "Armadura de formiga",
        "Ant Black Armor": "Armadura de formiga-preta", "Bee Armor": "Armadura de abelha",
        "Bombardier Armor": "Armadura de bombardeiro", "Butterfly Blue Armor": "Armadura de borboleta-azul",
        "Centipede Armor": "Armadura de centopeia", "Clover Armor": "Armadura de trevo",
        "Cockroach Armor": "Armadura de barata", "Cricket Armor": "Armadura de grilo",
        "Diving Armor": "Armadura de mergulho", "Earwig Armor": "Armadura de tesourinha",
        "Garter Snake Armor": "Armadura de cobra-liga", "Grub Armor": "Armadura de larva",
        "Koi Armor": "Armadura de carpa-koi", "Lady Bug Armor": "Armadura de joaninha",
        "Lizard Armor": "Armadura de lagarto", "Northern Scorpion Armor": "Armadura de escorpião-do-norte",
        "Potato Beetle Armor": "Armadura de besouro-da-batata", "Praying Mantis Armor": "Armadura de louva-a-deus",
        "Rust Beetle Armor": "Armadura de besouro da ferrugem", "Scorpion Striped Armor": "Armadura de escorpião-listrado",
        "Snail Armor": "Armadura de caracol", "Snail Shocker Armor": "Armadura de caracol elétrico",
        "Spider Armor": "Armadura de aranha", "Spider Wolf Armor": "Armadura de aranha-lobo",
        "Tarantula Armor": "Armadura de tarântula", "Termite Armor": "Armadura de cupim",
        "Toe Biter Armor": "Armadura de barata-d'água", "Wasp Armor": "Armadura de vespa",
        "Accessory Acid Gland": "Acessório: Glândula ácida", "Accessory Acorn": "Acessório: Bolota",
        "Accessory Attack Down ORC": "Acessório: Redução de ataque O.R.C.",
        "Accessory Billy Hog": "Acessório: Billy Hog", "Accessory Block Strength": "Acessório: Força de bloqueio",
        "Accessory Bow Quick Charge": "Acessório: Carga rápida do arco",
        "Accessory Charged Chill": "Acessório: Frio carregado", "Accessory Cricket": "Acessório: Grilo",
        "Accessory Earwig": "Acessório: Tesourinha", "Accessory Fresh": "Acessório: Frescor",
        "Accessory Frozen Droplet": "Acessório: Gota congelada", "Accessory Hedge Web": "Acessório: Teia da sebe",
        "Accessory Larva": "Acessório: Larva", "Accessory Lips": "Acessório: Lábios",
        "Accessory Lizard Spicy": "Acessório: Lagarto picante", "Accessory Mantis": "Acessório: Louva-a-deus",
        "Accessory Quartz Shard": "Acessório: Fragmento de quartzo", "Accessory Reflex Guard": "Acessório: Guarda reflexa",
        "Accessory Roach Head": "Acessório: Cabeça de barata", "Accessory Salty": "Acessório: Salgado",
        "Accessory Scorpion Finale Venom": "Acessório: Veneno do ataque final do escorpião",
        "Accessory Shock Aoe ORC": "Acessório: Choque em área O.R.C.", "Accessory Snake": "Acessório: Cobra",
        "Accessory Sour": "Acessório: Azedo", "Accessory Speed": "Acessório: Velocidade",
        "Accessory Spicy": "Acessório: Picante", "Accessory Spicy Aftershock": "Acessório: Tremor picante",
        "Accessory Tarantula Venom": "Acessório: Veneno da tarântula", "Accessory Taz T": "Acessório: Taz.T",
    },
    "effect/description": {
        "A verified equipment modifier. Its exact value and activation are shown on the equipment effect that provides it.":
            "Um modificador de equipamento verificado. O efeito do equipamento que o fornece mostra seu valor exato e sua ativação.",
        "A verified trigger that applies or starts a linked effect when its source condition is met.":
            "Um gatilho verificado que aplica ou inicia um efeito vinculado quando a condição de origem é atendida.",
        "A verified combat modifier. Its exact value and activation are shown on the equipment effect that provides it.":
            "Um modificador de combate verificado. O efeito do equipamento que o fornece mostra seu valor exato e sua ativação.",
        "A cloud of dust or particles that hinders and harms the target.": "Uma nuvem de poeira ou partículas que atrapalha e causa dano ao alvo.",
        "A corrosive effect that wears the target down.": "Um efeito corrosivo que desgasta o alvo.",
        "A fire or heat status that keeps dealing damage for a while.": "Um estado de fogo ou calor que continua causando dano por algum tempo.",
        "A harmful status that deals damage over time.": "Um estado nocivo que causa dano ao longo do tempo.",
        "A modifier that affects every damage category.": "Um modificador que afeta todas as categorias de dano.",
        "A potent toxin from fangs or stingers that drains health quickly.": "Uma toxina potente de presas ou ferrões que drena a vida rapidamente.",
        "A special buildup effect that some creatures can resist or ignore completely.":
            "Um efeito especial de acúmulo ao qual algumas criaturas podem resistir ou que podem ignorar completamente.",
        "A toxic cloud that damages anything staying inside it.": "Uma nuvem tóxica que causa dano a tudo que permanece dentro dela.",
        "Acidic or electric element that releases unstable energy.": "Elemento ácido ou elétrico que libera energia instável.",
        "An electric discharge that damages and can numb or stun.": "Uma descarga elétrica que causa dano e pode entorpecer ou atordoar.",
        "An infection status tied to spores, fungus, or corruption.": "Um estado de infecção ligado a esporos, fungos ou corrupção.",
        "An open wound effect that causes gradual health loss.": "Um efeito de ferida aberta que causa perda gradual de vida.",
    },
    "inline/equipment": {
        "Crafting": "Fabricação", "Special item": "Item especial", "stamina": "vigor",
        "Quest reward": "Recompensa de missão", "Weapon": "Arma", "Sickles": "Foices",
        "charged attack boost": "aumento de ataque carregado", "life steal": "roubo de vida",
        "Katana": "Katana", "Armor piece": "Peça de armadura", "Chest": "Peitoral",
        "Legs": "Pernas", "Shield": "Escudo", "Fists": "Punhos",
        "Paint launcher": "Lançador de tinta", "Off hand": "Mão secundária",
        "damage resistance": "resistência a dano", "Salty": "Salgado",
        "Armor": "Armadura", "Accessory": "Acessório", "Acquisition": "Aquisição",
        "Acquisition details are not yet verified.": "Os detalhes de aquisição ainda não foram verificados.",
        "Acquisition unresolved": "Aquisição não esclarecida", "Activation": "Ativação",
        "Advanced upgrades and compatibility": "Aprimoramentos avançados e compatibilidade",
        "Ammo modes": "Modos de munição", "Ammunition": "Munição", "Armor set": "Conjunto de armadura",
        "Arrows": "Flechas", "Attack profiles": "Perfis de ataque", "Attack-applied": "Aplicado pelo ataque",
        "Available": "Disponível", "Badge / medallion": "Insígnia / medalhão", "Best damage": "Melhor dano",
        "Block damage multiplier": "Multiplicador de dano ao bloquear", "Block stamina cost": "Custo de vigor ao bloquear",
        "Block stamina regeneration": "Regeneração de vigor ao bloquear", "Blocking": "Bloqueio",
        "Boss drop": "Saque de chefe", "Bow": "Arco", "Charge time": "Tempo de carga",
        "Charged": "Carregado", "Charged range": "Alcance carregado", "Charged stamina": "Vigor da carga",
        "Close": "Fechar", "Club": "Clava",
    },
}

# Nombres editoriales de equipo revisados por ID. La fuente visible se
# comprueba además del ID para impedir que una revisión siga a otro objeto.
EQUIPMENT_ID_REVIEWS = {
    parts[0]: (parts[1], parts[2])
    for line in """
BP_Equippable_Fuzzy_Armor|Fuzzy Armor|Armadura felpuda
ChestPotatoBug|Chest Potato Bug|Peitoral de bicho-da-batata
FistsNorthern|Fists Northern|Punhos do norte
HeadPotatoBug|Head Potato Bug|Elmo de bicho-da-batata
LegsPotatoBug|Legs Potato Bug|Perneiras de bicho-da-batata
OminentBadgeCustomerSatisfaction|Ominent Badge Customer Satisfaction|Crachá Ominent de satisfação do cliente
OminentBadgeLegal|Ominent Badge Legal|Crachá Ominent do departamento jurídico
OminentBadgeMouthFeel|Ominent Badge Mouth Feel|Crachá Ominent de sensação bucal
OminentBadgeOfficeSupplies|Ominent Badge Office Supplies|Crachá Ominent de material de escritório
OminentBadgeWaspDen|Ominent Badge Wasp Den|Crachá Ominent do ninho de vespas
OminentBioMedical|Ominent Bio Medical|Ominent: biomedicina
OminentEcoExploitation|Ominent Eco Exploitation|Ominent: exploração ecológica
OminentMyrmecologist|Ominent Myrmecologist|Ominent: mirmecologista
OminentRanger|Ominent Ranger|Ominent: patrulheiro
OminentToxicology|Ominent Toxicology|Ominent: toxicologia
ShieldShellShocker|Shield Shell Shocker|Escudo Shell Shocker
AccessoryBroodmother|Accessory Broodmother|Acessório: Mãe da Ninhada
AccessoryCentipede|Centipede Trinket|Berloque de centopeia
AccessoryMantisLowLifeCrit|Accessory Mantis Low Life Crit|Acessório: Crítico com pouca vida do louva-a-deus
AccessorySteal|Accessory Steal|Acessório: Roubo
AccessoryTarantulaLeech|Accessory Tarantula Leech|Acessório: Drenagem de vida da tarântula
AccessoryTermite|Termite King Trinket|Berloque do Rei dos Cupins
AccessoryThistle|Accessory Thistle|Acessório: Cardo
AccessoryTickFang|Accessory Tick Fang|Acessório: Presa de carrapato
AccessoryToenail|Accessory Toenail|Acessório: Unha do pé
AccessoryWaspQueen|Accessory Wasp Queen|Acessório: Rainha das Vespas
AccessoryWidowling|Accessory Widowling|Acessório: Filhote de viúva
AntClub|Ant Club|Clava de formiga
BombGas|Bomb Gas|Bomba de gás
BombSour|Bomb Sour|Bomba azeda
BombSourUnique|Bomb Sour Unique|Bomba azeda (variante única)
Bow|Bow|Arco
BowCricket|Bow Cricket|Arco de grilo
BowCricketUnique|Bow Cricket Unique|Arco de grilo (variante única)
BowSpiderOrb|Bow Spider Orb|Arco de aranha-tecedeira
BowSpiderOrbUnique|Bow Spider Orb Unique|Arco de aranha-tecedeira (variante única)
BowSpiderWolf|Bow Spider Wolf|Arco de aranha-lobo
BowTarantula|Bow Tarantula|Arco de tarântula
ChestAcorn|Chest Acorn|Peitoral de bolota
ChestAnt|Chest Ant|Peitoral de formiga
ChestAntBlack|Chest Ant Black|Peitoral de formiga-preta
ChestBee|Chest Bee|Peitoral de abelha
ChestBombardier|Chest Bombardier|Peitoral de bombardeiro
ChestButterflyBlue|Chest Butterfly Blue|Peitoral de borboleta-azul
ChestCentipede|Centipede Chestpiece|Peitoral de centopeia
ChestClover|Chest Clover|Peitoral de trevo
ChestCockroach|Chest Cockroach|Peitoral de barata
ChestCricket|Chest Cricket|Peitoral de grilo
ChestDivingSuit|Chest Diving Suit|Peitoral de mergulho
ChestEarwig|Chest Earwig|Peitoral de tesourinha
ChestFuzzyParka|Chest Fuzzy Parka|Parca felpuda
ChestGrub|Chest Grub|Peitoral de larva
ChestKoi|Chest Koi|Peitoral de carpa-koi
ChestLadybug|Chest Ladybug|Peitoral de joaninha
ChestLizard|Chest Lizard|Peitoral de lagarto
ChestPrayingMantis|Chest Praying Mantis|Peitoral de louva-a-deus
ChestRustBeetle|Chest Rust Beetle|Peitoral de besouro da ferrugem
ChestScorpionNorthern|Chest Scorpion Northern|Peitoral de escorpião-do-norte
ChestScorpionStriped|Chest Scorpion Striped|Peitoral de escorpião-listrado
ChestSnail|Chest Snail|Peitoral de caracol
ChestSnailShocker|Chest Snail Shocker|Peitoral de caracol elétrico
ChestSnake|Chest Snake|Peitoral de cobra
ChestSpider|Chest Spider|Peitoral de aranha
ChestSpiderWolf|Chest Spider Wolf|Peitoral de aranha-lobo
ChestTarantula|Chest Tarantula|Peitoral de tarântula
ChestTermite|Termite Chestpiece|Peitoral de cupim
ChestToeBiter|Chest Toe Biter|Peitoral de barata-d'água
ChestWasp|Chest Wasp|Peitoral de vespa
ClubLizard|Club Lizard|Clava de lagarto
CockroachClub|Cockroach Club|Clava de barata
DaggersWeaverFang|Daggers Weaver Fang|Adagas de presas de tecedeira
DaggersWolfFang|Daggers Wolf Fang|Adagas de presas de aranha-lobo
EarwigSickles|Earwig Sickles|Foices de tesourinha
EarwigSicklesUnique|Earwig Sickles Unique|Foices de tesourinha (variante única)
FistsMitey|Fists Mitey|Punhos de ácaro
FistsScorpionStriped|Fists Scorpion Striped|Punhos de escorpião-listrado
FistsWoolly|Fists Woolly|Punhos lanosos
FistsWoollyUnique|Fists Woolly Unique|Punhos lanosos (variante única)
Flippers|Flippers|Nadadeiras
Harpoon|Harpoon|Arpão
HeadAcorn|Head Acorn|Elmo de bolota
HeadAnt|Head Ant|Elmo de formiga
HeadAntBlack|Head Ant Black|Elmo de formiga-preta
HeadBee|Head Bee|Elmo de abelha
HeadBombardier|Head Bombardier|Elmo de bombardeiro
HeadButterflyBlue|Head Butterfly Blue|Elmo de borboleta-azul
HeadCentipede|Centipede Headpiece|Elmo de centopeia
HeadClover|Head Clover|Elmo de trevo
HeadCockroach|Head Cockroach|Elmo de barata
HeadCricket|Head Cricket|Elmo de grilo
HeadCrowArcher|Head Crow Archer|Elmo de arqueiro corvo
HeadDivingSuit|Head Diving Suit|Elmo de mergulho
HeadEarwig|Head Earwig|Elmo de tesourinha
HeadEyepatch|Head Eyepatch|Tapa-olho
HeadFirefly|Head Firefly|Elmo de vaga-lume
HeadFoilHat|Head Foil Hat|Chapéu de folha metálica
HeadFuzzy|Head Fuzzy|Elmo felpudo
HeadGrub|Head Grub|Elmo de larva
HeadKoi|Head Koi|Elmo de carpa-koi
HeadLadybug|Head Ladybug|Elmo de joaninha
HeadLizard|Head Lizard|Elmo de lagarto
HeadLuckyHat|Head Lucky Hat|Chapéu da sorte
HeadMite|Head Mite|Elmo de ácaro
HeadPrayingMantis|Head Praying Mantis|Elmo de louva-a-deus
HeadRustBeetle|Head Rust Beetle|Elmo de besouro da ferrugem
HeadScorpionNorthern|Head Scorpion Northern|Elmo de escorpião-do-norte
HeadScorpionStriped|Head Scorpion Striped|Elmo de escorpião-listrado
HeadSnail|Head Snail|Elmo de caracol
HeadSnailShocker|Head Snail Shocker|Elmo de caracol elétrico
HeadSnake|Head Snake|Elmo de cobra
HeadSpider|Head Spider|Elmo de aranha
HeadSpiderWolf|Head Spider Wolf|Elmo de aranha-lobo
HeadTarantula|Head Tarantula|Elmo de tarântula
HeadTermite|Termite Headpiece|Elmo de cupim
HeadToeBiter|Head Toe Biter|Elmo de barata-d'água
HeadWasp|Head Wasp|Elmo de vespa
KatanaSpicy|Katana Spicy|Katana picante
KatangaSour|Katanga Sour|Katanga azeda
LegsAcorn|Legs Acorn|Perneiras de bolota
LegsAnt|Legs Ant|Perneiras de formiga
LegsAntBlack|Legs Ant Black|Perneiras de formiga-preta
LegsAphid|Legs Aphid|Perneiras de pulgão
LegsBee|Legs Bee|Perneiras de abelha
LegsBombardier|Legs Bombardier|Perneiras de bombardeiro
LegsButterflyBlue|Legs Butterfly Blue|Perneiras de borboleta-azul
LegsCentipede|Centipede Leggings|Perneiras de centopeia
LegsClover|Legs Clover|Perneiras de trevo
LegsCockroach|Legs Cockroach|Perneiras de barata
LegsCricket|Legs Cricket|Perneiras de grilo
LegsDivingSuit|Legs Diving Suit|Perneiras de mergulho
LegsEarwig|Legs Earwig|Perneiras de tesourinha
LegsFuzzyMukluks|Legs Fuzzy Mukluks|Botas felpudas
LegsGrub|Legs Grub|Perneiras de larva
LegsKoi|Legs Koi|Perneiras de carpa-koi
LegsLadybug|Legs Ladybug|Perneiras de joaninha
LegsLizard|Legs Lizard|Perneiras de lagarto
LegsPrayingMantis|Legs Praying Mantis|Perneiras de louva-a-deus
LegsRustBeetle|Legs Rust Beetle|Perneiras de besouro da ferrugem
LegsScorpionNorthern|Legs Scorpion Northern|Perneiras de escorpião-do-norte
LegsScorpionStriped|Legs Scorpion Striped|Perneiras de escorpião-listrado
LegsSnail|Legs Snail|Perneiras de caracol
LegsSnailShocker|Legs Snail Shocker|Perneiras de caracol elétrico
LegsSnake|Legs Snake|Perneiras de cobra
LegsSpider|Legs Spider|Perneiras de aranha
LegsSpiderWolf|Legs Spider Wolf|Perneiras de aranha-lobo
LegsTarantula|Legs Tarantula|Perneiras de tarântula
LegsTermite|Termite Leggings|Perneiras de cupim
LegsToeBiter|Legs Toe Biter|Perneiras de barata-d'água
LegsWasp|Legs Wasp|Perneiras de vespa
PaintGun|Paint Gun|Lançador de tinta
Popsickle|Popsickle|Picolé
RapierMosquito|Rapier Mosquito|Rapieira de mosquito
RapierMosquitoTiger|Rapier Mosquito Tiger|Rapieira de mosquito-tigre
Rebreather|Rebreather|Respirador
RomanCandle|Roman Candle|Vela romana
ScytheToeBiter|Scythe Toe Biter|Foice de barata-d'água
ShieldAntBlack|Shield Ant Black|Escudo de formiga-preta
ShieldAntRed|Shield Ant Red|Escudo de formiga-vermelha
ShieldBombardier|Shield Bombardier|Escudo de bombardeiro
ShieldKoi|Shield Koi|Escudo de carpa-koi
ShieldLadybug|Shield Ladybug|Escudo de joaninha
ShieldLadybugUnique|Shield Ladybug Unique|Escudo de joaninha (variante única)
ShieldLizard|Shield Lizard|Escudo de lagarto
ShieldWeevil|Shield Weevil|Escudo de gorgulho
Spear|Spear|Lança
SpearLarva|Spear Larva|Lança de larva
SpearLarvaUnique|Spear Larva Unique|Lança de larva (variante única)
SpearTarantula|Spear Tarantula|Lança de tarântula
SpearTier2|Spear Tier2|Lança (patamar 2)
SpearTier3|Spear Tier3|Lança (patamar 3)
StaffCentipede|Centipede Staff|Cajado de centopeia
StaffMintTier2|Staff Mint Tier2|Cajado de menta (patamar 2)
StaffMintTier3Unique|Staff Mint Tier3 Unique|Cajado de menta (patamar 3) (variante única)
StaffSourTier3|Staff Sour Tier3|Cajado azedo (patamar 3)
StaffSourTier3Unique|Staff Sour Tier3 Unique|Cajado azedo (patamar 3) (variante única)
StaffSpicyTier2|Staff Spicy Tier2|Cajado picante (patamar 2)
StaffSpicyTier2Unique|Staff Spicy Tier2 Unique|Cajado picante (patamar 2) (variante única)
SwordAntBlack|Sword Ant Black|Espada de formiga-preta
SwordAntRed|Sword Ant Red|Espada de formiga-vermelha
SwordAntRedUnique|Sword Ant Red Unique|Espada de formiga-vermelha (variante única)
SwordToenail|Sword Toenail|Espada de unha do pé
SwordToenailUnique|Sword Toenail Unique|Espada de unha do pé (variante única)
TaztTaser|Tazt Taser|Taser Taz.T
TickClub|Tick Club|Clava de carrapato
TickClubUnique|Tick Club Unique|Clava de carrapato (variante única)
TridentBone|Trident Bone|Tridente de osso
UnqiueTazTArm|Unqiue Taz T Arm|Braço Taz.T (variante única)
WarhammerPebblet|Warhammer Pebblet|Martelo de guerra de pedrinha
WarhammerSpicyUnique|Warhammer Spicy Unique|Martelo de guerra picante (variante única)
""".strip().splitlines()
    if (parts := line.split("|")) and len(parts) == 3
}

# Revisión del texto de interfaz. No modifica el módulo ni el comportamiento
# Revisión del texto de interfaz. No modifica el módulo ni el comportamiento
# de Scanner. Los textos legales largos permanecen para revisión del titular.
UI_REVIEWS = {
    "ui:ccLicenseButton": ("CC BY-SA license", "Licença CC BY-SA"),
    "ui:footerText": ("©2026 ByteShark_dev\nFan-made application", "©2026 ByteShark_dev\nAplicativo de fãs"),
    "dynamic:scannerAnalysisTemporaryMessage": ("The smart analysis failed temporarily. No token was charged.", "A análise inteligente falhou temporariamente. Nenhum token foi cobrado."),
    "dynamic:scannerAnalyzing": ("Analyzing creature…", "Analisando criatura…"),
    "dynamic:scannerApproximateResult": ("Approximate result", "Resultado aproximado"),
    "dynamic:scannerAvailableInBothGames": ("Available in G1/G2", "Disponível em G1/G2"),
    "dynamic:scannerChooseGameMessage": ("{name} exists in both games. Do you want Grounded 1 or Grounded 2?", "{name} existe nos dois jogos. Você quer Grounded 1 ou Grounded 2?"),
    "dynamic:scannerChooseGameTitle": ("Which version should I open?", "Qual versão devo abrir?"),
    "dynamic:scannerComingSoonMessage": ("Creature Scanner is being refined and will return in a future update.", "O escâner de criaturas está sendo aprimorado e voltará em uma atualização futura."),
    "dynamic:scannerComingSoonTitle": ("Available soon", "Disponível em breve"),
    "dynamic:scannerDailyLimitReachedMessage": ("Daily scanner limit reached. Try again tomorrow.", "Você atingiu o limite diário de análises. Tente novamente amanhã."),
    "dynamic:scannerDetectedLabelsTitle": ("Detected labels", "Rótulos detectados"),
    "dynamic:scannerDetectedWebTitle": ("Detected web entities", "Entidades detectadas na web"),
    "dynamic:scannerGenericErrorMessage": ("Something went wrong while analyzing the creature.", "Algo deu errado ao analisar a criatura."),
    "dynamic:scannerImageTooLargeMessage": ("That image is still too large. Try a simpler capture.", "A imagem ainda é muito grande. Tente uma captura mais simples."),
    "dynamic:scannerManualSearchAction": ("Search manually", "Buscar manualmente"),
    "dynamic:scannerMultipleCreaturesMessage": ("The image may contain multiple creatures. Choose the correct match.", "A imagem pode conter várias criaturas. Escolha a correspondência correta."),
    "dynamic:scannerNeedsInternet": ("This feature works on-device and does not need internet.", "Este recurso funciona no dispositivo e não precisa de internet."),
    "dynamic:scannerNetworkErrorMessage": ("I could not reach the scanner service. Check your internet and try again.", "Não foi possível acessar o serviço de análise. Verifique sua conexão e tente novamente."),
    "dynamic:scannerNoDetectedLabels": ("No labels returned.", "Nenhum rótulo retornado."),
    "dynamic:scannerNoMatchMessage": ("I could not identify this creature. Try again with a clearer image.", "Não foi possível identificar esta criatura. Tente novamente com uma imagem mais nítida."),
    "dynamic:scannerNoTokensMessage": ("No scanner tokens remaining.", "Não há tokens de análise restantes."),
    "dynamic:scannerPermissionDeniedMessage": ("Camera or photo access was denied. Enable it in system settings to use Scanner Beta.", "O acesso à câmera ou às fotos foi negado. Ative-o nas configurações do sistema para usar o Scanner Beta."),
    "dynamic:scannerPickImageAction": ("Choose image", "Escolher imagem"),
    "dynamic:scannerPossibleCreaturesTitle": ("Possible creatures", "Possíveis criaturas"),
    "dynamic:scannerRemoteAnalyzeAction": ("Smart beta analysis", "Análise inteligente beta"),
    "dynamic:scannerRemoteBetaNotice": ("Beta: it can be wrong.", "Beta: o resultado pode estar errado."),
    "dynamic:scannerRemotePrivacyNotice": ("Smart analysis sends the image to a ByteShark server to identify possible creatures.", "A análise inteligente envia a imagem a um servidor da ByteShark para identificar possíveis criaturas."),
    "dynamic:scannerRemoteTitle": ("Smart Scanner Beta", "Escâner inteligente Beta"),
    "dynamic:scannerRequestIdMessage": ("Diagnostic ID: {requestId}", "ID de diagnóstico: {requestId}"),
    "dynamic:scannerRetryAction": ("Try again", "Tentar novamente"),
    "dynamic:scannerServerBusyMessage": ("The scanner service is busy. Try again in a moment.", "O serviço de análise está ocupado. Tente novamente em instantes."),
    "dynamic:scannerSetupRequiredMessage": ("Creature Scanner is not configured yet.", "O escâner de criaturas ainda não foi configurado."),
    "dynamic:scannerTakePhotoAction": ("Take photo", "Tirar foto"),
    "dynamic:scannerTimeoutMessage": ("The scan took too long. Try again in a moment.", "A análise demorou demais. Tente novamente em instantes."),
    "dynamic:scannerTitle": ("Creature Scanner", "Escâner de criaturas"),
    "dynamic:scannerTokensRemaining": ("Tokens: {tokens} remaining. Daily: {usedToday}/{dailyLimit}.", "Tokens restantes: {tokens}. Uso diário: {usedToday}/{dailyLimit}."),
    "dynamic:scannerTryAnotherImageAction": ("Try another image", "Tentar outra imagem"),
}

for game in ("g1", "g2"):
    REVIEWS[f"{game}/bossPhases/label"] = {f"Phase {n}": f"Fase {n}" for n in (1, 2, 3)}
    REVIEWS[f"{game}/lootTransformations/description"] = {
        "If the creature is killed with salty damage, compatible meat can become jerky.":
            "Se a criatura morrer por dano salgado, a carne compatível pode virar carne seca.",
        "If the creature is killed with spicy damage or a verified heat effect, compatible meat can become cooked meat.":
            "Se a criatura morrer por dano picante ou por um efeito de calor verificado, a carne compatível pode virar carne cozida.",
    }


for family, translations in {**COMBAT_REVIEWS, **LOOT_REVIEWS}.items():
    REVIEWS.setdefault(family, {}).update(translations)


def review(write=False):
    current = pt.manifest()
    memory = pt.read(pt.MEMORY)
    changes = Counter()
    for line in CREATURE_EDITORIAL.strip().splitlines():
        identity, expected, target = line.split("|")
        key = f"creature:{identity}/name"
        row = memory["entries"].get(key)
        source = current["entries"].get(key)
        if not row or row.get("status") != "draft":
            continue
        if (row.get("origin") != "editorial_draft" or row.get("reviewNote") or not source
                or source["source"] != expected or (row["source_sha256"], row["context"]) !=
                (source["source_sha256"], source["context"])):
            raise ValueError(f"Nombre editorial incompatible: {key}")
        row.update(translation=target, status="approved", reviewed_by="codex_editorial_review",
                   reviewBasis="source_context_editorial_ptbr", reviewScope=f"creature_id:{identity}")
        changes["creature/editorial"] += 1
    native = {**pt.read(pt.NATIVE)["entries"], **pt.item_memory(current)}
    native_reviews = memory.setdefault("nativeEditorialReviews", {})
    native_batch = [(f"creature:{identity}/name", native_id, expected, target)
                    for identity, native_id, expected, target in
                    (line.split("|") for line in filter(None, CREATURE_NATIVE.strip().splitlines()))]
    native_batch.extend(line.split("|") for line in filter(None, NATIVE_ITEMS.strip().splitlines()))
    for key, native_id, expected, target in native_batch:
        if key in native_reviews:
            continue
        row = native.get(key)
        source = current["entries"].get(key)
        if (not row or row.get("origin") != "native_label" or row.get("reviewNote") or not source
                or row.get("native_ref", {}).get("nativeId") != native_id
                or source["source"] != expected or row["translation"] != target
                or (row["source_sha256"], row["context"]) != (source["source_sha256"], source["context"])
                or key in memory.get("nativeReviewNotes", {})):
            raise ValueError(f"Nombre nativo incompatible: {key}")
        native_reviews[key] = {"source_sha256": row["source_sha256"], "context": row["context"],
                               "translation_sha256": pt.l10n.sha(target),
                               "reviewed_by": "codex_editorial_review"}
        changes["creature/native" if key.startswith("creature:") else "item/native"] += 1
    key = "creature:g2_buggy_toe_biter/name"
    derived_reviews = memory.setdefault("derivedEditorialReviews", {})
    if key not in derived_reviews:
        row = pt.item_memory(current)[key]
        source = current["entries"][key]
        if (row["origin"] != "editorial_draft" or row.get("suffixOrigin") != "editorial"
                or row["native_ref"]["nativeId"] != "ToeBiter_Nymph_Buggy"
                or source["source"] != "Toe-biter Nymph Buggy"
                or row["translation"] != "Filhote de Barata-d'Água (montaria)"):
            raise ValueError("La etiqueta base o el sufijo editorial de la montura cambió")
        derived_reviews[key] = {"nativeId": row["native_ref"]["nativeId"],
                                "source_sha256": row["source_sha256"], "context": row["context"],
                                "translation_sha256": pt.l10n.sha(row["translation"]),
                                "reviewed_by": "codex_editorial_review"}
        changes["creature/derived"] += 1
    for key, row in memory["entries"].items():
        source = current["entries"].get(key)
        match = re.fullmatch(r"g2:equipment/(?:items|armorSets)/@id=([^/]+)/name", key)
        if (match and match[1] in EQUIPMENT_ID_REVIEWS and source
                and row.get("identityResolution") and row.get("status") == "draft"
                and not row.get("reviewNote")):
            expected, target = EQUIPMENT_ID_REVIEWS[match[1]]
            if (source["source"] != expected or
                    (row["source_sha256"], row["context"]) != (source["source_sha256"], source["context"])):
                raise ValueError(f"Identidad editorial cambiada: {key}")
            row.update(translation=target, status="approved", reviewed_by="codex_editorial_review",
                       reviewBasis="source_context_editorial_ptbr", reviewScope=f"equipment_id:{match[1]}")
            changes["equipment_id"] += 1
            continue
        surface = ("effect/description" if key.startswith("effect:") and key.endswith("/description")
                   else pt.surface(key))
        if (source and surface in SURFACE_REVIEWS and row.get("origin") == "editorial_draft"
                and row.get("status") == "draft" and not row.get("reviewNote")
                and source["source"] in SURFACE_REVIEWS[surface]):
            if (row["source_sha256"], row["context"]) != (source["source_sha256"], source["context"]):
                raise ValueError(f"Contexto cambiado: {key}")
            row.update(translation=SURFACE_REVIEWS[surface][source["source"]], status="approved",
                       reviewed_by="codex_editorial_review", reviewBasis="source_context_editorial_ptbr",
                       reviewScope=surface)
            changes[surface] += 1
            continue
        if key in UI_REVIEWS and row.get("status") == "draft" and not row.get("reviewNote"):
            expected, target = UI_REVIEWS[key]
            if not source or source["source"] != expected or (
                    row["source_sha256"], row["context"]) != (
                    source["source_sha256"], source["context"]):
                raise ValueError(f"Fuente de interfaz cambiada: {key}")
            row.update(translation=target, status="approved", reviewed_by="codex_editorial_review",
                       reviewBasis="source_context_editorial_ptbr")
            changes[key.split(":", 1)[0]] += 1
            continue
        family = pt.reuse_family(key)
        if (not source or row.get("origin") != "editorial_draft" or row.get("status") != "draft"
                or row.get("reviewNote") or family not in REVIEWS):
            continue
        target = REVIEWS[family].get(source["source"])
        if target is None:
            continue
        if (row["source_sha256"], row["context"]) != (source["source_sha256"], source["context"]):
            raise ValueError(f"Contexto cambiado: {key}")
        row.update(translation=target, status="approved", reviewed_by="codex_editorial_review",
                   reviewBasis="source_context_editorial_ptbr", reviewScope=family)
        changes[family] += 1
    pt.validate_texts(current, memory)
    if write and changes:
        pt.dump(pt.MEMORY, memory)
    return changes


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    print(dict(review(args.write)))
