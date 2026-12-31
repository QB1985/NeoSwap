-- wheel.lua : the Ninja Elemental Wheel - casts the elemental Ninjutsu in order, each one setting up the next
-- (Katon > Suiton > Raiton > Doton > Huton > Hyoton > Katon...), and remembers the last one that landed so an
-- interrupted cycle picks up where it left off. Casts the highest tier you can (San, Ni, Ichi) that's off recast.
-- Pauses on its own when you're not engaged, when you're moving, or when you're out of the spell's tool.
-- On screen: a small wheel of the six elements. The next one pulses, the last one that landed has a gold ring,
-- and while it runs a light sweeps round it. Click: start / stop. Right-click: back to Katon. Drag: move it.
-- Runs while Ninja is your main or support job and the job's "Elemental Wheel" feature is on (job options).
local imgui  = require('imgui');
local theme  = require('ui.theme');
local config = require('configs.config');
local store  = require('core.store');
local jobs   = require('core.jobs');
local game   = require('core.game');
local bags   = require('core.bags');
local C, u32, tw = theme.C, theme.u32, theme.tw;

local wheel = {};

local NIN = 13;
wheel.ORDER = {
    { name = 'Katon',  tool = 'Uchitake',     id = 1161, col = { 1.00, 0.38, 0.27, 1 } },
    { name = 'Suiton', tool = 'Mizu-deppo',   id = 1176, col = { 0.30, 0.62, 1.00, 1 } },
    { name = 'Raiton', tool = 'Hiraishin',    id = 1173, col = { 0.72, 0.48, 1.00, 1 } },
    { name = 'Doton',  tool = 'Makibishi',    id = 1170, col = { 0.86, 0.68, 0.30, 1 } },
    { name = 'Huton',  tool = 'Kawahori-ogi', id = 1167, col = { 0.36, 0.89, 0.48, 1 } },
    { name = 'Hyoton', tool = 'Tsurara',      id = 1164, col = { 0.55, 0.92, 1.00, 1 } },
};
local UNIVERSAL = 'Chonofuda';         -- the tool any elemental Ninjutsu can use
local TIERS = { 'San', 'Ni', 'Ichi' };
local TIER_MARK = { Ichi = 'I', Ni = 'II', San = 'III' };

-- Which tiers the wheel may cast (the I / II / III toggles above it), kept in the settings: { Ichi = true, ... }
function wheel.tier_on(t)
    local c = config.get('wheel_tiers');
    if type(c) ~= 'table' then return true; end
    return c[t] ~= false;
end
function wheel.set_tier(t, on)
    local c = {};
    for _, k in ipairs(TIERS) do c[k] = wheel.tier_on(k); end
    c[t] = on and true or false;
    config.set('wheel_tiers', c);
end
local AFTER_CAST = 3.2;                -- seconds after a cast finishes before the next one
local PENDING_MAX = 8;                 -- seconds to wait for a cast we asked for to start / finish

wheel.running = false;                 -- the loop (off at every load)
wheel.state = 'off';                   -- what it's doing: off, ready, casting, waiting, paused
wheel.why = nil;                       -- why it's paused
local pending, ready_at, last_check = nil, 0, 0;
local warned_tool = nil;
local pos = { x = nil, z = nil, at = 0, moving_until = 0 };
local drag = nil;

local function clean(s) return (tostring(s or ''):gsub('%z.*', '')); end
local chat = require('chat');
local function say(m) print(chat.header('NeoSwap') .. chat.message(m)); end

-- the last element that landed (1-6, 0: none yet), kept between sessions
function wheel.last() return tonumber(config.get('wheel_last')) or 0; end
local function set_last(i) config.set('wheel_last', i); end
function wheel.next_index() return (wheel.last() % 6) + 1; end

----------------------------------------------------------------------------------------------------
-- On / off
----------------------------------------------------------------------------------------------------
function wheel.wanted(abbr)
    local j = store.job(abbr, false);
    local f = j and j.features;
    if f and f.wheel ~= nil then return f.wheel == true; end
    return abbr == 'NIN';
end
function wheel.set_wanted(abbr, on)
    local j = store.job(abbr, true);
    j.features = j.features or {};
    j.features.wheel = on and true or false;
    store.touch();
end
function wheel.available()
    local m, s = jobs.main(), jobs.sub();
    if m ~= NIN and s ~= NIN then return false; end
    local abbr = jobs.ABBR[m];
    return abbr ~= nil and wheel.wanted(abbr);
end
function wheel.set_running(on)
    if on and not wheel.available() then say('The Elemental Wheel needs Ninja as your main or support job (and its Job features switch on).'); return; end
    wheel.running = on and true or false;
    pending, warned_tool = nil, nil;
    say('Elemental Wheel ' .. (on and ('on: next is ' .. wheel.ORDER[wheel.next_index()].name) or 'off') .. '.');
end
function wheel.reset() set_last(0); pending = nil; say('Elemental Wheel: back to Katon.'); end

----------------------------------------------------------------------------------------------------
-- What to cast
----------------------------------------------------------------------------------------------------
local function nin_level()
    if jobs.main() == NIN then return jobs.main_level(); end
    if jobs.sub() == NIN then return jobs.sub_level(); end
    return 0;
end

local function recast_ready(id)
    local ok, v = pcall(function() return AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(id); end);
    return not ok or (tonumber(v) or 0) <= 0;
end
local function known(id)
    local ok, v = pcall(function() return AshitaCore:GetMemoryManager():GetPlayer():HasSpell(id); end);
    return not ok or v == true;
end

-- The best tier of element i to cast now: spell info, or nil and why
local function pick(i)
    local el = wheel.ORDER[i];
    local lv = nin_level();
    local any, picked = false, false;
    for _, t in ipairs(TIERS) do
      if wheel.tier_on(t) then
        picked = true;
        local s = game.spell_info(el.name .. ': ' .. t);
        if s and s.jobs[NIN] and s.jobs[NIN] <= lv and known(s.id) then
            any = true;
            if recast_ready(s.id) then return s; end
        end
      end
    end
    if not picked then return nil, 'no tier'; end
    return nil, any and 'recast' or 'unknown';
end

local tool_ids = {};
local function tool_id(name, fallback)
    if tool_ids[name] then return tool_ids[name]; end
    local id = fallback;
    pcall(function()
        local r = AshitaCore:GetResourceManager():GetItemByName(name, 0);
        if r and r.Id and r.Id > 0 then id = r.Id; end
    end);
    tool_ids[name] = id;
    return id;
end
local function in_inventory(id)
    if id == nil then return 0; end
    local o = bags.get().owned[id];
    return (o and o.where[0]) or 0;
end
local function has_tool(i)
    local el = wheel.ORDER[i];
    return in_inventory(tool_id(el.tool, el.id)) > 0 or in_inventory(tool_id(UNIVERSAL, 2972)) > 0;
end

local function moving()
    local now = os.clock();
    pcall(function()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        local ent = mm:GetEntity();
        local x, z = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
        if pos.x and (math.abs(x - pos.x) > 0.05 or math.abs(z - pos.z) > 0.05) then pos.moving_until = now + 0.6; end
        pos.x, pos.z = x, z;
    end);
    return now < pos.moving_until;
end

local BLOCKING = { 'sleep', 'stun', 'petrification', 'terror', 'silence', 'mute', 'amnesia', 'charm' };

local function pause(why) wheel.state, wheel.why = 'paused', why; end

function wheel.tick()
    if not wheel.available() then wheel.state, wheel.why = 'off', nil; return; end
    local now = os.clock();
    local mv = moving();                               -- (watch every frame)
    if not wheel.running then wheel.state, wheel.why = 'off', nil; return; end
    if now - last_check < 0.2 then return; end
    last_check = now;

    if pending then
        if now - pending.at < PENDING_MAX then wheel.state = 'casting'; return; end
        pending = nil;                                 -- (never started: try again)
    end
    if game.status() ~= 'Engaged' then pause('not engaged'); return; end
    if mv then pause('moving'); return; end
    local buffs = game.buffs();
    for _, b in ipairs(BLOCKING) do if buffs[b] then pause(b); return; end end
    local eng = require('core.engine');
    if eng.action ~= nil then wheel.state = 'waiting'; return; end
    if now < ready_at then wheel.state = 'waiting'; return; end

    local i = wheel.next_index();
    local el = wheel.ORDER[i];
    if not has_tool(i) then
        pause('out of ' .. el.tool);
        if warned_tool ~= el.tool then warned_tool = el.tool; say('Elemental Wheel paused: out of ' .. el.tool .. ' (or ' .. UNIVERSAL .. ') for ' .. el.name .. '.'); end
        return;
    end
    warned_tool = nil;
    local s, why = pick(i);
    if s == nil then
        if why == 'no tier' then pause('no tier picked');
        elseif why == 'unknown' then pause('no ' .. el.name .. ' in your tiers'); else wheel.state, wheel.why = 'waiting', 'recast'; end
        return;
    end
    wheel.state, wheel.why = 'casting', nil;
    pending = { at = now, id = s.id, el = i };
    AshitaCore:GetChatManager():QueueCommand(1, '/ma "' .. s.name .. '" <bt>');
end

-- Your spell results (0x028): a wheel spell that finished moves the wheel on; one that was interrupted doesn't.
local ELEMENT_OF = {};
function wheel.on_packet(e)
    if e.id ~= 0x028 then return; end
    local user = struct.unpack('L', e.data, 0x05 + 1);
    local me = 0;
    pcall(function() me = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    if user ~= me then return; end
    local cat = ashita.bits.unpack_be(e.data_raw, 10, 2, 4);
    local param = ashita.bits.unpack_be(e.data_raw, 10, 6, 16);
    if cat == 8 and param == 28787 then                -- (interrupted)
        if pending then pending = nil; ready_at = os.clock() + 1.0; end
        return;
    end
    if cat ~= 4 then return; end
    local i = ELEMENT_OF[param];
    if i == nil then
        pcall(function()
            local n = clean(AshitaCore:GetResourceManager():GetSpellById(param).Name[1]);
            local base = n:match('^(%a+):');
            for k, el in ipairs(wheel.ORDER) do if el.name == base then i = k; end end
        end);
        ELEMENT_OF[param] = i or false;
    end
    if pending then pending = nil; end
    ready_at = os.clock() + AFTER_CAST;
    if not i then return; end
    local msg = ashita.bits.unpack_be(e.data_raw, 28, 6, 10);
    if msg == 85 or msg == 284 then return; end        -- (fully resisted: it didn't land)
    set_last(i);
end

function wheel.on_zone() pending = nil; end

----------------------------------------------------------------------------------------------------
-- The indicator
----------------------------------------------------------------------------------------------------
local FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav);
local GOLD = { 1.00, 0.84, 0.29, 1 };
local PINK = { 1.00, 0.37, 0.82, 1 };
local DIM  = { 0.55, 0.52, 0.63, 1 };
local S = 76;                                  -- the wheel's size
local spin = 0;

local function xy(a, b) if type(a) == 'table' then return a.x or a[1], a.y or a[2]; end return a, b; end
local function a_(c, a) return { c[1], c[2], c[3], a }; end

function wheel.draw()
    if not wheel.available() then return; end
    local lh = imgui.GetTextLineHeight();
    local label = nil;
    if wheel.state == 'paused' then label = 'paused: ' .. tostring(wheel.why or '');
    elseif not wheel.running then label = 'off'; end
    local TR = lh + 4;                         -- the I / II / III row above the wheel
    -- the tier pills' widths (the window is at least as wide as they are, so none gets cut off)
    local marks, gap = { 'Ichi', 'Ni', 'San' }, 4;
    local ws, total = {}, 0;
    for i, t in ipairs(marks) do ws[i] = tw(TIER_MARK[t]) + 14; total = total + ws[i] + (i > 1 and gap or 0); end
    local Wd = math.max(S + 8, total + 2, label and (tw(label) + 12) or 0);
    local H = S + (label and (lh + 4) or 0);

    imgui.SetNextWindowPos({ tonumber(config.get('wheel_x')) or 40, tonumber(config.get('wheel_y')) or 120 }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    if imgui.Begin('##ns_wheel', { true }, FLAGS) then
      local ok, err = pcall(function()
        local x0, y0 = imgui.GetCursorScreenPos();
        local dl = imgui.GetWindowDrawList();
        -- the tier toggles: I II III, lit when the wheel may cast that tier
        do
            local bx = x0 + math.max(1, (Wd - total) / 2);
            for i, t in ipairs(marks) do
                imgui.SetCursorScreenPos({ bx, y0 });
                if imgui.InvisibleButton('##ns_wheel_t' .. t, { ws[i], TR }) then wheel.set_tier(t, not wheel.tier_on(t)); end
                local h = imgui.IsItemHovered();
                local on = wheel.tier_on(t);
                local fill = on and { PINK[1] * 0.42, PINK[2] * 0.42, PINK[3] * 0.42, 0.95 } or { 0.10, 0.09, 0.13, 0.85 };
                dl:AddRectFilled({ bx, y0 }, { bx + ws[i], y0 + TR }, u32(fill), TR / 2);
                dl:AddRect({ bx, y0 }, { bx + ws[i], y0 + TR }, u32({ PINK[1], PINK[2], PINK[3], (on and 0.85 or 0.3) + (h and 0.15 or 0) }), TR / 2, C.rall, 1);
                local m = TIER_MARK[t];
                dl:AddText({ bx + (ws[i] - tw(m)) / 2, y0 + 2 }, u32(on and { 1, 1, 1, 1 } or DIM), m);
                if h then theme.tip(t .. ' (' .. m .. '): ' .. (on and 'used' or 'not used') .. '\nClick to ' .. (on and 'stop the wheel casting' or 'let the wheel cast') .. ' the ' .. t .. ' tier.\nIt casts the highest tier that\'s on and off recast.'); end
                bx = bx + ws[i] + gap;
            end
        end
        y0 = y0 + TR + 3;
        imgui.SetCursorScreenPos({ x0, y0 });
        imgui.InvisibleButton('##ns_wheel_hit', { Wd, H });
        local hov, active = imgui.IsItemHovered(), imgui.IsItemActive();
        local mx, my = xy(imgui.GetMousePos());
        if active and drag == nil then
            drag = { sx = mx, sy = my, wx = tonumber(config.get('wheel_x')) or x0, wy = tonumber(config.get('wheel_y')) or y0, moved = false };
        end
        if drag then
            if active then
                if math.abs(mx - drag.sx) > 4 or math.abs(my - drag.sy) > 4 then drag.moved = true; end
                if drag.moved then
                    local cfg = config.raw();
                    cfg.wheel_x, cfg.wheel_y = math.floor(drag.wx + mx - drag.sx), math.floor(drag.wy + my - drag.sy);
                end
            else
                if drag.moved then config.set('wheel_x', config.get('wheel_x'));
                elseif hov then wheel.set_running(not wheel.running); end
                drag = nil;
            end
        end
        if hov and imgui.IsMouseClicked(1) then wheel.reset(); end

        local t = os.clock();
        local cx, cy = x0 + Wd / 2, y0 + S / 2;
        local R = S / 2 - 9;
        local run = wheel.running and wheel.state ~= 'paused';
        dl:AddCircleFilled({ cx, cy }, S / 2 - 1, u32({ 0.08, 0.07, 0.10, 0.85 }), 40);
        dl:AddCircle({ cx, cy }, R, u32({ 1, 1, 1, 0.07 }), 40, 1);

        -- the sweep: a light that runs round the ring while the wheel turns
        local ni, li = wheel.next_index(), wheel.last();
        local function ang(i) return -math.pi / 2 + (i - 1) * (math.pi * 2 / 6); end
        if run then
            spin = spin + 0.04;
            for k = 0, 10 do
                local a = spin - k * 0.07;
                dl:AddCircleFilled({ cx + math.cos(a) * R, cy + math.sin(a) * R }, 2.2 - k * 0.15, u32(a_(PINK, 0.55 - k * 0.05)), 8);
            end
        end

        -- the six elements
        for i, el in ipairs(wheel.ORDER) do
            local a = ang(i);
            local px, py = cx + math.cos(a) * R, cy + math.sin(a) * R;
            local is_next, is_last = (i == ni), (i == li);
            local r = is_next and 6.5 or 4.5;
            local alpha = (wheel.running and 1 or 0.55);
            if is_next and run then
                local p = 0.5 + 0.5 * math.sin(t * 6);
                r = 6 + p * 1.5;
                dl:AddCircleFilled({ px, py }, r + 4, u32(a_(el.col, 0.18 + 0.2 * p)), 16);
            end
            dl:AddCircleFilled({ px, py }, r, u32(a_(el.col, is_next and alpha or alpha * 0.55)), 16);
            if is_last then dl:AddCircle({ px, py }, r + 2.5, u32(GOLD), 16, 1.5); end
        end

        -- the middle: the next element's name
        local nx = wheel.ORDER[ni];
        local nm = nx.name;
        dl:AddText({ cx - tw(nm) / 2, cy - lh / 2 }, u32(wheel.running and a_(nx.col, 1) or DIM), nm);

        if label then dl:AddText({ x0 + (Wd - tw(label)) / 2, y0 + S + 2 }, u32(wheel.state == 'paused' and { 1, 0.62, 0.40, 1 } or DIM), label); end

        if hov and not (drag and drag.moved) then
            theme.tip('Elemental Wheel: ' .. (wheel.running and 'on' or 'off') .. '\nNext: ' .. nm ..
                (li > 0 and ('   Last landed: ' .. wheel.ORDER[li].name) or '') ..
                '\n\nClick: start / stop\nRight-click: back to Katon\nDrag: move it\n(/nswap wheel on | off | reset)');
        end
      end);
      if not ok and not wheel._err then wheel._err = true; print('[NeoSwap] wheel error: ' .. tostring(err)); end
    end
    imgui.End();
    imgui.PopStyleVar(2);
end

return wheel;
