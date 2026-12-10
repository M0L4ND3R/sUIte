# Templates: start from ready-made bars

Instead of drawing on an empty grid, open a template and reshape it.

| File | What's in it |
|---|---|
| `Player_Health_Mana.suiDoc` | Frame **Player** (Player frame) with two layers: **Health** (green bar, 300 × 40) and **Mana** (blue bar, 300 × 20). Every corner has a dot. |

## How to use one

1. **Load** → choose the file in this `presets` folder.
2. **Save As** straight away under a new name, so the template stays untouched.
3. Reshape the bars:
   - **Drag a dot** and the lines connected to it follow.
   - **Click on a line** to add a new dot there.
   - **Right-click a dot** to switch between a sharp corner and curves.
4. **Export** → set *Project file* to your saved file → **Read names**. Layers called Health, Mana, XP, Name or Level get the right type and value automatically. Choose **Numbers on bar** (number, %, or both) and press **Export**.

Want an empty canvas instead? Press **New**.

## Making a new template

Draw it, save it here, and give the layers clear names such as "Health", "Mana" or "XP". The designer's layer names can't be renamed in the program yet. The names in `Player_Health_Mana.suiDoc` were set by editing the file. In the file, each name is stored as a 4-byte character count followed by UTF-16 text.

---

**Svenska:** Öppna en mall med **Load** i stället för att börja från ett tomt rutnät. Spara den direkt med **Save As** under ett nytt namn. Dra prickarna för att ändra formen och klicka på en linje för att lägga till en prick. Vid **Export** väljer du *Project file* och trycker **Read names**. Health och Mana ställs då in automatiskt. Under **Numbers on bar** väljer du siffror, procent eller båda.
