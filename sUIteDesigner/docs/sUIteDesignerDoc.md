# As the demonstration_00000.png shows you
- In this example, the drawn shape is enclosed, which is called a "region" once this happens, a solid shape is created, filling in the area that was drawn.
- Then when the enclosement happens, its settings/options right side panel gets populated with various options, such as but not limited to a drop-down menu containing things like "player hp", "settings window" and all aspects that are a part of WoW forever's UI as a whole. 
	- But for this example, this is set to "player hp". Once set to "player hp" for example, then it'll expect you to set a start and an end point (no draw (unless you have already set a start or an end point)) with path, now that you've set your start (green point) and your end point (red point), the yellow line is automatically mapped out by following the enclosed shape in the middle of the shape or region in this case.

# Explanations
- So, "draw" is to be snapped to grid (the "+" parts and not the boxes themselves of the grid and the snapping threshold unless you hold the SHIFT key, which stops the snapping and it should snap within 3 pixels of range of the "+" shape in the grid) and this is how you design your layout layer by layer.
- "Path" is the definition of what the start and end points are supposed to automatically create, this is supposed to be as automated for the user as possible, so end point is the highest number and green is the lowest number and the bar will follow this path from lowest to higest based on what the %age between them are just like any other bar, the only difference here being the shape and that's all. also doesn't matter if it's curved, skewed like the demonstration shows or even if it's a RPM circle meter -style, doesn't matter, you set your start and end points and the path will automatically create a path for the bar to follow, so 1st click on anything, a region outline or a draw point, deoesn't matter, 1st click it start point (middle of a line or a selected point) and 2nd is always the end point, if you chose wrong you'll have to place the start and end points again, both of them and the old path is cleared.
- "Stretch" is something for the addon later, for example, you might want to change the angle of the bend/skew in the demonstration_00000.png, then you can set the angled line/skewed line to be "strechable" and thereäs different modes, horizontal only, vertical only, angled exclusive (can only strech in the direction the line's pointing towards, so shrink or expand to increas the distance betwen the top and bottom straights), angled non-exclusive (can modify those lines however you want, skew them further, less or whatever you want to do), and lastly static (doesn't change the relationship of a line's connected points).
- "Element" is a drop-down menu of already made shapes to fully functioning UI/UF/UX elements from WoW, such as but not limited to player unit frames to a whole settings menu with all the expected settings for your current design project.
- "copy"/"paste" require you to have used "select" to region select elements, regions or whatever and modify them (stretch is not a must to do within the designer, you can do whatever you want to selections, points and lines within the designer without extra steps, it's only for the auto-pathing-thing to be aboe to adapt to the changes you may do within WoW through the addon later).
- "New" is a new project, so that if you go through with it after being asked if you want to save or not will clear everything and reset everything to the state it is after the build process has been done and new project is underway.
- "Save"/"Save As" obviously saves the project. "Load" obviously loads a project.
- Export creates a .svg that the accompanying addon will use to translate what you see withing the 1920x1080px area outlined within the designer into the exact thing within the game, so what you want to see on your screen when you login to a character is the exact replica of what you just drew and designed in the designer but within WoW instead. The free area outside this 1080p area are things that youi don't want to have be visible at all time such as but not limited to settings menus, options menus and alike.
- "Presets" wil be like CurseForge where you can browse, download, use and modify presets made by us or by other users that they in turn can share by pressing the "share" button where they fill in a form, once the form is filled, it's automatically uploaded to a github repo that'll act as the host for the official and unofficial uploads of "presets" (Or design project files, not .svg)
- "Help" should be the activation or deactivation of a floating info bubble, telling you about what you're hovering over.
- "Options" are options about the designer itself, such as but not limited to snap tolerance (px range), toggle snapping, grid size, in-game screen bounds aspect ratio (A x B px), designer color scheme such as light and dark mode, various colors, dark, bright, vivid, muted, faded and whatever else.

# Sections
- Top. This is where most tolls will live.
- Left, below top. This is frames, players and parents.
	- Parents are the wholistic things grouped together, sort of the anchor of all the player beneath, so parents are things such as a fully completed Player Unit Frame, to the whole chat widget, to the fully formed windows housing all the options.
	- Layers are what's contained within said parent, such as player hp bar, player hp numbers, player name, chat tabs, buttons etc.
	- New/Remove Parent/layer should be self-explanatory.
- Below top. This is your designs preview window as well as your work area, your canvas if you will.
- Right, below top is the settings/options panel where whatever you've got selected gets its settings and options populated.
- Bottom could be whatever or just empty, doesn't matter.

# Break-down
- Tell the user in no uncertain terms in Swedish what everything's supposed to be, what they do and how they work in an engaging way, throw in your 2-cents what you think about the designer and what it can do for the addon community and whatever else you might want to put in there.
# Layers and points (added 2026-12-10)
- A plain left-click makes a normal (sharp) point. Left-click and drag makes a curved point.
- **Parents** only hold layers; you can't draw inside a parent. They move a whole finished thing (a full Player Unit Frame, a settings window, the quest log) and have the frame-type choices. They are not for parts such as bars, text or numbers.
- **Layers** are what you draw in. Elements also create layers, not parents.
- If there is no layer, drawing always creates a **Visual Layer**.
- You can only work in the selected layer. Drawing outside its area creates a new Visual Layer.
- **Visual Layer:** a background for an Active Layer.
- **Active Layer:** what a Visual Layer becomes when you convert it. Pathing and Stretch are used on Active Layers to turn them into a working bar, which is why it is no longer called a Visual Layer.
- **Draw Layers should not exist.**
- If a point in a region is selected, deleting removes it and joins the two neighbouring points with a line.
- A new region is always made in a new Visual Layer. **Only one region per layer**, whether it is a Visual Layer or an Active Layer.
- It should work exactly like the After Effects mask tool, plus quality-of-life additions such as the existing right-click that cycles a point through normal, exclusive curve and non-exclusive curve.

<details><summary>Original text (Swedish)</summary>

vanlig vänster-klick > vanling prick. drag-vänster-klick > kurvig prick.
Parents håller bara layers och kan inte bli ritat innuti, layers kan man rita i, sen skapar elements också layers, inte parents, parents är bara för att flytta och hantera mer klara saker som en hel player unit frame och inte delar som bars, text, nummer osv.

om det inte finns ett layer så är det alltid ett Visual Layer som skapas.
Det valda Layer är det man kan interagera med, men om man opererar utanför dess yta så ska ett nytt Visual Layer bli skapat.
Parent: Bara håller och låter dig flytta runt alla lager under och har funktioner att välja som Player Unit Frame, Settings window, quest log osv.
Visual Layer: Bakgrunder till Active Layer.
Active Layer: Det här är vad en Visual Layer konverteras till när man gör om den till ett Active Layer och Active Layers är dom som man kan använda Pathing and Stretch på för att göra om det till en aktiv bar, just därför det här lagret heter "Active Layer" och inte "Visual Layer" Längre
Draw Layers ska inte existera
Om en punkt i en region är vald så ska den punkten tas bort och kopplas ihop med dom närmsta punkterna som linjen är kopplad till

Ny region skapas i ett nytt Visual Layer, man ska inte kunna ha flera regions i ett och samma lager, spelar ingen roll om det är ett Visual Layer eller ett Action Layer, bara 1 region ska kunna existera innuti ett lager.
Det är precis exakt samma funktioner som After Effects har in sin mask tool, men också har lite andra quality of life tillägg som det redan fungerande höger-klick-ändra mellan alla mellan vanlig punkt till exklusiva och icke exklusiva kurvor man kan snurra igenom.
</details>
