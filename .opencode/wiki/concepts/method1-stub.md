Status: Rejected

# Genetic Combat AI in Luau - Full Conversation Summary

## Goal

Create a Roblox combat AI using Luau that can train itself and improve through fighting.

Three possible approaches were discussed:

1. Genetic Algorithm
2. Reinforcement Learning (Q-Learning)
3. Neural Networks

---

# 1. Genetic Algorithm

## Overview

A genetic algorithm creates many AI fighters with different behavior values called genes.

Each AI fights.

The best fighters survive.

Their traits are combined and mutated.

After many generations, the AI evolves stronger combat strategies.

This can run completely inside Roblox.

---

## Genetic Algorithm Process

```
Create population

For every bot:

    Generate random genes

    Genes:
        Aggression
        Attack timing
        Dodge chance
        Preferred distance
        Combo behavior
        Reaction delay


Loop:

    Run battles

    Calculate fitness

    Rank bots

    Keep strongest bots

    Breed children

    Mutate children

    Replace old generation


Repeat
```

---

# 2. Reinforcement Learning

## Overview

The AI learns by trying actions and receiving rewards or punishments.

The goal is to discover which actions lead to winning.

---

## State Inputs

```
Enemy distance

Enemy health

Own health

Attack cooldown

Blocking state

Enemy attacking state

Stamina

Position
```

---

## Available Actions

```
Attack

Heavy attack

Block

Roll

Retreat

Chase

Idle
```

---

## Reward System

```
Hit enemy:
+10

Kill enemy:
+100

Dodge attack:
+20

Take damage:
-15

Die:
-100
```

---

## Training Loop

```
Observe current state

Choose action

Perform action

Receive reward

Update knowledge

Move to next state

Repeat
```

---

# 3. Neural Network

## Overview

A neural network uses layers of connected neurons to decide actions.

It receives combat information and outputs possible actions.

---

## Inputs

```
Enemy distance

Enemy HP

Player HP

Cooldowns

Stamina

Velocity

Facing direction

Current combo
```

---

## Network Structure

```
Inputs

    |

    v

Hidden Layer

    |

    v

Hidden Layer

    |

    v

Actions
```

---

## Example Output

```
Attack:
0.80

Block:
0.20

Roll:
0.95

Heavy Attack:
0.30
```

The highest value action is selected.

---

# Recommended Roblox Approach

Build the AI in stages.

```
1. Create normal combat system

2. Add Genetic Algorithm

3. Add Q-Learning

4. Add Neural Networks if necessary
```

Genetic Algorithms are the easiest and most practical for Roblox because they do not require heavy mathematical operations.

---

# Genetic Algorithm Project Structure

```
ServerScriptService

AI

├── DNA.lua
├── Bot.lua
├── Population.lua
├── Evolution.lua
├── CombatSimulator.lua
└── Main.server.lua
```

---

# DNA System

DNA controls how each bot behaves.

Every bot has different genes.

Example genes:

```
Aggression

AttackRange

RetreatHealth

DodgeChance

ReactionTime

ComboChance

BlockChance

CircleChance

PreferredDistance

HeavyAttackChance
```

---

# DNA.lua

Basic structure:

```lua
local DNA = {}
DNA.__index = DNA


function DNA.new()

    local self = setmetatable({}, DNA)

    self.Genes = {

        Aggression = math.random(),

        AttackRange = math.random(),

        DodgeChance = math.random(),

        BlockChance = math.random()

    }

    self.Fitness = 0

    return self

end


return DNA
```

---

# Gene Examples

Aggression:

```
0 = passive

1 = attacks constantly
```

AttackRange:

```
Controls how close the AI gets before attacking.
```

RetreatHealth:

```
Controls when the AI decides to escape.
```

DodgeChance:

```
Controls how often it attempts dodging.
```

ReactionTime:

```
Controls decision delay.
```

ComboChance:

```
Controls whether it continues attacking after a hit.
```

BlockChance:

```
Controls defensive behavior.
```

CircleChance:

```
Controls movement around opponents.
```

PreferredDistance:

```
Controls ideal fighting distance.
```

HeavyAttackChance:

```
Controls heavy attack usage.
```

---

# Mutation System

Mutation randomly changes genes.

Example:

Before:

```
Aggression = 0.80
```

Mutation:

```
Aggression = 0.73
```

Mutation allows new strategies to appear.

---

## Mutation Logic

```
For every gene:

    Random chance:

        Modify value

        Keep inside limits
```

---

# Breeding System

Two successful bots create a child.

Example:

Parent A:

```
Aggression = 0.90
```

Parent B:

```
Aggression = 0.20
```

Child:

```
Aggression = 0.55
```

Then mutation changes it slightly.

---

# DNA Breeding Example

```lua
function DNA.Breed(parentA,parentB)

    local child = DNA.new()

    for gene,value in pairs(child.Genes) do

        if math.random() < 0.5 then

            child.Genes[gene] = parentA.Genes[gene]

        else

            child.Genes[gene] = parentB.Genes[gene]

        end

    end


    child:Mutate(0.1,0.2)

    return child

end
```

---

# Current Completed Systems

Completed:

```
✓ AI approach comparison

✓ Genetic algorithm design

✓ DNA structure

✓ Gene definitions

✓ Mutation system

✓ Breeding system
```

---

# Remaining Modules

## Bot.lua

Controls actual combat decisions.

The bot decides:

```
Should I attack?

Should I block?

Should I dodge?

Should I retreat?

Should I chase?

Should I combo?
```

---

## CombatSimulator.lua

Creates training battles.

Example:

```
Spawn two bots

Run fight

Track damage

Track survival time

Determine winner

Return results
```

---

## Fitness System

Measures how successful a bot is.

Example:

```
Win:
+100

Damage dealt:
+1 per damage

Damage taken:
-1 per damage

Survival time:
bonus points

Successful dodges:
bonus points
```

---

## Population.lua

Controls generations.

Example:

```
Create 100 bots

Run fights

Sort by fitness

Keep top performers

Breed children

Create next generation
```

---

# Evolution Loop

```
Generate 100 random bots

        |

        v

Fight thousands of matches

        |

        v

Find strongest fighters

        |

        v

Breed survivors

        |

        v

Mutate children

        |

        v

Create next generation

        |

        v

Repeat
```

---

# Final Goal

A fully self-training Roblox combat AI that:

- Learns from self-play
- Develops different fighting styles
- Improves every generation
- Creates strategies not manually programmed
- Runs entirely inside Roblox using Luau
```