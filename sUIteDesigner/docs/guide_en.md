# sUIte Designer — How to use it

*A simple guide. You don't need to know any coding!*

---

## What is sUIte Designer?

In World of Warcraft you see a lot of boxes and bars on the screen: your health bar, your mana bar, your name, the minimap, and so on. That's called the **UI** (User Interface).

**sUIte Designer lets you draw your own UI**, like a drawing program. You decide what your health bar looks like, where it goes and what shape it has. Later, a helper addon in the game will turn your drawing into a real, working UI.

> Think of it like LEGO instructions. You draw the instructions in sUIte Designer, and the addon builds it inside the game.

---

## Starting the program

1. Open the **sUIteDesigner** folder.
2. Double-click **`sUIteDesigner.exe`**.
3. A window opens. That's it!

⚠️ **Never** run `build.bat` and never touch the `build` folder. The program is already made.

---

## What you see on the screen

```
+---------------------------------------------------------------+
|  TOOLBAR:  Tools  |  Project  |  Utilities                     |
+---------------+-------------------------------+---------------+
|               |                               |               |
|  FRAMES /     |          CANVAS               |  OPTIONS /    |
|  LAYERS       |   (where you draw)            |  PROPERTIES   |
|               |                               |               |
+---------------+-------------------------------+---------------+
```

| Part | What it is |
|---|---|
| **Toolbar** (top) | Buttons for tools, saving and settings. |
| **Frames / Layers** (left) | A list of everything you have made, sorted into groups. |
| **Canvas** (middle) | Your drawing paper. The box marked **1920 x 1080** is your game screen. |
| **Options / Properties** (right) | Settings for whatever you have clicked on. |

---

## Two important words: Parent and Layer

- A **Parent** is a **box that holds things together**. Example: "Player Frame".
- A **Layer** is **one thing inside the box**. Example: "the health bar" or "the background".

> A Parent is like a school bag 🎒. Layers are the books inside it.

**On the left side:**
- **New Parent** makes a new bag.
- **New Layer** puts a new book in the bag you have clicked on.
- **Remove Parent** throws the bag away.
- **Remove + Items** throws away the layer **AND everything drawn in it**. Be careful!
- **Double-click a name** (or click it and press **F2**) to rename it. Press **Enter** to keep the new name or **Esc** to cancel. Two things in the same bag can't have the same name, so a number is added (*Health Bar 2*). **Ctrl+Z** undoes a rename.

> Good names help! Names like **Health Bar** or **Name Text** tell the exporter what the layer is.

---

## The tools (top left)

### 🖐️ Navigate (moving around)
- **Hold the left mouse button and drag** to move the paper around.
- **Roll the mouse wheel** to zoom in and out.

### 👆 Select (picking things up)
- **Click** a shape to pick it.
- **Drag over empty space** to make a box. Everything inside the box gets picked.
- **Drag the shape** to move it.
- **Drag the small squares** on the corners and sides to make it bigger or smaller.
- **Drag just outside a corner square** to spin it around.

### ✏️ Draw (making shapes)
This is the most important tool! It works like the **Pen** tool in After Effects (but it never changes your shape on its own).

1. **Click** to put down a sharp dot (a "point").
2. **Click again somewhere else.** A line appears between the dots.
3. **Click and drag** instead of just clicking to make a **round** dot with two handles. While you drag:
   - hold **Shift** to turn the handle in neat steps (every 45 degrees),
   - hold **Alt** to bend only the next part of the line (the handles break apart),
   - hold **Space** to move the dot itself to a better place.
4. When you are done, choose one:
   - **Click the very first dot again** → the shape closes. This is a **Region** (a filled shape, like a bar). You can drag when you click it to make the closing corner round.
   - **Press Enter** (or **Esc**, or double-click) → the line stays open. This is a **Stroke** (just a line, never filled).
5. **Esc** with only one dot throws the drawing away. **Ctrl+Z** while drawing takes back the last dot.

The mouse shows what a click will do: a small label next to the pointer says *add point*, *close: Region*, *continue*, *move*, *convert* or *delete*. The line at the very bottom of the window explains it.

**Changing a shape you already drew** (click its layer first, then press **Draw**):
- **Drag a dot** to move it. **Drag a handle** (the small round end) to bend the line. A round dot keeps its two handles in a straight line.
- **Click on a line** to add a new dot. The shape does **not** change.
- **Alt + click a dot** switches it between sharp and round. **Alt + drag a dot** pulls out new handles. **Alt + drag a handle** breaks it away from the other handle.
- **Ctrl** = only move things. Hold it and nothing new is added, even if you click on empty paper.
- **Ctrl + Alt + click a dot**, or click it and press **Delete**, removes it.
- **Shift + click** more dots to pick several. Drag one of them to move them all. The **arrow keys** move the picked dots 1 step (**Shift** + arrow = 10 steps). **Delete** removes all picked dots.
- **Click the first or last dot of an open line** to keep drawing from there.
- **Right-click a dot** to step through the dot types (sharp, round, one handle...).
- A shape always keeps enough dots: a Region needs 3, a line needs 2.
- Every change is one **Ctrl+Z** step.

**Region or Stroke:** On the right, **Close path (Region)** and **Open path (Stroke)** change an existing shape. **Stroke width** (1, 2, 3, 5 or 8 px) sets how thick the line is.

**Grid snap:** The paper has little squares. When you click **really close** to a corner of a square, your dot jumps exactly onto it. This makes straight, neat lines easy!

**Start with ready bars:** Choose your frame in the list on the left, then press **Player frame** (or Target, Focus, Pet...) on the right. The bars appear right away with their names (Health, Mana, XP). To change the shape, click the bar's layer (e.g. Health), press **Draw**, and drag a round corner dot. Click on a line to add a new dot. (The 8 squares in Select only stretch the whole bar.) Want to draw everything yourself? Press **Custom frame** instead: it stays empty.

**Make two bars the same:** Click the bar you like (e.g. Health), press **Copy shape to...** on the right, then click the other bar (e.g. Mana). It gets exactly the same shape and size. Use **Copy mirrored**, **Copy upside down** or **Copy turned around** to flip it.

**Straight helper:** If your line is *almost* flat, *almost* straight up or *almost* a perfect slant, the designer makes it perfectly straight for you. Hold **Shift** while clicking if you want a wonky angle on purpose. Only a click where you **drag** the mouse makes a curve.

**Tiny shapes:** Zoom in with the mouse wheel first. If you click right on top of a line you already drew, the designer adds a dot to that line instead.

### 🛤️ Pathing (the road a bar fills along)
Pathing works on an **Action Layer** (a bar) that has a closed shape. You don't draw the path yourself: you only say where it starts and where it ends.
1. Choose **Pathing**. Click the shape's **outline** where the bar should start: a **green** dot appears (that is 0 %). A click near a corner or near the middle of a side jumps exactly there (hold **Shift** to place it freely). A small ring shows where your click will land.
2. Click the outline where the bar should end: a **red** dot appears (that is 100 %).
3. The **yellow** path is made for you automatically. It runs through the **middle** of the shape from green to red and bends with it: straight bars, slanted or zig-zag bars, curved bars, even a round "RPM meter" style arc.

- Chose the wrong spots? Just click again: the next click is a new start, and the old path is replaced when you set the new end. **Esc** after the start keeps the old path. **Ctrl+Z** undoes a path in one step.
- Change the shape later (move points with Draw, Stretch, move or resize it) and the path follows by itself, keeping its start and end in the same places on the outline.
- The path is shown on every visible bar: bright when the bar is selected or Pathing is on, a bit fainter otherwise. It is a guide only; it is never exported as a picture.
- Best results: put the start in the middle of one end of the bar and the end in the middle of the other end.
- *In the game the bar still fills in a straight direction (left, right, up or down) for now. Filling along a bent path is the addon's next job.*

### ↔️ Stretch
- Makes a shape bigger or smaller. *(The special per-line stretch settings are coming later.)*

### 🧩 Element (ready-made parts)
Press **Element** and a menu opens. Move the mouse over a group and its list opens next to it. Click what you want, and it appears straight away, already set up for the game:

| Group | What you get | Where it goes |
|---|---|---|
| **Frames** | Player, Target, Focus and Pet unit frames: background, name, level, health bar, resource bar and the numbers | A **new Parent** of its own |
| **Bars** | Player HP Bar, Player Resource Bar (mana, energy, rage), XP Bar, and HP and Resource bars for Target, Focus and Pet | **Into the selected Parent**, below what is already there |
| **Texts** | Name, Level, Health number, Health %, Resource number, Resource %, XP number, XP % | Into the selected Parent |
| **Windows** | Settings window (title bar, close button, 3 tabs, content panel, OK and Cancel), Chat window | A new Parent of its own |
| **Shapes** | Rectangle, Rounded rectangle, Circle, Line | Into the selected Parent |

- The top line of each list says where it will go, for example *Goes into Parent 1*.
- Bars are **Action Layers**, so the export already knows they are bars. A bar for the Player makes a plain (Custom) Parent into a **Player Frame**, so the bar follows you in the game.
- Texts are outlined boxes. In the game they become text of the same size, showing your name, your health and so on.
- The new part is selected. Drag it to move it. **Ctrl+Z** takes the whole part away again in one go.
- **Add your own:** choose *Open the Elements folder* at the bottom of the menu. Save a design into one of the group folders, and it shows up in the menu the next time you open it. Designs in **Frames** or **Windows** become a new Parent; the other groups add their layers to the selected Parent.

### 📋 Copy and 📌 Paste
- **Ctrl + C** copies what you have selected.
- **Ctrl + V** pastes it.

---

## Colors and settings (right side)

Click a layer or a shape, and the right side shows its settings:

- **Fill Color**: the color inside a shape.
- **Stroke Color**: the color of the line around it.
- **Region Settings**: extra settings for closed shapes.
- **Close path (Region) / Open path (Stroke)**: makes a shape closed and filled, or an open line that is never filled.
- **Stroke width**: how thick the line is (1, 2, 3, 5 or 8 px).
- **Player frame / Settings window / Chat widget / Custom frame**: tells the program what kind of thing a Parent is.
- **Keep as Visual Layer / Make Action Layer (a bar)**: is this layer just a picture, or a bar that fills up? Pathing and Stretch work only on an Action Layer.

**Options button (top right):**
- **Dark / Light**: changes the program's colors.
- **Grid Snap**: turns the dot-jumping on or off.
- **Snap Width / Snap Height**: how big the grid squares are (0 = off, up to 100).
- **Link Width / Height**: keeps both sliders the same.

---

## Saving your work 💾

| Do this | Keys | Button |
|---|---|---|
| Save | **Ctrl + S** | **Save** |
| Save as a new file | **Ctrl + Shift + S** | **Save As** |
| Open a saved file | **Ctrl + O** | **Load** |
| Start a new empty project | **Ctrl + N** | **New** |

⚠️ **Watch out:** **New** (Ctrl + N) clears everything **right away** and does not ask "Are you sure?". **Save first!**

---

## Getting your design into the game 🎮

Here is how **Export** works:

1. **Save** your design first (**Ctrl+S**).
2. Press **Export**. A window opens and lists all your layers.
3. Click each layer and tell it what it is:
   - **Frame:** which frame it belongs to, for example "Player".
   - **Frame follows:** who the frame is about, for example `player` or `target`.
   - **Use layer as:** a **Picture**, a **Bar** that fills up and empties, or a **Text**.
   - **Shows:** what a bar or text shows, for example **Health %** or **XP %**.
   > Tip: choose your saved project under **Project file**, and the names are filled in for you. The window also remembers your answers for next time.
4. Give your layout a name and press **Export**. A new folder called `sUIte_Layout_<your name>` is made in your project folder and in WoW's `Interface\AddOns` folder.
5. **Restart the game** (a `/reload` is not enough for a brand-new folder).
6. Type **`/suite layouts`** in the game and click your layout. 🎉
7. Type **`/suite unlock`** to move things around, and **`/suite lock`** when you are done.

---

## What works now, and what is coming

| ✅ Works now | 🔜 Coming later |
|---|---|
| Drawing lines and shapes, **Export** (new!) | |
| Curves and grid snap | Help bubbles |
| Moving, resizing, spinning | Presets and Share |
| Parents and Layers | Per-line Stretch settings |
| Colors, Dark/Light theme, **Element** menu (new!) | Cast bars, buffs and party frames |
| Saving and opening files | Endless canvas |

---

## Quick tips 💡

1. **Save often!** Ctrl + S is your best friend.
2. **Make a Parent first**, then draw. Your drawing goes inside it.
3. **Turn on Grid Snap** for neat, straight shapes.
4. **Close your shapes** (click the first dot) if you want a filled bar.
5. **Remove + Items deletes everything in a layer.** Think twice!

Have fun designing! 🎨
