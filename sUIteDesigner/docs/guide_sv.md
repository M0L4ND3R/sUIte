# sUIte Designer — Så använder du det

*En enkel guide. Du behöver inte kunna programmera!*

---

## Vad är sUIte Designer?

I World of Warcraft ser du massor av rutor och mätare på skärmen: din hälsomätare, din manamätare, ditt namn, minikartan och så vidare. Allt det kallas **UI** (användargränssnitt).

**Med sUIte Designer kan du rita ditt eget UI**, precis som i ett ritprogram. Du bestämmer hur din hälsomätare ser ut, var den sitter och vilken form den har. Sedan gör ett hjälp-addon i spelet om din teckning till ett riktigt UI som fungerar.

> Tänk på det som en LEGO-beskrivning. Du ritar beskrivningen i sUIte Designer, och addonet bygger den inne i spelet.

---

## Starta programmet

1. Öppna mappen **sUIteDesigner**.
2. Dubbelklicka på **`sUIteDesigner.exe`**.
3. Ett fönster öppnas. Klart!

⚠️ Kör **aldrig** `build.bat` och rör aldrig mappen `build`. Programmet är redan färdigbyggt.

---

## Det här ser du på skärmen

```
+---------------------------------------------------------------+
|  VERKTYGSFÄLT:  Tools  |  Project  |  Utilities                |
+---------------+-------------------------------+---------------+
|               |                               |               |
|  FRAMES /     |          CANVAS               |  OPTIONS /    |
|  LAYERS       |   (här ritar du)              |  PROPERTIES   |
|               |                               |               |
+---------------+-------------------------------+---------------+
```

| Del | Vad det är |
|---|---|
| **Verktygsfältet** (överst) | Knappar för verktyg, sparande och inställningar. |
| **Frames / Layers** (vänster) | En lista över allt du har gjort, sorterat i grupper. |
| **Canvas** (mitten) | Ditt ritpapper. Rutan som heter **1920 x 1080** är din spelskärm. |
| **Options / Properties** (höger) | Inställningar för det du har klickat på. |

---

## Två viktiga ord: Parent och Layer

- En **Parent** är en **låda som håller ihop saker**. Exempel: "Player Frame".
- En **Layer** (lager) är **en sak inuti lådan**. Exempel: "hälsomätaren" eller "bakgrunden".

> En Parent är som en skolväska 🎒. Lagren är böckerna i väskan.

**Till vänster:**
- **New Parent** gör en ny väska.
- **New Layer** lägger en ny bok i väskan du har klickat på.
- **Remove Parent** slänger väskan.
- **Remove + Items** slänger lagret **OCH allt som är ritat i det**. Var försiktig!
- **Dubbelklicka på ett namn** (eller klicka på det och tryck **F2**) för att byta namn. Tryck **Enter** för att behålla det nya namnet eller **Esc** för att avbryta. Två saker i samma väska kan inte heta likadant, så en siffra läggs till (*Health Bar 2*). **Ctrl+Z** ångrar ett namnbyte.

> Bra namn hjälper! Namn som **Health Bar** eller **Name Text** talar om för exporten vad lagret är.

---

## Verktygen (uppe till vänster)

### 🖐️ Navigate (flytta runt)
- **Håll in vänster musknapp och dra** för att flytta papperet.
- **Rulla på mushjulet** för att zooma in och ut.

### 👆 Select (välja saker)
- **Klicka** på en form för att välja den.
- **Dra över en tom yta** för att göra en ruta. Allt inuti rutan blir valt.
- **Dra i formen** för att flytta den.
- **Dra i de små fyrkanterna** i hörnen och på sidorna för att göra den större eller mindre.
- **Dra precis utanför en hörnfyrkant** för att snurra den.

### ✏️ Draw (rita former)
Det här är det viktigaste verktyget! Det fungerar som **Pen**-verktyget i After Effects (men det ändrar aldrig din form av sig självt).

1. **Klicka** för att sätta ut en skarp prick (en "punkt").
2. **Klicka igen någon annanstans.** Det kommer en linje mellan prickarna.
3. **Klicka och dra** i stället för att bara klicka, så blir pricken **rund** med två handtag. Medan du drar:
   - håll **Shift** för att vrida handtaget i jämna steg (var 45:e grad),
   - håll **Alt** för att bara böja nästa del av linjen (handtagen bryts isär),
   - håll **Mellanslag** för att flytta själva pricken till ett bättre ställe.
4. När du är klar väljer du ett av dessa:
   - **Klicka på den allra första pricken igen** → formen stängs. Det kallas en **Region** (en ifylld form, till exempel en mätare). Du kan dra när du klickar för att göra det sista hörnet runt.
   - **Tryck Enter** (eller **Esc**, eller dubbelklicka) → linjen förblir öppen. Det kallas en **Stroke** (bara en linje, aldrig ifylld).
5. **Esc** med bara en prick slänger teckningen. **Ctrl+Z** medan du ritar tar tillbaka den sista pricken.

Musen visar vad ett klick kommer att göra: en liten etikett bredvid pekaren säger *add point*, *close: Region*, *continue*, *move*, *convert* eller *delete*. Raden längst ner i fönstret förklarar.

**Ändra en form du redan har ritat** (klicka först på dess lager, tryck sedan **Draw**):
- **Dra i en prick** för att flytta den. **Dra i ett handtag** (den lilla runda änden) för att böja linjen. En rund prick håller sina två handtag på en rak linje.
- **Klicka på en linje** för att lägga till en ny prick. Formen ändras **inte**.
- **Alt + klick på en prick** växlar mellan skarp och rund. **Alt + dra en prick** drar ut nya handtag. **Alt + dra ett handtag** bryter loss det från det andra handtaget.
- **Ctrl** = bara flytta saker. Håll in den så läggs inget nytt till, inte ens om du klickar på tomt papper.
- **Ctrl + Alt + klick på en prick**, eller klicka på den och tryck **Delete**, tar bort den.
- **Shift + klick** på fler prickar för att välja flera. Dra i en av dem så flyttas alla. **Piltangenterna** flyttar de valda prickarna 1 steg (**Shift** + pil = 10 steg). **Delete** tar bort alla valda prickar.
- **Klicka på första eller sista pricken på en öppen linje** för att fortsätta rita därifrån.
- **Högerklicka på en prick** för att stega mellan prick-typerna (skarp, rund, ett handtag...).
- En form behåller alltid tillräckligt många prickar: en Region behöver 3, en linje behöver 2.
- Varje ändring är ett **Ctrl+Z**-steg.

**Region eller Stroke:** Till höger ändrar **Close path (Region)** och **Open path (Stroke)** en form som redan finns. **Stroke width** (1, 2, 3, 5 eller 8 px) bestämmer hur tjock linjen är.

**Rutnätet (Grid snap):** Papperet har små rutor. Om du klickar **väldigt nära** ett hörn på en ruta, hoppar pricken exakt dit. Då blir det lätt att göra raka, snygga linjer!

**Börja med färdiga mätare:** Välj din ram i listan till vänster och tryck sedan **Player frame** (eller Target, Focus, Pet...) till höger. Mätarna dyker upp direkt med sina namn (Health, Mana, XP). För att ändra formen: klicka på mätarens lager (t.ex. Health), tryck **Draw** och dra i en rund hörnprick. Klicka på en linje för att lägga till en ny prick. (De 8 fyrkanterna i Select drar bara ut hela mätaren.) Vill du rita allt själv? Tryck **Custom frame** i stället, den förblir tom.

**Gör två mätare likadana:** Klicka på mätaren du gillar (t.ex. Health), tryck **Copy shape to...** till höger och klicka sedan på den andra mätaren (t.ex. Mana). Den får exakt samma form och storlek. Med **Copy mirrored** (spegelvänd), **Copy upside down** (upp och ner) eller **Copy turned around** (vänd helt) blir den vänd åt andra hållet.

**Rakhjälpen:** Om din linje är *nästan* vågrät, *nästan* rakt upp eller *nästan* perfekt sned, gör programmet den helt rak åt dig. Håll inne **Shift** när du klickar om du vill ha en sned vinkel med flit. Bara om du **drar** med musen när du klickar blir det en kurva.

**Små former:** Zooma in med mushjulet först. Klickar du precis på en linje du redan ritat lägger programmet till en prick på den linjen i stället.

### 🛤️ Pathing (vägen som en mätare fylls längs)
Pathing fungerar på ett **Action Layer** (en mätare) som har en sluten form. Du ritar inte vägen själv: du talar bara om var den börjar och var den slutar.
1. Välj **Pathing**. Klicka på formens **kantlinje** där mätaren ska börja: en **grön** prick dyker upp (det är 0 %). Ett klick nära ett hörn eller nära mitten av en sida hoppar precis dit (håll inne **Shift** för att placera den fritt). En liten ring visar var klicket kommer att hamna.
2. Klicka på kantlinjen där mätaren ska sluta: en **röd** prick dyker upp (det är 100 %).
3. Den **gula** vägen görs automatiskt åt dig. Den går genom **mitten** av formen från grönt till rött och böjer sig med den: raka mätare, sneda eller sicksackformade, böjda mätare, till och med en rund båge som en varvräknare.

- Valde du fel ställen? Klicka bara igen: nästa klick är en ny start, och den gamla vägen byts ut när du sätter det nya slutet. **Esc** efter starten behåller den gamla vägen. **Ctrl+Z** ångrar en väg i ett steg.
- Ändrar du formen senare (flyttar punkter med Draw, Stretch, flyttar eller ändrar storlek) så följer vägen med av sig själv, och start och slut stannar på samma ställen på kantlinjen.
- Vägen syns på varje synlig mätare: starkt när mätaren är vald eller Pathing är på, lite svagare annars. Den är bara en hjälplinje och exporteras aldrig som en bild.
- Bäst resultat: sätt starten mitt på ena änden av mätaren och slutet mitt på den andra änden.
- *I spelet fylls mätaren än så länge i en rak riktning (vänster, höger, upp eller ner). Att fylla längs en böjd väg är tilläggets nästa uppgift.*

### ↔️ Stretch
- Gör en form större eller mindre. *(De speciella sträckinställningarna för varje linje kommer senare.)*

### 🧩 Element (färdiga delar)
Tryck på **Element** så öppnas en meny. Håll musen över en grupp så öppnas dess lista bredvid. Klicka på det du vill ha, så dyker det upp direkt, redan inställt för spelet:

| Grupp | Det här får du | Hamnar |
|---|---|---|
| **Frames** | Unit frames för Player, Target, Focus och Pet: bakgrund, namn, level, hälsomätare, resursmätare och siffrorna | I en **ny Parent** |
| **Bars** | Player HP Bar, Player Resource Bar (mana, energy, rage), XP Bar, och HP- och Resource-mätare för Target, Focus och Pet | **I den valda Parent**, under det som redan finns där |
| **Texts** | Namn, Level, hälsa i siffror, hälsa i %, resurs i siffror, resurs i %, XP i siffror, XP i % | I den valda Parent |
| **Windows** | Inställningsfönster (titelrad, stängknapp, 3 flikar, innehållsruta, OK och Cancel), chattfönster | I en ny Parent |
| **Shapes** | Rektangel, rundad rektangel, cirkel, linje | I den valda Parent |

- Översta raden i varje lista säger vart det hamnar, till exempel *Goes into Parent 1*.
- Mätarna är **Action Layers**, så exporten vet redan att de är mätare. En mätare för Player gör en vanlig (Custom) Parent till en **Player Frame**, så att mätaren följer dig i spelet.
- Texter är rutor med kantlinje. I spelet blir de text i samma storlek som visar ditt namn, din hälsa och så vidare.
- Den nya delen blir markerad. Dra den för att flytta den. **Ctrl+Z** tar bort hela delen igen i ett steg.
- **Lägg till egna:** välj *Open the Elements folder* längst ner i menyn. Spara en design i en av gruppmapparna, så finns den i menyn nästa gång du öppnar den. Designer i **Frames** eller **Windows** blir en ny Parent; de andra grupperna lägger sina lager i den valda Parent.

### 📋 Copy och 📌 Paste
- **Ctrl + C** kopierar det du har valt.
- **Ctrl + V** klistrar in det.

---

## Färger och inställningar (höger sida)

Klicka på ett lager eller en form, så visar höger sida dess inställningar:

- **Fill Color**: färgen inuti en form.
- **Stroke Color**: färgen på linjen runt formen.
- **Region Settings**: extra inställningar för stängda former.
- **Close path (Region) / Open path (Stroke)**: gör en form stängd och ifylld, eller till en öppen linje som aldrig fylls i.
- **Stroke width**: hur tjock linjen är (1, 2, 3, 5 eller 8 px).
- **Player frame / Settings window / Chat widget / Custom frame**: talar om för programmet vad en Parent ska vara.
- **Keep as Visual Layer / Make Action Layer (a bar)**: är lagret bara en bild, eller en mätare som fylls? Pathing och Stretch fungerar bara på ett Action Layer.

**Knappen Options (uppe till höger):**
- **Dark / Light**: byter programmets färger (mörkt eller ljust).
- **Grid Snap**: stänger av eller sätter på att prickarna hoppar till rutnätet.
- **Snap Width / Snap Height**: hur stora rutorna är (0 = av, upp till 100).
- **Link Width / Height**: gör att båda reglagen alltid är lika.

---

## Spara ditt arbete 💾

| Gör så här | Tangenter | Knapp |
|---|---|---|
| Spara | **Ctrl + S** | **Save** |
| Spara som en ny fil | **Ctrl + Shift + S** | **Save As** |
| Öppna en sparad fil | **Ctrl + O** | **Load** |
| Börja ett nytt tomt projekt | **Ctrl + N** | **New** |

⚠️ **Se upp:** **New** (Ctrl + N) tömmer allt **direkt** och frågar inte "Är du säker?". **Spara först!**

---

## Få in din design i spelet 🎮

Så här fungerar **Export**:

1. **Spara** din design först (**Ctrl+S**).
2. Tryck på **Export**. Ett fönster öppnas med alla dina lager.
3. Klicka på varje lager och berätta vad det är:
   - **Frame:** vilken ram det hör till, till exempel "Player".
   - **Frame follows:** vem ramen handlar om, till exempel `player` (du) eller `target` (den du siktar på).
   - **Use layer as:** en **Picture** (bild), en **Bar** (mätare som fylls och töms) eller en **Text**.
   - **Shows:** vad mätaren eller texten visar, till exempel **Health %** eller **XP %**.
   > Tips: välj ditt sparade projekt under **Project file**, så fylls namnen i åt dig. Fönstret kommer också ihåg dina svar till nästa gång.
4. Ge din layout ett namn och tryck på **Export**. En ny mapp som heter `sUIte_Layout_<ditt namn>` skapas i projektmappen och i WoW:s mapp `Interface\AddOns`.
5. **Starta om spelet** (det räcker inte med `/reload` för en helt ny mapp).
6. Skriv **`/suite layouts`** i spelet och klicka på din layout. 🎉
7. Skriv **`/suite unlock`** för att flytta runt saker, och **`/suite lock`** när du är klar.

---

## Vad fungerar nu, och vad kommer senare?

| ✅ Fungerar nu | 🔜 Kommer senare |
|---|---|
| Rita linjer och former, **Export** (nytt!) | |
| Kurvor och rutnät | Hjälpbubblor |
| Flytta, ändra storlek, snurra | Presets och Share |
| Parents och Layers | Sträckinställningar för varje linje |
| Färger, mörkt/ljust tema, **Element**-menyn (ny!) | Cast bars, buffar och party frames |
| Spara och öppna filer | Oändligt ritpapper |

---

## Snabba tips 💡

1. **Spara ofta!** Ctrl + S är din bästa vän.
2. **Gör en Parent först**, och rita sedan. Teckningen hamnar i den.
3. **Sätt på Grid Snap** för snygga, raka former.
4. **Stäng dina former** (klicka på första pricken) om du vill ha en ifylld mätare.
5. **Remove + Items raderar allt i ett lager.** Tänk efter två gånger!

Ha kul när du designar! 🎨
