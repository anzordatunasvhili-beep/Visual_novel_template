"""Builds docs/Story_and_Quest_Guide.pdf."""
import os
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.platypus import (SimpleDocTemplate, Paragraph, Spacer, Preformatted, Table, TableStyle,
                                PageBreak, KeepTogether)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "docs", "Story_and_Quest_Guide.pdf")
os.makedirs(os.path.dirname(OUT), exist_ok=True)

INK = colors.HexColor("#2b2233")
NAVY = colors.HexColor("#27325a")
GOLD = colors.HexColor("#c9922e")
CREAM = colors.HexColor("#f7f0e1")
LINE = colors.HexColor("#d9c9a8")

ss = getSampleStyleSheet()
H1 = ParagraphStyle("H1", parent=ss["Heading1"], fontName="Helvetica-Bold", fontSize=17, textColor=NAVY, spaceBefore=6, spaceAfter=6)
H2 = ParagraphStyle("H2", parent=ss["Heading2"], fontName="Helvetica-Bold", fontSize=12.5, textColor=NAVY, spaceBefore=8, spaceAfter=3)
BODY = ParagraphStyle("B", parent=ss["BodyText"], fontName="Helvetica", fontSize=9.5, leading=12.6, textColor=INK, spaceAfter=4)
SMALL = ParagraphStyle("S", parent=BODY, fontSize=8.6, leading=11.5)
TIP = ParagraphStyle("T", parent=BODY, backColor=colors.HexColor("#fbf3dc"), borderColor=GOLD, borderWidth=0.8,
                     borderPadding=6, spaceBefore=6, spaceAfter=10, leftIndent=6, rightIndent=6)
CODE = ParagraphStyle("C", fontName="Courier", fontSize=7.9, leading=9.8, textColor=INK, backColor=CREAM,
                      borderColor=LINE, borderWidth=0.6, borderPadding=6, leftIndent=6, rightIndent=6, spaceBefore=3, spaceAfter=7)
TITLE = ParagraphStyle("Ti", parent=H1, fontSize=24, leading=28, spaceAfter=4)
SUB = ParagraphStyle("Su", parent=BODY, fontSize=11, textColor=colors.HexColor("#6b5a4a"), spaceAfter=12)


def p(t, st=BODY):
    return Paragraph(t, st)


def code(t):
    return Preformatted(t.strip("\n"), CODE)


def table(rows, widths):
    data = [[Paragraph(c, SMALL) for c in r] for r in rows]
    t = Table(data, colWidths=widths, repeatRows=1)
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), NAVY),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, CREAM]),
        ("GRID", (0, 0), (-1, -1), 0.4, LINE),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("TOPPADDING", (0, 0), (-1, -1), 3), ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
    ]))
    return t


def hdr(rows):
    rows[0] = [f"<font color='white'><b>{c}</b></font>" for c in rows[0]]
    return rows


def page_deco(canvas, doc):
    canvas.saveState()
    canvas.setFillColor(GOLD)
    canvas.rect(0, A4[1] - 6 * mm, A4[0], 6 * mm, stroke=0, fill=1)
    canvas.setFont("Helvetica", 8)
    canvas.setFillColor(colors.HexColor("#8a7a66"))
    canvas.drawString(18 * mm, 10 * mm, "Willowmere - Story & Quest Guide")
    canvas.drawRightString(A4[0] - 18 * mm, 10 * mm, f"page {doc.page}")
    canvas.restoreState()


S = []
S += [Spacer(1, 6 * mm), p("Story &amp; Quest Guide", TITLE),
      p("How to add your own scenes, character conversations and quests to Willowmere - no coding needed, only text files.", SUB)]

S += [p("1. Where everything lives", H1),
      p("All story content is plain JSON text in the <b>data/</b> folder. Open the files in VS Code: it colours them and warns you about a missing comma."),
      table(hdr([["File", "What it holds"],
                 ["data/scenes/main_story.json", "Main-story scenes (prologue, the stone, the orchard, ...)"],
                 ["data/scenes/characters.json", "Conversations with characters (intro, small talk, love scenes)"],
                 ["data/scenes/<i>anything</i>.json", "You may add new scene files - every file in data/scenes is loaded"],
                 ["data/quests.json", "Quests: title, stages, goals, rewards"],
                 ["data/characters.json", "Characters: <b>talk</b> table, routines, favours, gifts, dance rules"],
                 ["data/jobs.json", "Work, training and chores (once-a-day jobs that earn favour)"],
                 ["data/maps/*.json", "Maps: objects (doors, signs, job boards), triggers, rooms"]]),
            [62 * mm, 108 * mm]),
      p("The game reads these files when it starts. Save the file, start the game again, and your change is in.", TIP)]

S += [p("2. Scenes: a conversation, step by step", H1),
      p("A scene is a list of <b>steps</b> played top to bottom. Each step is one line. The id (here <b>sera_rooftop</b>) is how the rest of the game calls it."),
      code('''
"sera_rooftop": {
  "caption": "The Manor Roof - Night",
  "steps": [
    {"show": "player", "at": "left"}, {"show": "sera", "at": "right"},
    {"say": "sera", "text": "Couldn't sleep either, {player}?"},
    {"choice": [
      {"text": "\\"I was looking for you.\\"", "effects": {"love": {"sera": 3}}, "goto": "warm"},
      {"text": "\\"Just getting air.\\"", "goto": "end"}
    ]},
    {"label": "warm"},
    {"say": "sera", "face": "default", "text": "...That's a nice thing to hear."},
    {"label": "end"},
    {"effects": {"set_flag": "saw_sera_rooftop"}}
  ]
}'''),
      table(hdr([["Step", "What it does"],
                 ['{"say": "lirael", "text": "..."}', 'A line of dialogue. <b>narrator</b> and <b>player</b> work too. <b>{player}</b> becomes the hero\'s name.'],
                 ['{"show": "sera", "at": "right"}', 'Brings a portrait on screen (left / right). <b>{"hide": "sera"}</b> removes it.'],
                 ['"face": "sad"', 'Add to a say/show step to change the expression (if the character has that portrait).'],
                 ['{"choice": [ ... ]}', 'Buttons. Each option: <b>text</b>, optional <b>effects</b>, <b>goto</b>, <b>if</b> (hide it), <b>require</b> (shown greyed out until met).'],
                 ['{"label": "x"} / {"goto": "x"}', 'Jump marks. Use them to branch after a choice and meet again later.'],
                 ['{"effects": {...}}', 'Change the game: love, flags, items, money, quests ... (see section 5).'],
                 ['{"bg": "backgrounds/x.png", "caption": "..."}', 'Change the background picture and caption mid-scene.'],
                 ['{"dance": {"partner": "morwen", "max_steps": 4}}', 'Starts a dance; the scene continues afterwards.'],
                 ['"if": {...}', 'On any step: the step is skipped unless the condition is true (section 4).'],
                 ['{"end": true}', 'Stops the scene right here.']]),
            [62 * mm, 108 * mm]),
      p("Always put the <b>show</b> steps first, and end a branch with <b>goto</b> so it does not fall through into the next branch.", TIP)]

S += [p("3. Making characters say it: the talk table", H1),
      p("When you click <b>Talk</b>, the game looks at that character's <b>talk</b> list in data/characters.json, keeps the entries whose <b>if</b> is true, and plays the one with the highest <b>priority</b>. <b>once</b> means it plays a single time."),
      code('''
"talk": [
  {"scene": "lirael_intro",  "if": {"not_flag": "met_lirael"}, "priority": 100},
  {"scene": "lirael_secret", "if": {"love": {"lirael": 50}, "obedience": {"lirael": 20}},
                             "once": true, "priority": 50},
  {"scene": "lirael_mid",    "if": {"love": {"lirael": 30}}, "priority": 20},
  {"scene": "lirael_home",   "if": {"flag": "met_lirael",
                             "any": [{"map": "manor"}, {"map": "manor_up"}]}, "priority": 15},
  {"scene": "lirael_low",    "if": {"flag": "met_lirael"}, "priority": 10}
]'''),
      p("<b>A good ladder of priorities</b> keeps the story in order:"),
      table(hdr([["Priority", "Use it for"],
                 ["100", "First meeting (the intro). Must set <b>meet</b> in its effects so it never repeats."],
                 ["80 - 90", "Main-story moments that must not be missed (Morwen explaining the stone)."],
                 ["40 - 60", "Relationship milestones, usually <b>once</b>, gated by love / obedience / a finished quest."],
                 ["15 - 30", "Small talk that depends on place or love level."],
                 ["10", "Default small talk - always true after meeting, so there is always something to say."]]),
            [28 * mm, 142 * mm]),
      p("<b>Love and obedience</b> run from 0 to 100. Good milestones: 15 (friendly, may visit their home), 25-30 (opens up), 40 (trusts you: dress up, bedroom), 60 (devoted). Choices give +1 to +5; a quest reward +10 to +20. Each character's <b>relationship</b> block sets how fast they warm up (love_gain) or cool down (love_loss).", TIP)]

S += [p("4. Conditions (\"if\", \"goal\", \"require\")", H1),
      p("A condition is a small object. Several keys in one object must <b>all</b> be true. Numbers mean <b>at least</b>."),
      table(hdr([["Condition", "True when"],
                 ['"flag": "met_jax"  /  ["a", "b"]', "the flag(s) are set"],
                 ['"not_flag": "evicted"', "the flag is not set"],
                 ['"love": {"lirael": 30}', "love with Lirael is 30 or more (same for <b>obedience</b>)"],
                 ['"stat": {"rhythm": 3}', "the player's stat level is at least 3"],
                 ['"item": {"moonpetal": 2}', "the player carries at least 2"],
                 ['"money": 50', "the player has 50 coins or more"],
                 ['"met": "celine"', "the player has met Celine"],
                 ['"quest_active": "id" / "quest_done": "id"', "the quest is running / finished"],
                 ['"quest_stage": {"main_veil": 1}', "the quest is exactly at that stage (0 = first)"],
                 ['"hour": [20, 4]', "the clock is between 20:00 and 04:00 (wraps past midnight)"],
                 ['"day_min": 3  /  "day_mod": [2, 0]', "day 3 or later / every second day"],
                 ['"map": "manor"', "the player is on that map"],
                 ['"dance_rank": "B"', "the last dance scored B or better"],
                 ['"wearing_style": {"char": "player", "style": "elegant", "min": 2}', "at least 2 worn items of that style"],
                 ['"any": [ {...}, {...} ]', "at least one of the conditions is true"],
                 ['"all": [ ... ]  /  "not": {...}', "all are true / the condition is false"]]),
            [72 * mm, 98 * mm])]

S += [p("5. Effects (what a choice or reward changes)", H1),
      table(hdr([["Effect", "What happens"],
                 ['"love": {"sera": 3}', "love with Sera +3 (use a negative number to lower it). <b>obedience</b> works the same."],
                 ['"set_flag": "x"  /  "clear_flag": "x"', "remember (or forget) that something happened. Flags are your story memory."],
                 ['"meet": "celine"', "marks the character as met (sets met_celine)"],
                 ['"give_item": {"bread": 1}  /  "take_item": {...}', "adds / removes items (a notice pops up)"],
                 ['"money": 30', "coins (negative to pay)"],
                 ['"stat_xp": {"technique": 10}  /  "stat": {"resonance": 1}', "training experience / whole levels"],
                 ['"stamina": 20  /  "mana": 20  /  "time": 1', "restore stamina or mana / pass hours"],
                 ['"favour": {"lirael": 2}', "favour points to spend on Ask a favour"],
                 ['"start_quest": "id"  /  "advance_quest": "id"', "begins a quest / pushes it one stage on"],
                 ['"unlock_move": "moonlit_spin"', "teaches a dance move"],
                 ['"scene": "id"', "plays another scene afterwards"],
                 ['"notify": "text"', "a small message in the corner"],
                 ['"warp": {"map": "manor", "x": 10, "y": 9}', "moves the player"],
                 ['"equip": {"borrik": "harvest_mantle"}', "dresses a character"],
                 ['"weather": "rain"', "changes the weather"]]),
            [72 * mm, 98 * mm])]

S += [p("6. Quests", H1),
      p("A quest is a list of <b>stages</b>. Each stage has the text shown in the quest log and a <b>goal</b> condition. The game checks goals by itself: as soon as a goal is true, the quest moves to the next stage. When the last stage is done, the <b>rewards</b> are applied."),
      code('''
"aldous_key": {
  "title": "The Dance Master's Cellar",
  "description": "Pim says Rosewood Manor's first owner locked the cellar and took the key.",
  "stages": [
    {"text": "Ask Lirael whether she has seen an old key.", "goal": {"flag": "asked_lirael_key"}},
    {"text": "Search the Ashen Orchard for Master Aldous's key.",
     "goal": {"item": {"aldous_key": 1}},
     "on_complete": {"notify": "The key is warm, as if someone just held it."}},
    {"text": "Open the cellar door in the manor hallway.", "goal": {"flag": "cellar_open"}}
  ],
  "rewards": {"love": {"lirael": 5, "sera": 5}, "money": 40, "start_quest": "aldous_school"}
}'''),
      table(hdr([["Field", "Meaning"],
                 ["main: true", "main story: listed first in the log and shown as the on-screen objective"],
                 ["goal", "any condition from section 4"],
                 ["on_complete", "effects applied when this one stage finishes (play a scene, give an item)"],
                 ['manual: true', 'a stage that never completes by itself - for "to be continued"'],
                 ["rewards", "effects applied when the whole quest is finished; start_quest chains the next one"]]),
            [32 * mm, 138 * mm])]

S += [p("7. Worked example: a new quest from start to finish", H1),
      p("Pim already hints at a locked cellar (scene <b>pim_mid</b> sets the flag <b>heard_of_aldous</b>). Here is how you would turn that hook into a real quest."),
      p("<b>Step 1 - write the quest</b> (the code in section 6) into data/quests.json."),
      p("<b>Step 2 - start it from a scene.</b> In data/scenes/characters.json, add <b>\"start_quest\": \"aldous_key\"</b> to the last effects step of <b>pim_mid</b>."),
      p("<b>Step 3 - write Lirael's answer</b> and put it in her talk table, only while the quest is at stage 0:"),
      code('''
"lirael_key": {"steps": [
  {"show": "player", "at": "left"}, {"show": "lirael", "at": "right"},
  {"say": "lirael", "text": "A key? Sera found one in the orchard ash once.
                             She threw it back. Said it hummed."},
  {"effects": {"set_flag": "asked_lirael_key", "love": {"lirael": 1}}}
]}

talk entry:  {"scene": "lirael_key", "if": {"quest_stage": {"aldous_key": 0}}, "priority": 70}'''),
      p("<b>Step 4 - put the key on a map.</b> A pickup object in data/maps/orchard.json:"),
      code('''{"id": "aldous_key_spot", "type": "pickup", "x": 12, "y": 4, "item": "aldous_key", "qty": 1,
 "label": "Something glinting", "if": {"quest_active": "aldous_key"}}'''),
      p("Add the item <b>aldous_key</b> to data/items.json (copy an existing quest item and change name, description and icon)."),
      p("<b>Step 5 - the door.</b> A door object that only opens with the key, in data/maps/manor.json:"),
      code('''{"id": "cellar_door", "type": "door", "x": 4, "y": 8, "target": "manor_cellar", "tx": 3, "ty": 3,
 "label": "Cellar", "if_enter": {"item": {"aldous_key": 1}}, "locked_text": "Locked. An old brass lock."}'''),
      p("Entering the cellar can set <b>cellar_open</b> with a map trigger: <b>\"triggers\": [{\"id\": \"cellar_first\", \"scene\": \"cellar_found\"}]</b>, where that scene ends with <b>{\"effects\": {\"set_flag\": \"cellar_open\"}}</b>."),
      p("<b>Step 6 - test.</b> Run the automatic checks (they catch typos in scene ids, maps and items):", BODY),
      code('godot --headless --path . res://tests/test_runner.tscn'),
      p("It must end with <b>0 failed</b>. Then play: press F5 to quick-save before the new part, F9 to try again.", TIP)]

S += [p("8. Characters' lives: routines, rooms, chores, favours", H1),
      p("<b>Routine</b> (data/characters.json): where someone is from each hour. The latest <b>from</b> hour that has passed wins. <b>activity</b> shows under their name; <b>sleep</b>, <b>bathing</b>, <b>washing up</b> and <b>getting ready</b> lock the room's door and stop conversation."),
      code('''{"from": 22, "map": "manor_up", "room": "lirael_room", "x": 3, "y": 2, "activity": "reading", "wander": 1}'''),
      p("<b>Doors</b>: an inner door with <b>\"owner\"</b> and <b>\"invite_love\"</b> stays shut while the owner is inside and likes you less than that. <b>Stairs</b> to a private home use <b>if_enter</b> (for example love 15)."),
      p("<b>Chores</b> (data/jobs.json): type <b>chore</b>, once a day, with <b>favour</b> for the people who benefit. Put the job id in a map object's <b>jobs</b> list. <b>Favours</b> (data/characters.json, \"favours\"): name, cost, the line they say and effects."),
      code('''{"id": "lesson", "name": "A private dance lesson", "cost": 3,
 "say": "\\"Shoulders down. Again.\\"", "effects": {"time": 1, "stat_xp": {"technique": 12}}}'''),
      p("<b>Checklist for a good story beat</b>", H2),
      p("- Does it make sense <b>where</b> it can play? Add <b>map</b> / <b>hour</b> conditions.<br/>"
        "- Does it fit the <b>relationship</b>? Gate intimate scenes with love, bossy ones with obedience.<br/>"
        "- Does it <b>remember</b> itself? Use <b>once</b> or set a flag, so it doesn't repeat.<br/>"
        "- Is there a reward? A little love, a flag that opens the next scene, an item or a move.<br/>"
        "- Is there always a fallback line (priority 10) after the special scenes are used up?")]

doc = SimpleDocTemplate(OUT, pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm, bottomMargin=18 * mm,
                        title="Willowmere - Story & Quest Guide", author="Willowmere project")
doc.build(S, onFirstPage=page_deco, onLaterPages=page_deco)
print("wrote", OUT)
