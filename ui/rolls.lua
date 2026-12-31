-- rolls.lua : the Corsair Roll Tracker - a small on-screen list of your active Phantom Rolls.
-- One line per roll: its number (gold when lucky, pulsing red when unlucky, rainbow on 11, grey X on a bust),
-- the roll's name with its lucky / unlucky numbers, what it gives, a 1-11 strip and the time left. The total of
-- every active roll sits underneath. Only your own rolls, and only while Corsair is your main or support job
-- and the job's "Roll Tracker" feature is on (job options). Drag it to move it.
local imgui  = require('imgui');
local theme  = require('ui.theme');
local config = require('configs.config');
local store  = require('core.store');
local jobs   = require('core.jobs');
local game   = require('core.game');
local C, u32, tw = theme.C, theme.u32, theme.tw;

local rolls = {};

local COR = 17;
local DURATION = 300;      -- seconds a roll lasts
local GRACE = 3;           -- seconds after a roll before a missing buff counts as gone (the buff comes a moment later)
local W = 320;

local DATA = require('data.rolls');
local BY_NAME, BY_ID = {}, {};
for _, r in ipairs(DATA) do BY_NAME[r.name:lower()] = r; BY_ID[r.id] = r; end

rolls.active = {};          -- { { r = roll data, num, at = os.clock() of the last roll, bust } }, oldest first
local last = nil;           -- the roll Double-Up would add to
local drag = nil;

local function clean(s) return (tostring(s or ''):gsub('%z.*', '')); end

-- Is the tracker on now? (the main job's entry has it on, and COR is main or sub)
function rolls.wanted(abbr)
    local j = store.job(abbr, false);
    local f = j and j.features;
    if f and f.rolls ~= nil then return f.rolls == true; end
    return abbr == 'COR';                                 -- (on by default for COR itself)
end
function rolls.set_wanted(abbr, on)
    local j = store.job(abbr, true);
    j.features = j.features or {};
    j.features.rolls = on and true or false;
    store.touch();
end
function rolls.on()
    local m, s = jobs.main(), jobs.sub();
    if m ~= COR and s ~= COR then return false; end
    local abbr = jobs.ABBR[m];
    return abbr ~= nil and rolls.wanted(abbr);
end

local function find(r) for i, a in ipairs(rolls.active) do if a.r == r then return i, a; end end end

local function roll_of(param)
    local r = nil;
    pcall(function()
        local res = AshitaCore:GetResourceManager():GetAbilityById(param + 512);
        if res then r = BY_NAME[clean(res.Name[1]):lower()]; end
    end);
    return r or BY_ID[param];
end

-- An action packet (0x028): your Phantom Roll or Double-Up result.
function rolls.on_packet(e)
    if e.id ~= 0x028 then return; end
    local cat = ashita.bits.unpack_be(e.data_raw, 10, 2, 4);
    if cat ~= 6 then return; end
    local user = struct.unpack('L', e.data, 0x05 + 1);
    local me = 0;
    pcall(function() me = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    if user ~= me then return; end
    local param = ashita.bits.unpack_be(e.data_raw, 10, 6, 16);
    local r = roll_of(param);
    if r == nil then
        -- Double-Up reports the roll it adds to; if it didn't, it's the last one
        local n = nil;
        pcall(function() n = clean(AshitaCore:GetResourceManager():GetAbilityById(param + 512).Name[1]); end);
        if n ~= 'Double-Up' then return; end
        r = last;
        if r == nil then return; end
    end
    local num = ashita.bits.unpack_be(e.data_raw, 0, 213, 17);
    local msg = ashita.bits.unpack_be(e.data_raw, 28, 6, 10);
    local bust = num > 11 or msg == 426 or msg == 425 or msg == 422;
    local _, a = find(r);
    if a == nil then a = { r = r }; rolls.active[#rolls.active + 1] = a; end
    a.num, a.bust, a.at = math.min(num, 12), bust, os.clock();
    last = r;
end

function rolls.on_zone() rolls.active = {}; last = nil; end

-- Drop rolls that ran out or whose buff is gone (folded, dispelled, worn off).
local function prune()
    local now = os.clock();
    local buffs = game.buffs();
    for i = #rolls.active, 1, -1 do
        local a = rolls.active[i];
        local gone = now - a.at > DURATION;
        if not gone and now - a.at > GRACE then
            if a.bust then gone = buffs['bust'] == nil;
            else gone = buffs[a.r.name:lower()] == nil; end
        end
        if gone then table.remove(rolls.active, i); if last == a.r then last = nil; end end
    end
end

----------------------------------------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------------------------------------
local FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav);

local GOLD   = { 1.00, 0.84, 0.29, 1 };
local RED    = { 1.00, 0.30, 0.37, 1 };
local PINK   = { 1.00, 0.37, 0.82, 1 };
local GREY   = { 0.48, 0.45, 0.53, 1 };
local DIM    = { 0.55, 0.52, 0.63, 1 };

local function hsv(h)
    local i = math.floor(h * 6) % 6;
    local f = h * 6 - math.floor(h * 6);
    local q, t = 1 - f, f;
    local c = ({ { 1, t, 0 }, { q, 1, 0 }, { 0, 1, t }, { 0, q, 1 }, { t, 0, 1 }, { 1, 0, q } })[i + 1];
    return { 0.35 + 0.65 * c[1], 0.35 + 0.65 * c[2], 0.35 + 0.65 * c[3], 1 };
end

local function fmt(v, unit) return '+' .. tostring(v) .. (unit or ''); end
local function xy(a, b) if type(a) == 'table' then return a.x or a[1], a.y or a[2]; end return a, b; end

function rolls.draw()
    if not rolls.on() then return; end
    prune();
    local window_open = config.get('show_gui') and not config.get('minimized');
    if #rolls.active == 0 and not window_open then return; end

    local lh = imgui.GetTextLineHeight();
    local RH = math.max(30, lh * 2 + 10);
    local n = #rolls.active;
    -- the totals, wrapped to the width
    local sum, order = {}, {};
    for _, a in ipairs(rolls.active) do
        local r = a.r;
        if not a.bust then
            if sum[r.stat] == nil then order[#order + 1] = r.stat; sum[r.stat] = { v = 0, unit = r.unit }; end
            sum[r.stat].v = sum[r.stat].v + (r.v[a.num] or 0);
        end
    end
    local lines, cur = {}, '';
    for _, k in ipairs(order) do
        local part = k .. ' ' .. fmt(sum[k].v, sum[k].unit);
        if cur ~= '' and tw(cur .. '   ' .. part) > W - 20 then lines[#lines + 1] = cur; cur = part;
        else cur = (cur == '' and part) or (cur .. '   ' .. part); end
    end
    if cur ~= '' then lines[#lines + 1] = cur; end
    if #lines == 0 then lines[1] = 'Busted'; end
    local H = 10 + (n > 0 and (n * RH + #lines * (lh + 2) + 8) or (lh + 4)) + 6;

    imgui.SetNextWindowPos({ tonumber(config.get('rolls_x')) or 40, tonumber(config.get('rolls_y')) or 220 }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    if imgui.Begin('##ns_rolls', { true }, FLAGS) then
      local ok, err = pcall(function()
        local x0, y0 = imgui.GetCursorScreenPos();
        imgui.InvisibleButton('##ns_rolls_hit', { W, H });
        local hov, active = imgui.IsItemHovered(), imgui.IsItemActive();
        local mx, my = xy(imgui.GetMousePos());
        if active and drag == nil then
            drag = { sx = mx, sy = my, wx = tonumber(config.get('rolls_x')) or x0, wy = tonumber(config.get('rolls_y')) or y0 };
        end
        if drag then
            if active then
                local cfg = config.raw();
                cfg.rolls_x, cfg.rolls_y = math.floor(drag.wx + mx - drag.sx), math.floor(drag.wy + my - drag.sy);
            else
                config.set('rolls_x', config.get('rolls_x'));       -- (saves)
                drag = nil;
            end
        end

        local dl = imgui.GetWindowDrawList();
        local t = os.clock();
        dl:AddRectFilled({ x0, y0 }, { x0 + W, y0 + H }, u32({ 0.08, 0.07, 0.10, 0.88 }), 10);
        dl:AddRect({ x0, y0 }, { x0 + W, y0 + H }, u32({ PINK[1], PINK[2], PINK[3], hov and 0.6 or 0.22 }), 10, C.rall, 1);

        if n == 0 then
            dl:AddText({ x0 + 12, y0 + 8 }, u32(DIM), 'Roll Tracker: no rolls up (drag to move)');
            return;
        end

        local y = y0 + 8;
        for _, a in ipairs(rolls.active) do
            local r = a.r;
            local left = math.max(0, DURATION - (t - a.at));
            -- the die
            local D = RH - 6;
            local dx, dy = x0 + 10, y + 3;
            local kind = a.bust and 'bust' or (a.num == 11 and 'eleven') or (a.num == r.lucky and 'lucky') or (a.num == r.unlucky and 'unlucky') or '';
            local fg, edge, bg = { 1, 1, 1, 1 }, { 0.42, 0.36, 0.53, 1 }, { 0.11, 0.09, 0.15, 1 };
            if kind == 'lucky' then
                fg, edge = GOLD, GOLD;
                local p = 0.5 + 0.5 * math.sin(t * 4);
                bg = { 0.11 + 0.12 * p, 0.09 + 0.09 * p, 0.04, 1 };
            elseif kind == 'unlucky' then
                local p = 0.5 + 0.5 * math.sin(t * 7);
                fg, edge = RED, { 1, 0.30 + 0.25 * p, 0.37 + 0.2 * p, 1 };
                bg = { 0.11 + 0.20 * p, 0.05, 0.08, 1 };
            elseif kind == 'eleven' then
                fg = hsv((t * 1.6) % 1); edge = hsv((t * 1.6 + 0.5) % 1);
                bg = { fg[1] * 0.22, fg[2] * 0.22, fg[3] * 0.22, 1 };
            elseif kind == 'bust' then
                fg, edge = GREY, { 0.29, 0.26, 0.34, 1 };
            end
            dl:AddRectFilled({ dx, dy }, { dx + D, dy + D }, u32(bg), 6);
            dl:AddRect({ dx, dy }, { dx + D, dy + D }, u32(edge), 6, C.rall, 1.5);
            local s = a.bust and 'X' or tostring(a.num);
            imgui.SetWindowFontScale(1.2);
            local sw, sh = tw(s), imgui.GetTextLineHeight();
            dl:AddText({ dx + (D - sw) / 2, dy + (D - sh) / 2 }, u32(fg), s);
            imgui.SetWindowFontScale(1.0);

            -- name, lucky/unlucky, effect, time
            local cx = dx + D + 8;
            local tm = string.format('%d:%02d', math.floor(left / 60), math.floor(left % 60));
            local tmw = tw(tm);
            local tx2 = x0 + W - 10;
            local short = r.name:gsub(' Roll$', '');
            dl:AddText({ cx, y + 2 }, u32(C.text), short);
            local lu = ' ' .. r.lucky .. '/' .. r.unlucky;
            dl:AddText({ cx + tw(short), y + 2 }, u32(DIM), lu);
            local eff = a.bust and 'bust' or (r.stat .. ' ' .. fmt(r.v[a.num] or 0, r.unit));
            local ex = tx2 - tmw - 10 - tw(eff);
            dl:AddText({ math.max(cx + tw(short .. lu) + 8, ex), y + 2 }, u32(a.bust and GREY or { 0.81, 0.78, 0.88, 1 }), eff);
            dl:AddText({ tx2 - tmw, y + 2 }, u32(DIM), tm);

            -- the 1-11 strip
            local px1, px2 = cx, tx2;
            local py = y + 2 + lh + 4;
            local pw = (px2 - px1 - 2 * 10) / 11;
            for i = 1, 11 do
                local ax = px1 + (i - 1) * (pw + 2);
                local col = { 0.16, 0.13, 0.21, 1 };
                if i == r.lucky then col = { 0.79, 0.64, 0.10, 1 }; elseif i == r.unlucky then col = { 0.72, 0.15, 0.23, 1 }; end
                if not a.bust and i == a.num then
                    dl:AddRectFilled({ ax, py - 1 }, { ax + pw, py + 5 }, u32(kind == 'eleven' and fg or PINK), 1);
                else
                    dl:AddRectFilled({ ax, py }, { ax + pw, py + 4 }, u32(col), 1);
                end
            end
            -- time left, as a hairline
            local by = py + 7;
            dl:AddLine({ px1, by }, { px2, by }, u32({ 0.16, 0.13, 0.21, 1 }), 1);
            dl:AddLine({ px1, by }, { px1 + (px2 - px1) * (left / DURATION), by }, u32(DIM), 1);

            y = y + RH;
        end

        -- the total
        dl:AddLine({ x0 + 10, y + 2 }, { x0 + W - 10, y + 2 }, u32({ 0.23, 0.18, 0.29, 1 }), 1);
        for i, ln in ipairs(lines) do
            dl:AddText({ x0 + 10, y + 6 + (i - 1) * (lh + 2) }, u32(ln == 'Busted' and GREY or PINK), ln);
        end

        if hov and drag == nil then theme.tip('Roll Tracker\nGold: lucky   Red: unlucky   Rainbow: 11\nDrag to move it. Turn it off in the job\'s options (Job features).'); end
      end);
      if not ok and not rolls._err then rolls._err = true; print('[NeoSwap] roll tracker error: ' .. tostring(err)); end
    end
    imgui.End();
    imgui.PopStyleVar(2);
end

return rolls;
