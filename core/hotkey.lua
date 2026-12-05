-- hotkey.lua : a keyboard hotkey of NeoSwap's own (the mode cycle). Kept in the settings as
-- mode_key = { vk = <virtual key code>, ctrl = bool, alt = bool, shift = bool }. Pressing it runs on_press; while
-- the settings window listens for a new one, the next key pressed (with any Ctrl / Alt / Shift held) becomes it.
-- Not while typing: the game's chat line open, or a text box in an ImGui window.
local ffi    = require('ffi');
local imgui  = require('imgui');
local config = require('configs.config');

pcall(ffi.cdef, 'short GetKeyState(int nVirtKey);');

local hotkey = { listen = false, on_press = nil };

local function held(vk)
    local ok, v = pcall(function() return ffi.C.GetKeyState(vk); end);
    return ok and bit.band(v, 0x8000) ~= 0;
end

local NAMES = {
    [0x08] = 'Backspace', [0x09] = 'Tab', [0x0D] = 'Enter', [0x13] = 'Pause', [0x14] = 'Caps Lock', [0x1B] = 'Esc',
    [0x20] = 'Space', [0x21] = 'Page Up', [0x22] = 'Page Down', [0x23] = 'End', [0x24] = 'Home',
    [0x25] = 'Left', [0x26] = 'Up', [0x27] = 'Right', [0x28] = 'Down', [0x2D] = 'Insert', [0x2E] = 'Delete',
    [0x6A] = 'Num *', [0x6B] = 'Num +', [0x6D] = 'Num -', [0x6E] = 'Num .', [0x6F] = 'Num /',
    [0x90] = 'Num Lock', [0x91] = 'Scroll Lock',
    [0xBA] = ';', [0xBB] = '=', [0xBC] = ',', [0xBD] = '-', [0xBE] = '.', [0xBF] = '/', [0xC0] = '`',
    [0xDB] = '[', [0xDC] = '\\', [0xDD] = ']', [0xDE] = '\'',
};
for i = 0, 9 do NAMES[0x30 + i] = tostring(i); NAMES[0x60 + i] = 'Num ' .. i; end
for i = 0, 25 do NAMES[0x41 + i] = string.char(65 + i); end
for i = 1, 24 do NAMES[0x6F + i] = 'F' .. i; end
local MODIFIER = { [0x10] = true, [0x11] = true, [0x12] = true, [0xA0] = true, [0xA1] = true, [0xA2] = true,
    [0xA3] = true, [0xA4] = true, [0xA5] = true, [0x5B] = true, [0x5C] = true };

function hotkey.text(k)
    k = k or config.get('mode_key');
    if type(k) ~= 'table' or not k.vk then return nil; end
    local t = {};
    if k.ctrl then t[#t + 1] = 'Ctrl'; end
    if k.alt then t[#t + 1] = 'Alt'; end
    if k.shift then t[#t + 1] = 'Shift'; end
    t[#t + 1] = NAMES[k.vk] or string.format('Key %d', k.vk);
    return table.concat(t, ' + ');
end

local function typing()
    local open = false;
    pcall(function() open = (tonumber(AshitaCore:GetChatManager():IsInputOpen()) or 0) ~= 0; end);
    if open then return true; end
    local ok, v = pcall(function() return imgui.GetIO().WantTextInput; end);
    return ok and v == true;
end

-- The 'key' event: e.wparam the key, e.lparam bit 31 up / down, bit 30 already down (a repeat)
function hotkey.on_key(e)
    local vk = tonumber(e.wparam) or 0;
    local lp = tonumber(e.lparam) or 0;
    local up = bit.band(lp, 0x80000000) ~= 0;
    local rep = bit.band(lp, 0x40000000) ~= 0;
    if up or rep or MODIFIER[vk] then return; end
    if hotkey.listen then
        if vk == 0x1B then hotkey.listen = false; e.blocked = true; return; end       -- (Esc: cancel)
        config.set('mode_key', { vk = vk, ctrl = held(0x11), alt = held(0x12), shift = held(0x10) });
        hotkey.listen = false;
        e.blocked = true;
        return;
    end
    local k = config.get('mode_key');
    if type(k) ~= 'table' or k.vk ~= vk then return; end
    if (k.ctrl == true) ~= held(0x11) or (k.alt == true) ~= held(0x12) or (k.shift == true) ~= held(0x10) then return; end
    if typing() then return; end
    e.blocked = true;
    if hotkey.on_press then pcall(hotkey.on_press); end
end

return hotkey;
