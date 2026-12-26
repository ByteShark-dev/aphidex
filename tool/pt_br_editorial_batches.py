#!/usr/bin/env python3
"""Prepara lotes editoriales pt-BR sin aprobarlos ni modificar datos de ejecución.

Los términos se aplican solo a fuentes inglesas exactas y superficies explícitas.
Los nombres resultantes son propuestas de la app, nunca etiquetas oficiales.
"""
import argparse
from collections import Counter

import pt_br_localization as pt


def pairs(text):
    return dict(line.split("|", 1) for line in text.strip().splitlines())


# Complementos de nombres de botín. Las expresiones completas prevalecen.
ENTITIES = pairs("""
Aphid|pulgão
Black Ant|formiga-preta
Black Ant Queen|rainha das formigas-pretas
Black Ox|besouro-rinoceronte-preto
Fire Ant|formiga-de-fogo
Fire Ant Queen|rainha das formigas-de-fogo
Red Ant|formiga-vermelha
Red Ant Queen|rainha das formigas-vermelhas
Crow|corvo
Dust Mite|ácaro-da-poeira
Green Shield Bug|percevejo-verde
Grub|larva
Broodmother|Mãe da Ninhada
Infected Broodmother|Mãe da Ninhada Infectada
Infected Ant|formiga infectada
Mantis|louva-a-deus
Moth|mariposa
Roly Poly|tatuzinho-de-jardim
Stinkbug|percevejo-fedorento
Tadpole|girino
Termite King|Rei dos Cupins
Tick|carrapato
Tiger Mosquito|mosquito-tigre
Wasp Queen|Rainha das Vespas
Weevil|gorgulho
Tarantula|tarântula
Snail|caracol
Caterpillar|lagarta
Boss Centipede|centopeia chefe
Firefly|vaga-lume
Lizard|lagarto
Scorpion Northern|escorpião-do-norte
Scorpion Striped|escorpião-listrado
Mantis Green|louva-a-deus-verde
Rust Beetle|besouro da ferrugem
Spider Wolf|aranha-lobo
Boss Spider|aranha chefe
Potato Beetle|besouro-da-batata
Orchid Mantis|louva-a-deus-orquídea
Water Flea|pulga-d'água
Termite Larva|larva de cupim
Mite Tick|ácaro-carrapato
Woolly Aphid|pulgão-lanoso
""")
PARTS = pairs("""
Chunk|Pedaço
Head|Cabeça
Pheromone|Feromônio
Horn|Chifre
Part|Parte
Mandibles|Mandíbulas
Egg|Ovo
Fuzz|Penugem
Scale|Escama
Shell|Carapaça
Fang|Presa
Venom|Veneno
Talon|Garra
Antenna|Antena
Leg|Perna
Claw|Garra
Stinger|Ferrão
Wing|Asa
Paper|Papel
Carapace|Carapaça
Trinket|Berloque
""")
LOOT = pairs("""
Aphid Honeydew|Melada de pulgão
Pet Memorial Aphid|Memorial de pulgão
Raw Aphid Meat|Carne crua de pulgão
Asst. Manager Keycard|Cartão do Gerente Assistente
Ant Pet Memorial|Memorial de formiga
Boiling Gland|Glândula fervente
Crow Feather Piece|Pedaço de pena de corvo
Crow Feather|Pena de corvo
Infused Spear|Lança infundida
Ominent Data Disk|Disco de dados Ominent
Apple Bits|Pedaços de maçã
Billy Hog Bite|Pedaço de Billy Hog
Cookie Sandwich Bits|Pedaços de sanduíche de biscoito
Pet Memorial Gnat|Memorial de mosquito
Green Shield Bug Parts|Partes de percevejo-verde
Super Stink Sack|Bolsa de fedor super
Grub Sludge|Lodo de larva
Raw Grub Meat|Carne crua de larva
Broodmother Infused Ooze|Gosma infundida da Mãe da Ninhada
Broodmother Venom|Veneno da Mãe da Ninhada
Infused Club|Clava infundida
Infused Dagger|Adaga infundida
Moldy Hoagie|Sanduíche mofado
Infected Broodmother Infused Ooze|Gosma infundida da Mãe da Ninhada Infectada
Infected Broodmother Trinket|Berloque da Mãe da Ninhada Infectada
Infected Chunk|Pedaço infectado
Infected Fang|Presa infectada
Infected Venom|Veneno infectado
Infused Blaster|Lançador infundido
Infused Sword|Espada infundida
Ladybird Shell|Carapaça de joaninha-ladradora
Insulating Larva Spike|Espinho isolante de larva
Infused Greatsword|Espadão infundido
Infused Hammer|Martelo infundido
Infused Axe|Machado infundido
Infused Scythe|Foice infundida
Candy Cornlet|Grão de milho-doce
Donut Chunk|Pedaço de rosquinha
Rotten Food|Comida podre
Twinkling Shell|Carapaça cintilante
Pond Moss|Musgo da lagoa
Lilypad Wax|Cera de vitória-régia
Raw Tadpole Meat|Carne crua de girino
Unstable Capacitor|Capacitor instável
Wasp Paper|Papel de vespa
Infused Bow|Arco infundido
Infused Crossbow|Besta infundida
Pet Memorial Weevil|Memorial de gorgulho
Raw Weevil Meat|Carne crua de gorgulho
Accessory Speed|Acessório de velocidade
Honeydew|Melada
Aphid Meat|Carne de pulgão
Pet Tombstone Aphid|Lápide de pulgão
Accessory Tarantula Venom|Acessório de veneno de tarântula
Snail Meat|Carne de caracol
Snail Slime|Gosma de caracol
Ant Mandibles Black|Mandíbulas de formiga-preta
Ant Egg Black|Ovo de formiga-preta
Accessory Charged Chill|Acessório de frio carregado
Accessory Spicy Aftershock|Acessório de tremor picante
Caterpillar Goop|Gosma de lagarta
Caterpillar Hide|Pele de lagarta
Caterpillar Meat|Carne de lagarta
Accessory Centipede|Acessório de centopeia
Cooked Pond Jockey Meat|Carne cozida de jóquei da lagoa
Cooked Tadpole Meat|Carne cozida de girino
Accessory Billy Hog|Acessório Billy Hog
Cockroach Milk|Leite de barata
Food Apple Pristine|Maçã intacta
Food Cookie Sandwich Pristine|Sanduíche de biscoito intacto
Food Hot Dog Pristine|Cachorro-quente intacto
Accessory Cricket|Acessório de grilo
Firefly Glow|Brilho de vaga-lume
Firefly Scale|Escama de vaga-lume
Snail Eye Stalk|Pedúnculo ocular de caracol
Fuzz Gnat|Penugem de mosquito
Gnat Meat|Carne de mosquito
Pet Tombstone Gnat|Lápide de mosquito
Stink Bug Gas Sack Super|Bolsa de gás de percevejo-fedorento super
Stinkbug Part Green Shield|Parte de percevejo-verde
Grub Goop|Gosma de larva
Grub Meat|Carne de larva
Accessory Lizard Spicy|Acessório picante de lagarto
Lizard Stone|Pedra de lagarto
Fuzz Mite|Penugem de ácaro
Mite Lawn Fang|Presa de ácaro-do-gramado
Accessory Scorpion Finale Venom|Acessório de veneno do ataque final do escorpião
Accessory Termite|Acessório de cupim
Termite Part King|Parte do Rei dos Cupins
Accessory Earwig|Acessório de tesourinha
Accessory Mantis Low Life Crit|Acessório de crítico do louva-a-deus com pouca vida
Mosquito Beak Tiger|Bico de mosquito-tigre
Accessory Toenail|Acessório de unha do pé
Accessory Broodmother|Acessório da Mãe da Ninhada
ORCChip|Chip O.R.C.
Ant Head|Cabeça de formiga
Ant Mandibles|Mandíbulas de formiga
Ant Part|Parte de formiga
Stink Bug Feelers|Antenas de percevejo-fedorento
Unstable Goo|Gosma instável
Taming Egg Toe Biter|Ovo de barata-d'água para domesticação
Food Candy Spicy|Doce picante
Tadpole Meat|Carne de girino
Accessory Tick Fang|Acessório de presa de carrapato
Pet Tombstone Weevil|Lápide de gorgulho
Weevil Meat|Carne de gorgulho
Accessory Frozen Droplet|Acessório de gota congelada
Fuzz Aphid Woolly|Penugem de pulgão-lanoso
Woolly Aphid Meat|Carne de pulgão-lanoso
Check the base species and the active infusion.|Confira a espécie base e a infusão ativa.
Reference: check the specific O.R.C. variant|Referência: confira a variante O.R.C. específica
Reference: varies by attacking faction|Referência: varia conforme a facção atacante
Can contribute to unlocking or upgrading Guard Dog|Pode contribuir para desbloquear ou melhorar Cão de Guarda
Can contribute to unlocking or upgrading Guard Dog.|Pode contribuir para desbloquear ou melhorar Cão de Guarda.
Reference: final progression defense|Referência: defesa final da progressão
Buried pond scales are a separate source.|As escamas enterradas na lagoa têm uma fonte separada.
Unlocks the Spicy Coaltana recipe|Desbloqueia a receita da Coaltana Picante
Awards the Ice Sickles and their recipe|Concede as Foices de Gelo e a receita delas
Check participating O.R.C. creatures for their specific loot.|Confira o botim específico das criaturas O.R.C. participantes.
""")

ACTIONS = pairs("""
Ant Throw|Arremesso de formiga
Burrow Ambush|Emboscada subterrânea
Pit Thrash|Varredura no fosso
Sand Fling|Arremesso de areia
Charged Shot|Disparo carregado
Overload Shock|Choque de sobrecarga
Triple laser wave|Onda tripla de laser
electric field|Campo elétrico
electric shock|Choque elétrico
aerial peck|Bicada aérea
downward sting|Ferroada descendente
Charged Stab|Estocada carregada
Head Shake|Sacudida de cabeça
Horn Stab|Estocada de chifre
Spin Headbutt|Cabeçada giratória
Web Attack|Ataque de teia
3 Upwards Shot|3 disparos para cima
360° laser burst|Rajada de laser de 360°
ORC Call|Chamado O.R.C.
platform attack|Ataque de plataforma
pulse discharge|Descarga de pulso
Dust Shot|Disparo de poeira
Acid Spit|Cuspe ácido
Header|Cabeçada
Luminous Slime Projectile|Projétil de gosma luminosa
Boop|Toque
Massive Toxic Cloud|Nuvem tóxica massiva
Summoning Roar|Rugido de invocação
Spore Bomb|Bomba de esporos
Dodge|Esquiva
Infected Gnat Explosion|Explosão de mosquito infectado
Disarming Boop|Toque desarmante
Back Buck|Coice traseiro
Side Slam|Impacto lateral
Spore Bomb Volley|Salva de bombas de esporos
Back Explosion|Explosão traseira
Combo Bite|Combo de mordidas
Infected Leap|Salto infectado
Infected Self-Destruct|Autodestruição infectada
Explosive 3-Combo Bite|Combo explosivo de 3 mordidas
Explosive Jump Attack|Ataque explosivo com salto
Explosive Spore Shot|Disparo explosivo de esporos
Gulp|Engolir
Slam Combo|Combo de impactos
Dodging Hop|Salto de esquiva
Assault|Investida
Healing Roar|Rugido curativo
aerial shake|Sacudida aérea
head blow|Golpe de cabeça
Frenzied Attack|Ataque frenético
Ravenous onslaught|Ataque voraz
Biting jump|Salto com mordida
Ant Summon O.R.C.|Invocação de formigas O.R.C.
Double X Strike|Golpe duplo em X
devastating jump|Salto devastador
scythe cut|Corte de foice
Heavy Boop|Toque pesado
Combo Poke|Combo de estocadas
Dust Cloud|Nuvem de poeira
Dust Gust|Rajada de poeira
Web Shot|Disparo de teia
double bite|Mordida dupla
loaded jaws|Mandíbulas carregadas
Armored Heal|Cura blindada
Charged Roll|Rolamento carregado
Head Sweep|Varredura de cabeça
Launch Roll|Rolamento de lançamento
3-Combo Hit|Combo de 3 golpes
Charged Jab|Jab carregado
Poisonous bite|Mordida venenosa
Sawdust Attack|Ataque de serragem
Acid Shot|Disparo ácido
Leeching Jump|Salto com drenagem de vida
3-Poke Combo|Combo de 3 estocadas
Support Scream|Grito de suporte
air frenzy|Frenesi aéreo
Gust|Rajada
Melee W Swarm|Corpo a corpo com enxame
Pond Jockey Water Dodge|Esquiva aquática de jóquei da lagoa
Beetle AOE|Área de efeito de besouro
Centipede Bodyslam|Impacto corporal de centopeia
Centipede Burrow Ground CA|Centopeia: escavação no solo (CA)
Centipede Burrow Wall CA|Centopeia: escavação na parede (CA)
Centipede Combo3|Centopeia: combo 3
Centipede Combo5|Centopeia: combo 5
Centipede Eat Larva Only|Centopeia: apenas devorar larva
Centipede Emerge Melee CA|Centopeia: emergir em combate corpo a corpo (CA)
Centipede Emerge CA|Centopeia: emergir (CA)
Centipede Go To Far Point CA|Centopeia: ir ao ponto distante (CA)
Centipede Take Path CA|Centopeia: seguir o trajeto (CA)
Centipede Unburrow Wall CA|Centopeia: sair da parede (CA)
Tayz T Pincher|Pinça TAYZ.T
Slam|Impacto
Spider Diving Bell Water Dodge|Esquiva aquática de aranha-mergulhadora
Firefly Range|Ataque a distância de vaga-lume
Ladybug Melee|Corpo a corpo de joaninha
Ladybug Power Attack|Ataque forte de joaninha
Mite Lunge|Investida de ácaro
Area Attack Transition|Transição de ataque em área
Aquatic dodge|Esquiva aquática
Termite King Bite Left|Mordida à esquerda do Rei dos Cupins
Termite King Multi Strike|Golpes múltiplos do Rei dos Cupins
Termite King Multi Strike 5|5 golpes do Rei dos Cupins
Termite King Power Attack|Ataque forte do Rei dos Cupins
Termite King Range|Ataque a distância do Rei dos Cupins
Termite King Sacrifice|Sacrifício do Rei dos Cupins
Praying Mantis Pounce|Bote de louva-a-deus
Praying Mantis Powerattack|Ataque forte de louva-a-deus
Praying Mantis Slash|Corte de louva-a-deus
Praying Mantis Stealth Jump Attack|Ataque de salto furtivo de louva-a-deus
Mosquito Tiger Dodge|Esquiva de mosquito-tigre
Toe Biter Adult Range|Ataque a distância de barata-d'água adulta
Toe Biter Adult Swim AOE|Área de efeito ao nadar de barata-d'água adulta
Toe Biter Adult Swim Combo5 A|Barata-d'água adulta: combo 5 A ao nadar
Toe Biter Adult Swim Power Attack|Ataque forte ao nadar de barata-d'água adulta
Toe Biter Adult Swim Range|Ataque a distância ao nadar de barata-d'água adulta
Toe Biter Water Dodge|Esquiva aquática de barata-d'água
Toe Biter Leviathan Range|Ataque a distância de leviatã barata-d'água
Wasp Stinger Shot|Disparo de ferrão de vespa
Wasp Drone Heal|Cura de vespa operária
Wasp Drone Stinger Shot|Disparo de ferrão de vespa operária
Earwig Range Attack|Ataque a distância de tesourinha
Earwig Tai Whip|Chicote Tai de tesourinha
Spider Jump Attack|Ataque com salto de aranha
Spider Wolf|Aranha-lobo
Spider Wolf Flurry|Sequência rápida de aranha-lobo
Spider Wolf Riposte Stance|Postura de resposta de aranha-lobo
Spider|Aranha
Spider Scripted Web Target|Alvo de teia programado da aranha
Spider Web|Teia de aranha
Spider Small|Aranha pequena
Spider Boss Triple Bite|Mordida tripla da aranha chefe
Spider Boss Lunge|Investida da aranha chefe
Spiderling|Filhote de aranha
Laser Attack|Ataque de laser
Termite Soldier Bite Left|Mordida à esquerda de cupim-soldado
Termite Soldier Bite Right|Mordida à direita de cupim-soldado
Termite Soldier Multi Strike|Golpes múltiplos de cupim-soldado
Termite Soldier Power Attack|Ataque forte de cupim-soldado
Termite Soldier Sacrifice|Sacrifício de cupim-soldado
Termite Soldier Shout|Grito de cupim-soldado
Termite Worker Bite Left|Mordida à esquerda de cupim-operário
Termite Worker Bite Right|Mordida à direita de cupim-operário
Termite Worker Lunge|Investida de cupim-operário
Termite Worker Range|Ataque a distância de cupim-operário
Laser Attack Long|Ataque de laser longo
Evil Weevil Death|Morte de gorgulho maligno
Toe Biter Leviathan Egg Range|Ataque de ovos a distância de leviatã barata-d'água
Toe Biter Leviathan Spawn Nymphs|Invocação de ninfas de leviatã barata-d'água
Ant Worker|Formiga-operária
Waterboatman Flee|Fuga de notonecta
Wooly Aphid Chill|Frio de pulgão-lanoso
""")


# Rótulos de métricas do catálogo. Os valores são copiados literalmente.
METRICS = pairs("""
Bite|Mordida
Charged Bite|Mordida carregada
3-Combo Bite|Combo de 3 mordidas
5-Combo Bite|Combo de 5 mordidas
Stunning Bite|Mordida atordoante
Jump|Salto
Ranged Shot|Disparo à distância
Scream|Grito
Hit|Golpe
Side Hit|Golpe lateral
Back Buck|Coice traseiro
Combo Bite|Combo de mordidas
Quick shot|Disparo rápido
Charged shot|Disparo carregado
Charged Sting|Ferroada carregada
Charged Lunge|Investida carregada
Web Attack|Ataque de teia
Gas Leap|Salto de gás
3-hit combo|Combo de 3 golpes
5-hit combo|Combo de 5 golpes
Charged pounce|Bote carregado
Jump attack|Ataque com salto
Dodge|Esquiva
Spore Shot|Disparo de esporos
Running Charge|Investida correndo
Slash|Corte
Pounce|Bote
Poke|Estocada
Combo Poke|Combo de estocadas
Loop Divebomb|Mergulho em arco
Head Sweep|Varredura de cabeça
Charged Roll|Rolamento carregado
Launch Roll|Rolamento de lançamento
3-Combo Hit|Combo de 3 golpes
Charged Jab|Jab carregado
Sting|Ferroada
Stinger Shot|Disparo de ferrão
Ant Throw|Arremesso de formiga
Sand Fling|Arremesso de areia
Pit Thrash|Varredura no fosso
Charged Shot|Disparo carregado
Overload Shock|Choque de sobrecarga
Laser pillar|Pilar de laser
Shock pillar|Pilar elétrico
Combo Sting|Combo de ferroadas
Pollen Cloud|Nuvem de pólen
Rock Throw|Arremesso de pedra
Horn Stab|Estocada de chifre
Charged Stab|Estocada carregada
Head Shake|Sacudida de cabeça
Spin Headbutt|Cabeçada giratória
Nibble|Mordiscada
Close-Range Spray|Jato de curto alcance
3 Upwards Shot|3 disparos para cima
Small turret shots|Disparos de torretas pequenas
Corner turret shots|Disparos de torretas dos cantos
Overload shock|Choque de sobrecarga
Green laser|Laser verde
Acid Spit|Cuspe ácido
Spore Bomb|Bomba de esporos
Side lunge|Investida lateral
Fungal bomb rain|Chuva de bombas fúngicas
Strange spore egg|Ovo estranho de esporos
Gnat explosion|Explosão de mosquito
Spore shot|Disparo de esporos
Spore Bombs|Bombas de esporos
Back Explosion|Explosão traseira
Self-Destruct|Autodestruição
Explosive 3-Combo Bite|Combo explosivo de 3 mordidas
Explosive Jump|Salto explosivo
Slam Combo|Combo de impactos
Punch|Soco
Combo punch|Combo de socos
Overhead smash|Esmagamento de cima
Spore toss|Arremesso de esporos
Back explosions|Explosões traseiras
Web shot|Disparo de teia
Charged strike|Golpe carregado
Combo slam|Combo de impactos
Ground shred|Rasgo no solo
Vertical shockwave|Onda de choque vertical
Charged strike unearth|Golpe carregado ao emergir
Escape leap|Salto de fuga
Divebomb Headbutt|Cabeçada em mergulho
Dust Gust|Rajada de poeira
Dust Cloud|Nuvem de poeira
Gas Cloud|Nuvem de gás
Sawdust Attack|Ataque de serragem
Acid Shot|Disparo ácido
Sting combo|Combo de ferroadas
Charged sting|Ferroada carregada
Poison bomb|Bomba de veneno
Poison barrage|Barragem de veneno
Tired land|Pouso cansado
Jump Attack|Ataque com salto
Water shot|Disparo de água
Charged Strike|Golpe carregado
Combo Slam|Combo de impactos
Ground Shred|Rasgo no solo
Vertical Shockwave|Onda de choque vertical
Charged Strike Unearth|Golpe carregado ao emergir
Escape Leap|Salto de fuga
""")
for prefix, translated in (("Roamer", "Errante"), ("Pit", "Fosso")):
    for label in ("Bite", "Charged Bite", "Burrow", "Ant Throw", "Sand Fling", "Pit Thrash"):
        if label == "Burrow":
            METRICS[prefix + " - " + label] = translated + " - Escavação"
        else:
            METRICS[prefix + " - " + label] = translated + " - " + METRICS[label]


def metrics_translation(source):
    import re
    lines = source.split("\\n") if "\\n" in source else source.split("\n")
    output = []
    for line in lines:
        match = re.fullmatch(r"(.+): ([-~]?\d+(?:\.\d+)?)(\.?)", line)
        if not match or match[1] not in METRICS:
            return None
        output.append(METRICS[match[1]] + ": " + match[2] + match[3])
    return "\n".join(output)



def loot_translation(source):
    if source in LOOT:
        return LOOT[source]
    for part, translated in sorted(PARTS.items(), key=lambda pair: -len(pair[0])):
        suffix = " " + part
        if source.endswith(suffix) and source[:-len(suffix)] in ENTITIES:
            return translated + " de " + ENTITIES[source[:-len(suffix)]]
    return None


def action_translation(source):
    if source in ACTIONS:
        return ACTIONS[source]
    # Solo formatos numéricos completos cuyo significado está definido.
    import re
    match = re.fullmatch(r"Combo (\d+)(?: ([ABX]))?", source)
    if match:
        return "Combo " + match[1] + (" " + match[2] if match[2] else "")
    match = re.fullmatch(r"Combo (\d+) (XRange)", source)
    if match:
        return "Combo " + match[1] + " XRange"
    match = re.fullmatch(r"(.+) (Burst )?Homing Projectile[s]? (\d+) Projectiles?", source)
    if match and match[1] in ("Pond Jockey Ancient", "Pond Jockey"):
        entity = "jóquei antigo da lagoa" if "Ancient" in match[1] else "jóquei da lagoa"
        return "Projétil teleguiado" + (" em salva" if match[2] else "") + f" de {entity} ({match[3]})"
    return None


def propose(current, memory):
    seeds = {}
    for key, row in sorted(current["entries"].items()):
        if key in memory["entries"]:
            continue
        family = pt.reuse_family(key)
        if not family:
            continue
        source = row["source"]
        if family.endswith(("/loot/item", "/advancedLootTable/item")):
            translation = loot_translation(source)
            method = "controlled_loot_name"
        elif family.endswith("/combatStats/attackDamageSummary") or family.endswith("/combatStats/attackDamageSummary/en"):
            translation = metrics_translation(source)
            method = "controlled_combat_summary"
        elif family.endswith(("/attacks/name", "/abilities/name")):
            translation = action_translation(source)
            method = "controlled_action_name"
        else:
            continue
        if not translation:
            continue
        group = (family, row["source_sha256"])
        if group not in seeds:
            seeds[group] = (key, {
                "source_sha256": row["source_sha256"], "context": row["context"],
                "translation": translation, "origin": "editorial_draft",
                "status": "draft", "method": method,
            })
    return dict(seeds.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    current = pt.manifest()
    editorial = pt.read(pt.MEMORY)
    combined = pt.combined(current)
    additions = propose(current, combined)
    pt.validate_texts(current, {"entries": additions})
    if args.write:
        editorial["entries"].update(additions)
        pt.dump(pt.MEMORY, editorial)
    print(dict(Counter(row["method"] for row in additions.values())))


if __name__ == "__main__":
    main()
