#!/usr/bin/env python3
"""Headless Lua 5.1 test suite for EzSequencer (WoW: Forever Interface 16001)."""

from __future__ import annotations

import base64
from pathlib import Path

import lupa.lua51 as lupa

ROOT = Path(__file__).resolve().parent.parent
ADDON_DIR = ROOT / "EzSequencer"
LUA_FILES = ["Core.lua", "Codec.lua", "Engine.lua", "Bars.lua", "Picker.lua", "UI.lua"]


def create_env():
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()

    state = {
        "in_combat": False,
        "events": {},
        "mods": {"shift": False, "ctrl": False, "alt": False},
        "printed": [],
        "frames": {},
        "bindings": {"CLICK EzSeqButton1:LeftButton": "F", "ACTIONBUTTON2": "E"},
        "override_bindings": {},
        "action_slots": {},
        "spellbook": [
            {
                "name": "Frost",
                "iconID": 135846,
                "spells": [
                    {"name": "Frostbolt", "spellID": 116, "iconID": 135846, "subName": "Rank 1", "isPassive": False},
                    {"name": "Frostbolt", "spellID": 205, "iconID": 135846, "subName": "Rank 2", "isPassive": False},
                    {"name": "Frostbolt", "spellID": 8406, "iconID": 135846, "subName": "Rank 4", "isPassive": False},
                    {"name": "Ice Lance", "spellID": 30455, "iconID": 135844, "subName": "Rank 1", "isPassive": False},
                    {"name": "Ice Barrier", "spellID": 11426, "iconID": 135988, "subName": "Rank 1", "isPassive": False},
                    {"name": "Frost Mastery", "spellID": 99999, "iconID": 135846, "subName": "Passive", "isPassive": True},
                ],
            },
            {
                "name": "Fire",
                "iconID": 135812,
                "spells": [
                    {"name": "Fireball", "spellID": 133, "iconID": 135812, "subName": "Rank 1", "isPassive": False},
                    {"name": "Scorch", "spellID": 2948, "iconID": 135827, "subName": "Rank 1", "isPassive": False},
                ],
            },
            {
                "name": "Arcane",
                "iconID": 135735,
                "spells": [
                    {"name": "Arcane Missiles", "spellID": 5143, "iconID": 135735, "subName": "Rank 1", "isPassive": False},
                    {"name": "Counterspell", "spellID": 2139, "iconID": 135856, "subName": "", "isPassive": False},
                ],
            },
        ],
        "items": {
            1001: {"name": "Mana Ruby", "iconID": 134129, "classID": 0, "spell": "Replenish Mana"},
            2002: {"name": "Talisman of Ephemeral Power", "iconID": 133300, "classID": 4, "spell": "Ephemeral Power"},
            3003: {"name": "Linen Cloth", "iconID": 132889, "classID": 7, "spell": None},
        },
        "equipped": {13: 2002},
        "bags": {0: [(1, 1001), (2, 3003)]},
        "now": 1766680000,
    }

    # Pre-index flat spell slots
    flat_spells = []
    skill_lines = []
    for line in state["spellbook"]:
        offset = len(flat_spells)
        for sp in line["spells"]:
            flat_spells.append(sp)
        skill_lines.append({"name": line["name"], "iconID": line["iconID"], "offset": offset, "count": len(line["spells"])})

    spell_by_id = {sp["spellID"]: sp for sp in flat_spells}
    spell_by_name = {}
    for sp in flat_spells:
        spell_by_name[sp["name"]] = sp  # highest rank last

    def noop(*_args):
        return None

    def make_tex():
        tex = lua.table()
        vals = {"texture": None, "shown": True, "color": None}
        tex.SetTexture = lambda _s, t=None: vals.__setitem__("texture", t)
        tex.GetTexture = lambda _s: vals["texture"]
        tex.SetColorTexture = lambda _s, r, gr, b, a=1: vals.__setitem__("color", (r, gr, b, a))
        tex.SetVertexColor = noop
        tex.SetDesaturated = noop
        tex.SetAllPoints = noop
        tex.SetPoint = noop
        tex.ClearAllPoints = noop
        tex.SetSize = noop
        tex.SetBlendMode = noop
        tex.SetAlpha = noop
        tex.SetAtlas = noop
        tex.Show = lambda _s: vals.__setitem__("shown", True)
        tex.Hide = lambda _s: vals.__setitem__("shown", False)
        tex.IsShown = lambda _s: vals["shown"]
        tex.SetShown = lambda _s, v: vals.__setitem__("shown", bool(v))
        tex._vals = vals
        return tex

    def make_fs():
        fs = lua.table()
        vals = {"text": "", "shown": True, "font": ("Fonts\\FRIZQT__.TTF", 12, "")}
        fs.SetText = lambda _s, t="": vals.__setitem__("text", "" if t is None else str(t))
        fs.GetText = lambda _s: vals["text"]
        fs.SetPoint = noop
        fs.ClearAllPoints = noop
        fs.SetJustifyH = noop
        fs.SetJustifyV = noop
        fs.SetTextColor = noop
        fs.SetFont = lambda _s, f, sz, fl="": vals.__setitem__("font", (f, sz, fl))
        fs.GetFont = lambda _s: vals["font"]
        fs.SetWidth = noop
        fs.SetHeight = noop
        fs.Show = lambda _s: vals.__setitem__("shown", True)
        fs.Hide = lambda _s: vals.__setitem__("shown", False)
        fs.SetShown = lambda _s, v: vals.__setitem__("shown", bool(v))
        fs.IsShown = lambda _s: vals["shown"]
        return fs

    def make_frame(ftype="Frame", name=None, parent=None, template=None):
        attrs = {}
        scripts = {}
        hooks = {}
        frame_refs = {}
        vals = {
            "shown": True,
            "alpha": 1.0,
            "text": "",
            "id": 0,
            "w": 36,
            "h": 36,
            "scale": 1.0,
            "mouse": True,
            "mouse_over": False,
        }
        wrapped_on_click = []

        f = lua.table()
        f._name = name
        f._attrs = attrs
        f._vals = vals
        f._wrapped_onclick = wrapped_on_click

        if template and "ActionButtonTemplate" in template:
            f.icon = make_tex()
            f.Count = make_fs()
            f.HotKey = make_fs()
            cd = lua.table()
            cd.Clear = noop
            cd.SetCooldown = noop
            cd.SetCooldownFromDurationObject = noop
            f.cooldown = cd

        def get_name(_s):
            return name

        def register_event(_s, ev):
            state["events"].setdefault(ev, []).append(f)

        def unregister_all(_s):
            for ev, lst in list(state["events"].items()):
                state["events"][ev] = [x for x in lst if x is not f]

        def set_script(_s, k, fn):
            scripts[k] = fn

        def get_script(_s, k):
            return scripts.get(k)

        def hook_script(_s, k, fn):
            hooks.setdefault(k, []).append(fn)

        def set_attr(_s, k, v):
            if v is None:
                attrs.pop(k, None)
            else:
                attrs[k] = v

        def get_attr(_s, k):
            return attrs.get(k)

        def call_method(_s, method_name, *args):
            fn = f[method_name]
            if fn is not None:
                return fn(f, *args)
            return None

        def build_restricted_env(self_frame):
            env = lua.table()
            env.self = self_frame
            env.math = g.math
            env.string = g.string
            env.tostring = g.tostring
            env.tonumber = g.tonumber
            env.type = g.type
            env.IsShiftKeyDown = lambda: state["mods"]["shift"]
            env.IsControlKeyDown = lambda: state["mods"]["ctrl"]
            env.IsAltKeyDown = lambda: state["mods"]["alt"]
            env.GetBonusBarOffset = lambda: 0
            env.GetActionInfo = lambda slot: ("spell", 1) if slot in state["action_slots"] else None
            # Explicitly omit GetTime() to match WoW RestrictedEnvironment!
            return env

        def run_snippet(code, self_frame, extra_vars=None):
            env = build_restricted_env(self_frame)
            if extra_vars:
                for k, v in extra_vars.items():
                    env[k] = v
            # Load chunk via Lua 5.1 loadstring + setfenv
            loader = lua.eval(
                """
                function(code, env)
                    local fn, err = loadstring(code)
                    if not fn then error("Snippet compile error: " .. tostring(err)) end
                    setfenv(fn, env)
                    return fn()
                end
                """
            )
            return loader(code, env)

        def execute(_s, code):
            return run_snippet(code, f)

        def set_frame_ref(_s, key, ref):
            frame_refs[key] = ref

        def get_frame_ref(_s, key):
            return frame_refs.get(key)

        def wrap_script(_s, target, script_name, header_code):
            if script_name == "OnClick":
                target._wrapped_onclick.append(lambda: run_snippet(header_code, target))
            elif script_name == "OnAttributeChanged":
                target._wrapped_oac = lambda n, v: run_snippet(header_code, target, {"name": n, "value": v})

        def simulate_click(mouse_btn="LeftButton"):
            for wfn in wrapped_on_click:
                wfn()
            if "OnClick" in scripts and scripts["OnClick"] is not None:
                scripts["OnClick"](f, mouse_btn)
            for hfn in hooks.get("OnClick", []):
                hfn(f, mouse_btn)

        f.GetName = get_name
        f.RegisterEvent = register_event
        f.UnregisterAllEvents = unregister_all
        f.SetScript = set_script
        f.GetScript = get_script
        f.HookScript = hook_script
        f.SetAttribute = set_attr
        f.GetAttribute = get_attr
        f.GetEffectiveAttribute = get_attr
        f.CallMethod = call_method
        f.Execute = execute
        f.SetFrameRef = set_frame_ref
        f.GetFrameRef = get_frame_ref
        f.WrapScript = wrap_script
        f.SimulateClick = simulate_click
        f.CreateTexture = lambda _s, *_a: make_tex()
        f.CreateFontString = lambda _s, *_a: make_fs()
        f.SetBackdrop = noop
        f.SetBackdropColor = noop
        f.SetBackdropBorderColor = noop
        f.SetSize = lambda _s, w, h: (vals.__setitem__("w", w), vals.__setitem__("h", h))
        f.GetWidth = lambda _s: vals["w"]
        f.GetHeight = lambda _s: vals["h"]
        f.SetHeight = lambda _s, h: vals.__setitem__("h", h)
        f.SetWidth = lambda _s, w: vals.__setitem__("w", w)
        f.SetScale = lambda _s, sc: vals.__setitem__("scale", sc)
        f.GetEffectiveScale = lambda _s: vals["scale"]
        f.GetScale = lambda _s: vals["scale"]
        f.SetAlpha = lambda _s, a: vals.__setitem__("alpha", a)
        f.GetAlpha = lambda _s: vals["alpha"]
        f.SetPoint = noop
        f.ClearAllPoints = noop
        f.GetPoint = lambda _s, _i=1: ("CENTER", None, "CENTER", 0, 0)
        f.SetAllPoints = noop
        f.SetFrameStrata = noop
        f.SetFrameLevel = noop
        f.SetClampedToScreen = noop
        f.SetMovable = noop
        f.EnableMouse = lambda _s, v: vals.__setitem__("mouse", bool(v))
        f.RegisterForDrag = noop
        f.RegisterForClicks = noop
        f.StartMoving = noop
        f.StopMovingOrSizing = noop
        f.SetScrollChild = noop
        f.SetID = lambda _s, i: vals.__setitem__("id", i)
        f.GetID = lambda _s: vals["id"]
        f.SetFontObject = noop
        f.SetAutoFocus = noop
        f.SetMultiLine = noop
        f.SetNumeric = noop
        f.ClearFocus = noop
        f.HighlightText = noop
        f.SetText = lambda _s, t="": vals.__setitem__("text", "" if t is None else str(t))
        f.GetText = lambda _s: vals["text"]
        f.Show = lambda _s: vals.__setitem__("shown", True)
        f.Hide = lambda _s: vals.__setitem__("shown", False)
        f.SetShown = lambda _s, v: vals.__setitem__("shown", bool(v))
        f.IsShown = lambda _s: vals["shown"]
        f.IsVisible = lambda _s: vals["shown"]
        f.IsMouseOver = lambda _s: vals["mouse_over"]
        f.GetLeft = lambda _s: 100
        f.GetBottom = lambda _s: 100

        if name:
            g[name] = f
            state["frames"][name] = f
        return f

    # Globals
    g.CreateFrame = make_frame
    g.UIParent = make_frame("Frame", "UIParent")
    g.Minimap = make_frame("Frame", "Minimap")
    g.BackdropTemplateMixin = lua.table()
    g.SlashCmdList = lua.table()
    g.SOUNDKIT = lua.table_from({"IG_MAINMENU_OPTION_CHECKBOX_ON": 856})
    g.PlaySound = noop
    g.time = lambda: state["now"]
    g.GetBuildInfo = lambda: ("1.60.1", "70338", "Dec 2026", 16001)
    g.UnitClass = lambda _u: ("Mage", "MAGE", 8)
    g.InCombatLockdown = lambda: state["in_combat"]
    g.IsShiftKeyDown = lambda: state["mods"]["shift"]
    g.IsControlKeyDown = lambda: state["mods"]["ctrl"]
    g.IsAltKeyDown = lambda: state["mods"]["alt"]
    g.print = lambda *args: state["printed"].append(" ".join(str(a) for a in args))
    g.GetBindingKey = lambda cmd: state["bindings"].get(cmd)
    def to_lua(val):
        if isinstance(val, dict):
            return lua.table_from({k: to_lua(v) for k, v in val.items()})
        if isinstance(val, (list, tuple)):
            return lua.table_from([to_lua(v) for v in val])
        return val

    def make_steps(rows):
        return to_lua(rows)

    g._to_lua = to_lua
    g.GetBindingText = lambda k, _prefix=None, _abbr=False: k
    g.GetActionInfo = lambda slot: ("spell", 1) if slot in state["action_slots"] else None
    g.SetOverrideBindingClick = lambda _o, _p, k, t: state["override_bindings"].__setitem__(k, t)
    g.ClearOverrideBindings = lambda _o: state["override_bindings"].clear()
    g.GetInventoryItemID = lambda _u, slot: state["equipped"].get(slot)
    g.GetInventoryItemLink = lambda _u, slot: f"item:{state['equipped'][slot]}" if slot in state["equipped"] else None
    g.GetCursorPosition = lambda: (500, 500)
    g.GetCursorInfo = lambda: None
    g.ClearCursor = noop

    tip = make_frame("GameTooltip", "GameTooltip")
    tip.SetOwner = noop
    tip.SetText = noop
    tip.AddLine = noop
    tip.SetSpellByID = noop
    tip.SetHyperlink = noop
    g.GameTooltipTextRight1 = make_fs()

    g.Enum = lua.table_from({
        "SpellBookSpellBank": {"Player": 0},
        "SpellBookItemType": {"Spell": 1, "FutureSpell": 2, "Flyout": 3},
        "ItemClass": {"Consumable": 0, "Armor": 4, "TradeGoods": 7},
    })

    g.C_AddOns = lua.table_from({"GetAddOnMetadata": lambda _a, k: "0.1.0" if k == "Version" else None})

    g.C_CreatureInfo = lua.table_from({
        "GetClassInfo": lambda cid: lua.table_from({"className": "Mage", "classFile": "MAGE"}) if cid == 8 else None
    })

    g.C_SpellBook = lua.table_from({
        "GetNumSpellBookSkillLines": lambda: len(skill_lines),
        "GetSpellBookSkillLineInfo": lambda idx: lua.table_from({
            "name": skill_lines[idx - 1]["name"],
            "iconID": skill_lines[idx - 1]["iconID"],
            "itemIndexOffset": skill_lines[idx - 1]["offset"],
            "numSpellBookItems": skill_lines[idx - 1]["count"],
        }) if 1 <= idx <= len(skill_lines) else None,
        "GetSpellBookItemInfo": lambda slot, _bank=0: lua.table_from({
            "name": flat_spells[slot - 1]["name"],
            "spellID": flat_spells[slot - 1]["spellID"],
            "iconID": flat_spells[slot - 1]["iconID"],
            "subName": flat_spells[slot - 1]["subName"],
            "isPassive": flat_spells[slot - 1]["isPassive"],
            "itemType": 1,
        }) if 1 <= slot <= len(flat_spells) else None,
        "GetSpellBookItemName": lambda slot, _bank=0: (
            flat_spells[slot - 1]["name"], flat_spells[slot - 1]["subName"]
        ) if 1 <= slot <= len(flat_spells) else None,
    })

    def get_spell_info(query):
        sp = None
        if isinstance(query, (int, float)):
            sp = spell_by_id.get(int(query))
        elif isinstance(query, str):
            base = query.split("(")[0].strip()
            if "(" in query:
                sub = query.split("(", 1)[1].rstrip(")")
                for s in flat_spells:
                    if s["name"] == base and s["subName"] == sub:
                        sp = s
                        break
            if not sp:
                sp = spell_by_name.get(base)
        if not sp:
            return None
        return lua.table_from({"name": sp["name"], "spellID": sp["spellID"], "iconID": sp["iconID"]})

    g.C_Spell = lua.table_from({
        "GetSpellInfo": get_spell_info,
        "GetSpellSubtext": lambda sid: spell_by_id[int(sid)]["subName"] if int(sid) in spell_by_id else "",
        "IsSpellPassive": lambda sid: spell_by_id[int(sid)]["isPassive"] if int(sid) in spell_by_id else False,
        "GetSpellCooldown": lambda _sid: lua.table_from({"startTime": 0, "duration": 0, "modRate": 1}),
        "GetSpellDisplayCount": lambda _sid: "",
        "IsSpellUsable": lambda _sid: (True, False),
        "IsSpellInRange": lambda _sid, _u="target": True,
        "RequestLoadSpellData": noop,
    })

    def get_item_info(query):
        iid = None
        if isinstance(query, (int, float)):
            iid = int(query)
        elif isinstance(query, str):
            if query.startswith("item:"):
                iid = int(query.split(":")[1])
            else:
                for k, v in state["items"].items():
                    if v["name"] == query:
                        iid = k
                        break
        if iid not in state["items"]:
            return None
        it = state["items"][iid]
        return (it["name"], f"item:{iid}", 3, 40, 1, "Misc", "Other", 1, "", it["iconID"], 0, it["classID"])

    def get_item_instant(query):
        info = get_item_info(query)
        if not info:
            return None
        for k, v in state["items"].items():
            if v["name"] == info[0]:
                return (k, "Misc", "Other", "", info[9], info[11], 0)
        return None

    g.C_Item = lua.table_from({
        "GetItemInfo": get_item_info,
        "GetItemInfoInstant": get_item_instant,
        "GetItemSpell": lambda iid: state["items"][int(iid)]["spell"] if int(iid) in state["items"] else None,
    })

    g.C_Container = lua.table_from({
        "GetContainerNumSlots": lambda bag: len(state["bags"].get(bag, [])),
        "GetContainerItemInfo": lambda bag, slot: (
            lua.table_from({"itemID": state["bags"][bag][slot - 1][1], "hyperlink": f"item:{state['bags'][bag][slot - 1][1]}"})
            if bag in state["bags"] and 1 <= slot <= len(state["bags"][bag]) else None
        ),
    })

    g.Settings = lua.table_from({
        "RegisterVerticalLayoutCategory": lambda name: lua.table_from({"name": name}),
        "RegisterAddOnSetting": lambda *_a: lua.table_from({"SetValueChangedCallback": noop}),
        "CreateCheckbox": noop,
        "RegisterAddOnCategory": noop,
    })

    # Pre-create Blizzard ActionButton1..2 so override tests can bind them
    ab1 = make_frame("CheckButton", "ActionButton1", g.UIParent, "ActionButtonTemplate")
    ab1.SetID(ab1, 1)
    ab2 = make_frame("CheckButton", "ActionButton2", g.UIParent, "ActionButtonTemplate")
    ab2.SetID(ab2, 2)

    # Load addon files using the exact WoW vararg contract (addonName, addonTable)
    addon_table = lua.table()
    loader = lua.eval("function(code, chunk, name, ns) local fn, err = loadstring(code, chunk); if not fn then error(err) end; return fn(name, ns) end")
    for fname in LUA_FILES:
        src = (ADDON_DIR / fname).read_text(encoding="utf-8")
        loader(src, fname, "EzSequencer", addon_table)

    def fire_event(ev, *args):
        for fr in list(state["events"].get(ev, [])):
            sc = fr.GetScript(fr, "OnEvent")
            if sc is not None:
                sc(fr, ev, *args)

    fire_event("ADDON_LOADED", "EzSequencer")
    return lua, addon_table, state, fire_event


def test_lifecycle_and_bindings():
    lua, ezs, state, _ = create_env()
    assert lua.globals().EzSequencerDB is not None
    assert lua.globals().EzSequencerCharDB is not None
    assert lua.globals()["BINDING_NAME_CLICK EzSeqButton1:LeftButton"] == "EzSequencer Slot 1"
    assert lua.globals().EzSeqButton1 is not None
    assert lua.globals().EzSeqButton12 is not None
    print("PASS: lifecycle_and_bindings")


def test_spell_rank_resolution():
    lua, ezs, _, _ = create_env()
    # Max rank -> bare spell name, highest known ID (8406)
    cast_txt, sid, _icon, _sub = ezs.ResolveCastableSpell(ezs, "Frostbolt", "")
    assert cast_txt == "Frostbolt" and sid == 8406, f"Got {cast_txt}, {sid}"

    # Pinned Rank 2 -> Frostbolt(Rank 2), ID 205
    cast_txt, sid, _icon, _sub = ezs.ResolveCastableSpell(ezs, "Frostbolt", 2)
    assert cast_txt == "Frostbolt(Rank 2)" and sid == 205, f"Got {cast_txt}, {sid}"

    # Requesting Rank 10 when only up to Rank 4 is known -> safely caps at Rank 4
    cast_txt, sid, _icon, _sub = ezs.ResolveCastableSpell(ezs, "Frostbolt", 10)
    assert cast_txt == "Frostbolt(Rank 4)" and sid == 8406, f"Got {cast_txt}, {sid}"

    # Passives excluded from spellbook categories
    sb = ezs.GetSpellBookData(ezs)
    names = [sb.categories[c].spells[i].name for c in range(1, len(sb.categories) + 1) for i in range(1, len(sb.categories[c].spells) + 1)]
    assert "Frost Mastery" not in names
    assert "Frostbolt" in names and "Fireball" in names
    print("PASS: spell_rank_resolution")


def test_sequential_and_priority():
    lua, ezs, _, _ = create_env()
    seq = ezs.NewSequence(ezs, "TestSeq", 8)
    seq.steps = lua.globals()._to_lua([
        {"spell": "Fireball", "actionType": "spell", "modifier": "none", "target": "default", "every": 1},
        {"spell": "Scorch", "actionType": "spell", "modifier": "none", "target": "default", "every": 1},
        {"spell": "Frostbolt", "actionType": "spell", "modifier": "none", "target": "default", "every": 1},
    ])
    ezs.SaveSequence(ezs, seq)
    ex = ezs.executors[seq.id]

    fired = []
    for _ in range(4):
        ex.SimulateClick()
        fired.append(ex.GetAttribute(ex, "macrotext"))
    assert [f.split("] ")[-1] for f in fired] == ["Fireball", "Scorch", "Frostbolt", "Fireball"], fired

    # Priority pyramid: 1, 1, 2, 1, 2, 3, 1
    seq.stepFunction = "Priority"
    ezs.SaveSequence(ezs, seq)
    pfired = []
    for _ in range(7):
        ex.SimulateClick()
        pfired.append(ex.GetAttribute(ex, "macrotext").split("] ")[-1])
    assert pfired == ["Fireball", "Fireball", "Scorch", "Fireball", "Scorch", "Frostbolt", "Fireball"], pfired
    print("PASS: sequential_and_priority")


def test_sweep_throttling_and_resets():
    lua, ezs, state, fire_event = create_env()
    seq = ezs.NewSequence(ezs, "DoTSeq", 8)
    seq.steps = lua.globals()._to_lua([
        {"spell": "Ice Barrier", "actionType": "spell", "modifier": "none", "target": "player", "every": 3, "resetTgt": True},
        {"spell": "Fireball", "actionType": "spell", "modifier": "none", "target": "default", "every": 1},
        {"spell": "Scorch", "actionType": "spell", "modifier": "none", "target": "default", "every": 1},
    ])
    ezs.SaveSequence(ezs, seq)
    ex = ezs.executors[seq.id]

    # Run 12 clicks (~4 sweeps under continuous button mashing)
    casts = []
    for _ in range(12):
        ex.SimulateClick()
        casts.append(ex.GetAttribute(ex, "macrotext").split("] ")[-1])

    # Ice Barrier fires on Sweep 1 (click 1), skipped on Sweeps 2 & 3, fires again on Sweep 4!
    assert casts[0] == "Ice Barrier", casts
    assert casts.count("Ice Barrier") == 2, f"Expected 2 Ice Barrier casts in 12 clicks, got {casts}"
    # Zero starvation of unthrottled fillers
    assert casts.count("Fireball") >= 4 and casts.count("Scorch") >= 4, casts

    # Target switch clears readySweep for resetTgt=true steps
    fire_event("PLAYER_TARGET_CHANGED")
    assert ex.GetAttribute(ex, "readySweep_1") == 0

    # Combat end clears all throttle counters & resets position when resetCombat=true
    ex.SimulateClick()
    assert ex.GetAttribute(ex, "readySweep_1") > 0
    fire_event("PLAYER_REGEN_ENABLED")
    assert ex.GetAttribute(ex, "readySweep_1") == 0
    assert ex.GetAttribute(ex, "pos") == 1
    print("PASS: sweep_throttling_and_resets")


def test_all_steps_throttled_never_deadlocks():
    lua, ezs, _, _ = create_env()
    seq = ezs.NewSequence(ezs, "AllThrottled", 8)
    seq.steps = lua.globals()._to_lua([
        {"spell": "Ice Barrier", "actionType": "spell", "modifier": "none", "every": 3},
        {"spell": "Scorch", "actionType": "spell", "modifier": "none", "every": 3},
    ])
    ezs.SaveSequence(ezs, seq)
    ex = ezs.executors[seq.id]
    results = []
    for _ in range(6):
        ex.SimulateClick()
        results.append(ex.GetAttribute(ex, "macrotext").split("] ")[-1])
    assert results == ["Ice Barrier", "Scorch", "Ice Barrier", "Scorch", "Ice Barrier", "Scorch"], results
    print("PASS: all_steps_throttled_never_deadlocks")


def test_stateless_modifier_overlays():
    lua, ezs, state, fire_event = create_env()
    seq = ezs.NewSequence(ezs, "ModSeq", 8)
    seq.steps = lua.globals()._to_lua([
        {"spell": "Fireball", "actionType": "spell", "modifier": "none"},
        {"spell": "Scorch", "actionType": "spell", "modifier": "none"},
        {"spell": "Counterspell", "actionType": "spell", "modifier": "shift"},
    ])
    ezs.SaveSequence(ezs, seq)
    ezs.AssignToDedicatedSlot(ezs, 1, seq.id)
    ex = ezs.executors[seq.id]

    # Press 1 -> Fireball (pos moves to 2)
    ex.SimulateClick()
    assert "Fireball" in ex.GetAttribute(ex, "macrotext")
    assert ex.GetAttribute(ex, "pos") == 2

    # Hold Shift -> live icon switches to Counterspell, click fires overlay WITHOUT advancing pos!
    state["mods"]["shift"] = True
    fire_event("MODIFIER_STATE_CHANGED")
    assert lua.globals().EzSeqButton1.icon._vals["texture"] == 135856
    ex.SimulateClick()
    assert "[mod:shift, nochanneling] Counterspell" in ex.GetAttribute(ex, "macrotext")
    assert ex.GetAttribute(ex, "pos") == 2, "Modifier click must NOT advance rotation step!"

    # Release Shift -> next click resumes at Scorch
    state["mods"]["shift"] = False
    fire_event("MODIFIER_STATE_CHANGED")
    ex.SimulateClick()
    assert "Scorch" in ex.GetAttribute(ex, "macrotext")
    print("PASS: stateless_modifier_overlays")


def test_chain_and_pre_post_formatting():
    lua, ezs, _, _ = create_env()
    seq = ezs.NewSequence(ezs, "ChainPrePost", 8)
    seq.preActions = lua.globals()._to_lua([
        {"actionType": "raw", "text": "/startattack"},
        {"actionType": "spell", "text": "Ice Barrier"},
    ])
    seq.postActions = lua.globals()._to_lua([
        {"actionType": "item", "text": "Mana Ruby"},
        {"actionType": "raw", "text": "/use [combat] 13"},
    ])
    seq.steps = lua.globals()._to_lua([
        {"spell": "Frostbolt", "rank": 2, "actionType": "spell", "modifier": "none", "resetTgt": True},
        {"spell": "Ice Lance", "actionType": "spell", "modifier": "none", "chained": True},
    ])
    compiled = ezs.CompileSequence(ezs, seq)
    macro = compiled.baseSteps[1].macro
    assert "/startattack" in macro, macro
    assert "/cast [nochanneling] Ice Barrier" in macro, macro
    assert "/castsequence [nomod, nochanneling] reset=combat/target Frostbolt(Rank 2), Ice Lance" in macro, macro
    assert "/use [nochanneling] Mana Ruby" in macro, macro
    assert "/use [nochanneling, combat] 13" in macro, macro
    print("PASS: chain_and_pre_post_formatting")


def test_codec_roundtrip_and_legacy_as_import():
    lua, ezs, _, _ = create_env()
    seq = ezs.NewSequence(ezs, "Pipe|Tilde~Name^=Test", 8)
    seq.stepFunction = "Priority"
    seq.resetTarget = True
    seq.icon = "Frostbolt"
    seq.preActions = lua.globals()._to_lua([{"actionType": "raw", "text": "/startattack"}])
    seq.postActions = lua.globals()._to_lua([{"actionType": "item", "text": "Mana Ruby"}])
    seq.steps = lua.globals()._to_lua([
        {"spell": "Frostbolt", "rank": 2, "actionType": "spell", "target": "mouseover", "modifier": "none", "every": 4, "resetTgt": False},
        {"spell": "Ice Lance", "actionType": "spell", "target": "default", "modifier": "shift", "every": 1},
    ])

    encoded = ezs.ExportSequence(ezs, seq)
    assert encoded.startswith("EZS1:"), encoded

    # Corrupted checksum must fail loudly
    bad = encoded[:-1] + ("A" if encoded[-1] != "A" else "B")
    res_bad, err_bad = ezs.ImportSequence(ezs, bad)
    assert res_bad is None and "Checksum mismatch" in err_bad, err_bad

    # Lossless roundtrip
    decoded, err = ezs.ImportSequence(ezs, encoded)
    assert err is None and decoded is not None, err
    assert decoded.name == "Pipe|Tilde~Name^=Test", decoded.name
    assert decoded.stepFunction == "Priority"
    assert decoded.resetTarget is True
    assert decoded.icon == "Frostbolt"
    assert decoded.preActions[1].actionType == "raw" and decoded.preActions[1].text == "/startattack"
    assert decoded.postActions[1].actionType == "item" and decoded.postActions[1].text == "Mana Ruby"
    assert decoded.steps[1].rank == "2" or decoded.steps[1].rank == 2
    assert decoded.steps[1].target == "mouseover" and decoded.steps[1].every == 4 and decoded.steps[1].resetTgt is False
    assert decoded.steps[2].modifier == "shift"

    # Legacy AscensionSequencer "AS..." string (with || delimiters!) must import cleanly
    legacy_payload = "||".join([
        "/startattack",
        "",
        "",
        "Priority",
        "true",
        "false",
        "Frostbolt",
        "shift",
        "Fireball~spell~default~12~true~false~none^Ice Lance~spell~default~~true~false~shift",
    ])
    legacy_str = "AS" + base64.b64encode(legacy_payload.encode("utf-8")).decode("ascii")
    leg_seq, leg_err = ezs.ImportSequence(ezs, legacy_str)
    assert leg_err is None and leg_seq is not None, leg_err
    assert leg_seq.stepFunction == "Priority"
    assert leg_seq.steps[1].spell == "Fireball" and leg_seq.steps[1].every == 3, leg_seq.steps[1].every
    assert leg_seq.steps[2].spell == "Ice Lance" and leg_seq.steps[2].modifier == "shift"
    print("PASS: codec_roundtrip_and_legacy_as_import")


def test_bars_override_yield_ui_and_delete():
    lua, ezs, state, _ = create_env()
    seq = ezs.NewSequence(ezs, "FrostOneBtn", 8)
    seq.steps = lua.globals()._to_lua([
        {"spell": "Frostbolt", "actionType": "spell", "modifier": "none"},
        {"spell": "Ice Lance", "actionType": "spell", "modifier": "none"},
    ])
    ezs.SaveSequence(ezs, seq)

    # Bind to dedicated slot and Blizzard ActionButton2
    assert ezs.AssignToDedicatedSlot(ezs, 1, seq.id) is True
    assert ezs.AssignToActionButton(ezs, "ActionButton2", seq.id) is True
    ab2 = lua.globals().ActionButton2
    assert ab2.GetAttribute(ab2, "type") == "click"
    cb = ab2.GetAttribute(ab2, "clickbutton")
    assert cb is not None and cb.GetName(cb) == f"EzSeqExec_{seq.id}"
    assert state["override_bindings"].get("E") == "EzSeqKeyProxy_ActionButton2"

    # Real action in slot causes secure handler to yield to type="action"
    state["action_slots"][2] = True
    ab2._wrapped_oac("action", 2)
    assert ab2.GetAttribute(ab2, "type") == "action"
    # Emptying slot restores type="click"
    del state["action_slots"][2]
    ab2._wrapped_oac("action", 2)
    assert ab2.GetAttribute(ab2, "type") == "click"

    # Summary string includes both slots and live hotkeys
    summary = ezs.GetBindingsSummaryForSequence(ezs, seq.id)
    assert "EzSeq #1 [F]" in summary and "Bar 1 #2 [E]" in summary, summary

    # Open UI and Picker cleanly
    ezs.ToggleUI(ezs, True)
    assert lua.globals().EzSequencerMainFrame.IsShown(lua.globals().EzSequencerMainFrame) is True
    ezs.OpenPicker(ezs, "spell", lambda _p: None)
    assert lua.globals().EzSequencerPickerFrame.IsShown(lua.globals().EzSequencerPickerFrame) is True

    # Usable item scanner returns Equipped + Consumables (excludes TradeGoods Linen Cloth)
    item_cats = ezs.ScanUsableItems(ezs)
    item_names = [item_cats[c]["items"][i].name for c in range(1, len(item_cats) + 1) for i in range(1, len(item_cats[c]["items"]) + 1)]
    assert "Mana Ruby" in item_names and "Talisman of Ephemeral Power" in item_names
    assert "Linen Cloth" not in item_names

    # Delete disarms slots and clears executor macrotext
    ex = ezs.executors[seq.id]
    assert ezs.DeleteSequence(ezs, seq.id) is True
    assert ezs.GetSequence(ezs, seq.id) is None
    assert ab2.GetAttribute(ab2, "clickbutton") is None
    assert ex.GetAttribute(ex, "macrotext") == ""
    assert ex.GetAttribute(ex, "baseCount") == 0
    print("PASS: bars_override_yield_ui_and_delete")


def main():
    test_lifecycle_and_bindings()
    test_spell_rank_resolution()
    test_sequential_and_priority()
    test_sweep_throttling_and_resets()
    test_all_steps_throttled_never_deadlocks()
    test_stateless_modifier_overlays()
    test_chain_and_pre_post_formatting()
    test_codec_roundtrip_and_legacy_as_import()
    test_bars_override_yield_ui_and_delete()
    print("\nALL 9 TEST GROUPS PASSED!")


if __name__ == "__main__":
    main()
