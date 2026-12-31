-- ability_groups.lua : names that stand for a whole group of abilities in a set's trigger ("Steps" = every step).
-- name: what's shown and matched (any case); also: other names for it (the game's menu names, singulars);
-- members: the abilities it covers. (Groups the game marks with a recast type - Blood Pacts, Ready, rolls, Quick
-- Draw, runes - are matched by that type too; see rules.fit.)
return {
    { name = 'Steps', also = { 'Step' }, group = 'every step',
      members = { 'Quickstep', 'Box Step', 'Stutter Step', 'Feather Step' } },
    { name = 'Flourishes', also = { 'Flourish' }, group = 'every flourish (I, II and III)',
      members = { 'Animated Flourish', 'Desperate Flourish', 'Violent Flourish', 'Reverse Flourish', 'Building Flourish',
                  'Wild Flourish', 'Climactic Flourish', 'Striking Flourish', 'Ternary Flourish' } },
    { name = 'Flourishes I', group = 'Animated, Desperate, Violent Flourish',
      members = { 'Animated Flourish', 'Desperate Flourish', 'Violent Flourish' } },
    { name = 'Flourishes II', group = 'Reverse, Building, Wild Flourish',
      members = { 'Reverse Flourish', 'Building Flourish', 'Wild Flourish' } },
    { name = 'Flourishes III', group = 'Climactic, Striking, Ternary Flourish',
      members = { 'Climactic Flourish', 'Striking Flourish', 'Ternary Flourish' } },
    { name = 'Waltzes', also = { 'Waltz' }, group = 'every waltz',
      members = { 'Curing Waltz', 'Curing Waltz II', 'Curing Waltz III', 'Curing Waltz IV', 'Curing Waltz V',
                  'Divine Waltz', 'Divine Waltz II', 'Healing Waltz' } },
    { name = 'Curing Waltzes', group = 'Curing Waltz I to V',
      members = { 'Curing Waltz', 'Curing Waltz II', 'Curing Waltz III', 'Curing Waltz IV', 'Curing Waltz V' } },
    { name = 'Sambas', also = { 'Samba' }, group = 'every samba',
      members = { 'Drain Samba', 'Drain Samba II', 'Drain Samba III', 'Aspir Samba', 'Aspir Samba II', 'Haste Samba' } },
    { name = 'Jigs', also = { 'Jig' }, group = 'every jig',
      members = { 'Spectral Jig', 'Chocobo Jig', 'Chocobo Jig II' } },
    { name = 'Maneuvers', also = { 'Maneuver' }, group = 'every maneuver',
      members = { 'Fire Maneuver', 'Ice Maneuver', 'Wind Maneuver', 'Earth Maneuver', 'Thunder Maneuver',
                  'Water Maneuver', 'Light Maneuver', 'Dark Maneuver' } },
    { name = 'Jumps', also = { 'Jump' }, group = 'Jump, High Jump, Super Jump, Spirit Jump, Soul Jump',
      members = { 'Jump', 'High Jump', 'Super Jump', 'Spirit Jump', 'Soul Jump' } },
};
