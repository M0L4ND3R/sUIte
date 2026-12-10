# sUIte Designer: så funkar allt 🛠️

*Du ritar ditt UI. Spelet bygger det.*

Tänk dig att du kan **rita** ditt eget gränssnitt till WoW Forever, och att det sedan funkar i spelet: hälsomätare, namn, XP-mätare, chatt och menyer. Du skriver ingen kod, gör ingen pixeljakt i en bildeditor och behöver inget "jag kan inte Lua".

Det är det sUIte Designer är till för. Här är allt, del för del.

![Exempel: en blixtformad hälsomätare med start- och slutpunkt](demonstration_00000.png)

---

## Hela idén på 20 sekunder

1. Du **ritar** formen på canvasen, till exempel en mätare som går snett uppåt som en blixt.
2. Du säger **vad den är**, till exempel "player hp".
3. Du sätter **startpunkt** (grön) och **slutpunkt** (röd). Programmet räknar själv ut den gula linjen som mätaren fylls längs.
4. Du trycker på **Export**. Addonet i spelet gör om det till ett riktigt UI som ser ut **exakt** som det du ritade.

---

## Skärmen: fyra delar

| Var | Vad det är |
|---|---|
| **Toppen** | Verktygen. Det mesta du gör startar här. |
| **Vänster** | **Frames / Layers**: dina parents och layers, se nedan. |
| **Mitten** | **Canvasen**: din arbetsyta och förhandsvisning. |
| **Höger** | **Options / Properties**: inställningarna för det du har markerat just nu. |
| **Botten** | Statusraden. Här står inget viktigt, och det är helt okej. |

### Parents och Layers (vänsterpanelen)

- En **parent** är en hel sak som hör ihop och är ankaret för allt under den. Exempel: en färdig spelarram (Player Unit Frame), hela chattfönstret eller ett helt inställningsfönster.
- En **layer** är en del inuti en parent. Exempel: hälsomätaren, hälsosiffrorna, namnet, chattflikarna och knapparna.
- **New/Remove Parent** och **New/Remove Layer** gör det de säger. Varning: *Remove + Items* tar bort layern **och** allt som är ritat i den.

> Tänk skolväska 🎒: parenten är väskan och layers är sakerna i den. Flyttar du väskan följer allt med.

### Canvasen och 1920×1080-rutan

Inuti den markerade **1920×1080-rutan** ritar du det som ska synas **hela tiden** när du loggar in, som spelarram, mätare och chatt. Utanför rutan finns fri yta för sådant som **inte** syns jämt, till exempel inställningsmenyer och fönster du öppnar ibland.

---

## Verktygen

### ✏️ Draw: rita former

- Du klickar ut punkter. Varje klick blir ett hörn.
- **Punkterna fastnar på rutnätets "+"** (korsningarna, inte rutorna) när du klickar inom **3 pixlar** från ett "+". Då blir allt rakt och prydligt, även om du inte är en van tecknare.
- **Nästan raka linjer blir helt raka.** Klickar du lite snett blir linjen ändå helt vågrät, lodrät eller exakt 45°. Andra vinklar lämnas som du klickade dem.
- **Håll inne SHIFT** för att rita fritt i vilken vinkel som helst.
- **Rita tunna former?** Zooma in med mushjulet först. Klickar du för nära en linje du redan ritat tror programmet att du vill lägga till en punkt på den linjen.
- **Dra med musen** medan du klickar så blir linjen en **kurva**. Ett vanligt klick ger ett skarpt hörn.
- Klickar du på **första punkten** igen stängs formen. Då är den en **region**, en fylld form, och panelen till höger fylls med inställningar. Där finns en meny med allt som finns i WoW Forevers UI, till exempel **"player hp"** eller **"settings window"**.
- **Enter** gör klart en öppen linje och **Esc** avbryter.

### 🧭 Path: vart mätaren ska fyllas

Här blir det smart. När en region är satt till till exempel "player hp" sätter du **två punkter**:
1. **Första klicket är start** 🟢: den lägsta siffran, 0 %. Det kan vara mitt på en linje eller på en punkt.
2. **Andra klicket är slut** 🔴: den högsta siffran, 100 %.

Programmet drar då **automatiskt** den gula linjen genom mitten av formen, och mätaren fylls längs den. Formen kan se ut hur som helst: rak, sned som blixten ovan, kurvig eller en rund varvräknare. Har du satt fel sätter du båda punkterna igen, och den gamla vägen försvinner.

### ↔️ Stretch: hur formen får ändras i spelet

Stretch är till för **addonet senare**. Det bestämmer hur en linje får töjas om du ändrar storlek i spelet:

| Läge | Vad det gör |
|---|---|
| **Horizontal only** | Töjs bara åt sidan |
| **Vertical only** | Töjs bara upp och ner |
| **Angled exclusive** | Töjs bara åt det håll linjen pekar. Den sneda biten i blixten kan bli längre eller kortare men behåller vinkeln. |
| **Angled non-exclusive** | Får ändras fritt: mer sned, mindre sned, vad du vill |
| **Static** | Linjens punkter behåller exakt sitt förhållande till varandra |

I designern kan du ändra allt fritt ändå. Stretch handlar bara om att den automatiska vägen ska hänga med när du ändrar saker i spelet.

### 🧩 Element: färdiga byggklossar

En meny med **färdiga delar** från WoW, alltifrån en spelarram till en hel inställningsmeny med allt man förväntar sig. Välj, dra ut och klart.

### 🔲 Select, Copy och Paste

- **Select** markerar punkter, linjer, regioner eller hela områden (dra en ruta). Det du markerat kan du flytta, ändra storlek på och snurra.
- **Copy** (Ctrl+C) och **Paste** (Ctrl+V) kopierar det du markerat med Select.

### 🖐️ Navigate

Dra för att flytta runt på canvasen och använd hjulet för att zooma.

---

## Projekt-knapparna

| Knapp | Vad den gör |
|---|---|
| **New** | Nytt projekt. Du får först frågan om du vill spara. Säger du nej rensas allt. |
| **Save / Save As** | Sparar projektet (Ctrl+S / Ctrl+Shift+S). Save As väljer en ny plats. |
| **Load** | Öppnar ett projekt: det senaste, ett från disken eller ett av de fem senaste. |
| **Export** | Gör om designen till något addonet i spelet kan använda, se nedan. |
| **Presets** | Som CurseForge för designs: bläddra, ladda ner, använd och ändra designs från oss och andra. |
| **Share** | Fyll i ett formulär, så laddas din design upp till ett GitHub-arkiv och blir en preset för andra. Det är projektfilen som delas, inte exporten. |

## Utilities

- **Help** slår på och av hjälpbubblor som förklarar det du håller musen över.
- **Options** är inställningar för själva designern: snap-avstånd (pixlar), snap på/av, rutnätets storlek, skärmens storlek (A × B px) och färgtema (mörkt, ljust och fler).

---

## Från designer till spel 🎮

1. Spara (Ctrl+S) och tryck på **Export**.
2. Ett fönster visar alla dina layers. Kolla att varje layer har rätt **frame**, rätt **typ** (bild, mätare eller text) och visar rätt sak (Health %, XP % …). Fönstret kommer ihåg svaren till nästa gång.
3. Exporten blir en mapp, `sUIte_Layout_<namn>`, i WoW:s `Interface\AddOns`.
   > Varför en mapp och inte bara en `.svg`? SVG-filerna är *bilderna*. Spelet behöver också veta **var** sakerna sitter och **vad** de visar, och det står i en liten fil bredvid. Mappen är din design, färdigpackad.
4. Starta om spelet och skriv **`/suite layouts`**. Klicka på din design och den är igång.
5. **`/suite unlock`** låter dig flytta saker i spelet och **`/suite lock`** låser dem igen.

---

## Var det står just nu (december 2026)

| ✅ Fungerar | 🚧 På väg |
|---|---|
| Draw med kurvor och grid-snap | Path med automatisk mittlinje (just nu fylls mätare rakt åt höger, vänster, upp eller ner) |
| Raka linjer: nästan raka linjer rätas upp automatiskt, SHIFT ritar fritt | SHIFT stänger inte av själva rutnätssnappen än (den ligger i programmet) |
| Parents och layers | Element-menyn |
| Spara och öppna | Stretch-lägena i spelet |
| **Export**-fönstret och mappen | Presets, Share och Help-bubblorna |
| Addonet i spelet med `/suite layouts` | Runda mätare och mätare som följer kurvor |

---

## Mina två ören 💬

Jag tycker sUIte Designer är en **riktigt bra idé**, och den fyller ett hål som funnits i WoW-världen länge.

- **Det tar bort tröskeln.** I dag kräver ett eget UI antingen Lua-kunskap eller timmar i WeakAuras och ElvUI-menyer. Här *ritar* man. Grid-snappen gör att även den som "inte kan rita" får raka, proffsiga former. Det är tillgänglighet på riktigt, inte bara på papperet.
- **Path-idén är smart.** Att mätaren följer **formen** i stället för att vara en rektangel är det som skiljer ett vanligt UI från ett som känns *designat*. Blixtmätaren i exemplet går inte att göra i de flesta UI-addons i dag utan att skriva kod.
- **Presets och Share kan bli hjärtat.** Ett CurseForge för designs gör att en person ritar och tusen personer använder, ändrar och delar vidare. Så växer en community.
- **Det är byggt för att hålla.** Programmet behöver aldrig byggas om; nya funktioner läggs till som filer och moduler. Det gör att projektet kan växa länge utan att gå sönder.

**Det jag skulle hålla koll på:**
- WoW sätter vissa gränser. Till exempel får man inte flytta vissa saker mitt i strid, och hälsovärden kan vara "hemliga" i strid. Addonet är redan byggt för att klara det.
- Testa tidigt och ofta i spelet. Det är där sanningen finns.

Kort sagt: **rita det du ser framför dig, så finns det i spelet.** Det är ett löfte värt att bygga. 🚀
