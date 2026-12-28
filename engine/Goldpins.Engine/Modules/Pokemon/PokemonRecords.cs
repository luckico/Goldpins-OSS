// SPDX-License-Identifier: GPL-3.0-or-later
using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using PKHeX.Core;
using PKHeX.Drawing.PokeSprite;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Event flags and values, Hall of Fame and battle facilities (F-23).
/// Only upstream-named data is exposed: labelled flags and values (generations 1–7, Let's Go, BDSP)
/// and save blocks that upstream names (Sword/Shield, Legends Arceus, Scarlet/Violet, Legends Z-A).
/// Hall of Fame and battle records upstream does not parse live in PokemonRecords.Legacy.cs (K-28).
/// </summary>
internal sealed partial class PokemonRecords(SaveFile sav)
{
    // ---- Event flags and values ----

    /// <summary>One named flag (<see cref="Bool"/>) or value. <see cref="Id"/> is what callers send back.</summary>
    private sealed record Item(
        string Id, int Index, string Name, string Type, string Group, bool Bool,
        Func<long> Get, Action<long> Set, long Min = 0, long Max = 1,
        IReadOnlyList<NamedEventConst>? Options = null);

    private List<Item>? _items;
    private string? _itemsLang;
    private List<Item> Items
    {
        get
        {
            var lang = GameInfo.CurrentLanguage;
            if (_items is null || _itemsLang != lang)
            {
                _items = BuildItems();
                _itemsLang = lang;
            }
            return _items;
        }
    }

    public bool HasEventFlags => Items.Count > 0;

    /// <summary>Upstream label resource suffix; null when the game has no labels.</summary>
    internal static string? LabelSuffix(GameVersion v) => v switch
    {
        GameVersion.X or GameVersion.Y => "xy",
        GameVersion.OR or GameVersion.AS => "oras",
        GameVersion.SN or GameVersion.MN => "sm",
        GameVersion.US or GameVersion.UM => "usum",
#if GOLDPINS_SWITCH
        GameVersion.GP or GameVersion.GE => "gg",
#endif
        GameVersion.D or GameVersion.P => "dp",
        GameVersion.Pt => "pt",
        GameVersion.HG or GameVersion.SS => "hgss",
        GameVersion.B or GameVersion.W => "bw",
        GameVersion.B2 or GameVersion.W2 => "b2w2",
        GameVersion.R or GameVersion.S => "rs",
        GameVersion.E => "e",
        GameVersion.FR or GameVersion.LG => "frlg",
        GameVersion.C => "c",
        GameVersion.GD or GameVersion.SI => "gs",
        _ => null,
    };

    private List<Item> BuildItems()
    {
        var list = new List<Item>();
        try
        {
            switch (sav)
            {
#if GOLDPINS_SWITCH
                case SAV8BS bs:
                    AddBdsp(list, bs.FlagWork);
                    break;
                case SAV7b gg:
                    AddLetsGo(list, gg.EventWork);
                    break;
                case ISCBlockArray blocks:
                    AddBlocks(list, blocks);
                    break;
#endif
                default:
                    AddClassic(list);
                    break;
            }
        }
        catch (Exception)
        {
            // Missing or malformed label resources: show nothing rather than fail the session.
            list.Clear();
        }
        return list;
    }

    private void AddClassic(List<Item> list)
    {
        var suffix = LabelSuffix(sav.Version);
        if (suffix is null)
            return;
        IEventFlagArray? flags = sav switch
        {
            IEventFlagProvider37 p => p.EventWork,
            IEventFlagArray a => a,
            _ => null,
        };
        if (flags is null)
            return;
        switch (flags)
        {
            case IEventWorkArray<ushort> w16:
                AddLabelled(list, suffix, flags.EventFlagCount, flags.GetEventFlag, flags.SetEventFlag,
                    w16.EventWorkCount, i => w16.GetWork(i), (i, v) => w16.SetWork(i, (ushort)v), 0, ushort.MaxValue);
                break;
            case IEventWorkArray<byte> w8:
                AddLabelled(list, suffix, flags.EventFlagCount, flags.GetEventFlag, flags.SetEventFlag,
                    w8.EventWorkCount, i => w8.GetWork(i), (i, v) => w8.SetWork(i, (byte)v), 0, byte.MaxValue);
                break;
            default:
                AddLabelled(list, suffix, flags.EventFlagCount, flags.GetEventFlag, flags.SetEventFlag,
                    0, _ => 0, (_, _) => { }, 0, 0);
                break;
        }
    }

    private static void AddLabelled(List<Item> list, string suffix,
        int flagCount, Func<int, bool> getFlag, Action<int, bool> setFlag,
        int workCount, Func<int, long> getWork, Action<int, long> setWork, long min, long max)
    {
        var labels = new EventLabelCollection(suffix, flagCount, workCount);
        AddFlags(list, labels.Flag, "f", "flag", flagCount, getFlag, setFlag);
        AddWork(list, labels.Work, "w", workCount, getWork, setWork, min, max);
    }

#if GOLDPINS_SWITCH
    /// <summary>Let's Go labels use typed, relative indices; upstream's split editor resolves them.</summary>
    private static void AddLetsGo(List<Item> list, EventWork7b ew)
    {
        var lang = GameInfo.CurrentLanguage;
        var editor = new SplitEventEditor<int>(ew,
            GameLanguage.GetStrings("gg", lang, "const"), GameLanguage.GetStrings("gg", lang, "flags"));
        foreach (var v in editor.Flag.SelectMany(g => g.Vars))
        {
            var raw = v.RawIndex;
            if ((uint)raw >= (uint)ew.CountFlag)
                continue;
            list.Add(new Item($"f:{raw}", raw, v.Name, "misc", "flag", true,
                () => ew.GetFlag(raw) ? 1 : 0, x => ew.SetFlag(raw, x != 0)));
        }
        foreach (var v in editor.Work.SelectMany(g => g.Vars))
        {
            var raw = v.RawIndex;
            if ((uint)raw >= (uint)ew.CountWork || v is not EventWork<int> w)
                continue;
            var options = w.Options.Where(o => !o.Custom).Select(o => new NamedEventConst(o.Text, (ushort)o.Value)).ToList();
            list.Add(new Item($"w:{raw}", raw, v.Name, "misc", "work", false,
                () => ew.GetWork(raw), x => ew.SetWork(raw, (int)x), int.MinValue, int.MaxValue,
                options.Count > 0 ? options : null));
        }
    }

    private void AddBdsp(List<Item> list, FlagWork8b fw)
    {
        var labels = new EventLabelCollectionSystem("bdsp", fw.CountFlag, fw.CountSystem, fw.CountWork);
        AddFlags(list, labels.Flag, "f", "flag", fw.CountFlag, fw.GetFlag, fw.SetFlag);
        AddFlags(list, labels.System, "s", "system", fw.CountSystem, fw.GetSystemFlag, fw.SetSystemFlag);
        AddWork(list, labels.Work, "w", fw.CountWork, i => fw.GetWork(i), (i, v) => fw.SetWork(i, (int)v), int.MinValue, int.MaxValue);
    }

#endif
    private static void AddFlags(List<Item> list, IReadOnlyList<NamedEventValue> labels, string prefix, string group,
        int count, Func<int, bool> get, Action<int, bool> set)
    {
        foreach (var l in labels)
        {
            if ((uint)l.Index >= (uint)count)
                continue;
            var index = l.Index;
            list.Add(new Item($"{prefix}:{index}", index, l.Name, TypeKey(l.Type), group, true,
                () => get(index) ? 1 : 0, v => set(index, v != 0)));
        }
    }

    private static void AddWork(List<Item> list, IReadOnlyList<NamedEventWork> labels, string prefix,
        int count, Func<int, long> get, Action<int, long> set, long min, long max)
    {
        foreach (var l in labels)
        {
            if ((uint)l.Index >= (uint)count)
                continue;
            var index = l.Index;
            var options = l.PredefinedValues.Where(o => !o.IsCustom).ToList();
            list.Add(new Item($"{prefix}:{index}", index, l.Name, TypeKey(l.Type), "work", false,
                () => get(index), v => set(index, v), min, max, options.Count > 0 ? options : null));
        }
    }

#if GOLDPINS_SWITCH
    private void AddBlocks(List<Item> list, ISCBlockArray blocks)
    {
        var names = sav switch
        {
            SAV8SWSH => BlockNames.SWSH,
            SAV8LA => BlockNames.LA,
            SAV9SV => BlockNames.SV,
            SAV9ZA => BlockNames.ZA,
            _ => [],
        };
        if (names.Length == 0)
            return;
        var byKey = new Dictionary<uint, SCBlock>();
        foreach (var b in blocks.AllBlocks)
            byKey.TryAdd(b.Key, b);
        int index = 0;
        foreach (var (key, raw) in names)
        {
            if (!byKey.TryGetValue(key, out var block))
                continue;
            var name = Humanize(raw);
            var id = $"b:{key:X8}";
            switch (block.Type)
            {
                case SCTypeCode.Bool1 or SCTypeCode.Bool2:
                    list.Add(new Item(id, index++, name, "misc", "block", true,
                        () => block.Type == SCTypeCode.Bool2 ? 1 : 0,
                        v => block.ChangeBooleanType(v != 0 ? SCTypeCode.Bool2 : SCTypeCode.Bool1)));
                    break;
                case SCTypeCode.Byte or SCTypeCode.SByte or SCTypeCode.UInt16 or SCTypeCode.Int16
                    or SCTypeCode.UInt32 or SCTypeCode.Int32 or SCTypeCode.Int64 or SCTypeCode.UInt64:
                {
                    var (min, max) = Range(block.Type);
                    var type = block.Type;
                    list.Add(new Item(id, index++, name, "misc", "block", false,
                        () => Convert.ToInt64(block.GetValue(), CultureInfo.InvariantCulture),
                        v => block.SetValue(Box(type, v)), min, max));
                    break;
                }
            }
        }
    }

    private static (long Min, long Max) Range(SCTypeCode t) => t switch
    {
        SCTypeCode.Byte => (byte.MinValue, byte.MaxValue),
        SCTypeCode.SByte => (sbyte.MinValue, sbyte.MaxValue),
        SCTypeCode.UInt16 => (ushort.MinValue, ushort.MaxValue),
        SCTypeCode.Int16 => (short.MinValue, short.MaxValue),
        SCTypeCode.UInt32 => (uint.MinValue, uint.MaxValue),
        SCTypeCode.Int32 => (int.MinValue, int.MaxValue),
        // 64-bit values beyond this range are left as they are (callers cannot represent them safely).
        _ => (t == SCTypeCode.UInt64 ? 0 : -(1L << 53), 1L << 53),
    };

    private static object Box(SCTypeCode t, long v) => t switch
    {
        SCTypeCode.Byte => (byte)v,
        SCTypeCode.SByte => (sbyte)v,
        SCTypeCode.UInt16 => (ushort)v,
        SCTypeCode.Int16 => (short)v,
        SCTypeCode.UInt32 => (uint)v,
        SCTypeCode.Int32 => (int)v,
        SCTypeCode.UInt64 => (ulong)v,
        _ => v,
    };

    /// <summary>Upstream constant name to words: <c>KBattleTowerSinglesVictory</c> → "Battle Tower Singles Victory".</summary>
    internal static string Humanize(string name)
    {
        var s = name.Length > 1 && name[0] == 'K' && char.IsUpper(name[1]) ? name[1..] : name;
        // Script-style names (FEVT_1ST_BATTLE) keep their words; only underscores become spaces.
        if (!s.Any(char.IsLower))
            return s.Replace('_', ' ').Trim();
        var sb = new StringBuilder(s.Length + 8);
        for (int i = 0; i < s.Length; i++)
        {
            var c = s[i];
            if (c == '_')
            {
                sb.Append(' ');
                continue;
            }
            if (i > 0 && sb.Length > 0 && sb[^1] != ' ')
            {
                var prev = s[i - 1];
                bool boundary = (char.IsUpper(c) && (char.IsLower(prev) || (i + 1 < s.Length && char.IsLower(s[i + 1]) && char.IsUpper(prev))))
                    || (char.IsDigit(c) && !char.IsDigit(prev))
                    || (char.IsLetter(c) && char.IsDigit(prev));
                if (boundary)
                    sb.Append(' ');
            }
            sb.Append(c);
        }
        return sb.ToString();
    }

#endif
    public JsonObject GetEventFlags()
    {
        var flags = new JsonArray();
        var values = new JsonArray();
        foreach (var it in Items)
        {
            var o = new JsonObject
            {
                ["id"] = it.Id,
                ["index"] = it.Index,
                ["name"] = it.Name,
                ["type"] = it.Type,
                ["group"] = it.Group,
            };
            if (it.Bool)
            {
                o["value"] = it.Get() != 0;
                flags.Add((JsonNode)o);
                continue;
            }
            o["value"] = it.Get();
            o["min"] = it.Min;
            o["max"] = it.Max;
            if (it.Options is { } opts)
                o["options"] = new JsonArray([.. opts.Select(c => (JsonNode)new JsonObject { ["name"] = c.Name, ["value"] = (int)c.Value })]);
            values.Add((JsonNode)o);
        }
        return new JsonObject { ["flags"] = flags, ["values"] = values };
    }

    public JsonObject SetEventFlags(JsonArray changes)
    {
        if (Items.Count == 0)
            throw new EngineException(ErrorCode.NotAvailable, "No event flags.");
        var byId = Items.ToDictionary(i => i.Id);
        int changed = 0;
        foreach (var c in changes)
        {
            if (c is not JsonObject o)
                throw new EngineException(ErrorCode.InvalidRequest, "Expected objects.");
            // Older callers send only a flag index.
            var id = o["id"]?.GetValue<string>() ?? $"f:{Json.Int(o, "index")}";
            // Only named entries may change; unnamed ones could break the story.
            if (!byId.TryGetValue(id, out var item))
                throw new EngineException(ErrorCode.InvalidRequest, $"Entry {id} is not editable.");
            long value = item.Bool ? (BoolOf(o["value"]) ? 1 : 0) : LongOf(o["value"]);
            if (value < item.Min || value > item.Max)
                throw new EngineException(ErrorCode.InvalidRequest, $"Value {value} out of range for {id}.");
            if (item.Get() == value)
                continue;
            item.Set(value);
            changed++;
        }
        if (changed > 0 && sav is IEventFlagProvider37 { EventWork: EventWork7 w7 })
            w7.UpdateQrConstants();
        return new JsonObject { ["changed"] = changed };
    }

    private static bool BoolOf(JsonNode? n) => n is JsonValue v && v.TryGetValue(out bool b)
        ? b : throw new EngineException(ErrorCode.InvalidRequest, "Expected a boolean value.");

    private static long LongOf(JsonNode? n)
    {
        if (n is JsonValue v)
        {
            if (v.TryGetValue(out long l)) return l;
            if (v.TryGetValue(out double d) && d == Math.Floor(d) && Math.Abs(d) <= 1L << 53) return (long)d;
        }
        throw new EngineException(ErrorCode.InvalidRequest, "Expected an integer value.");
    }

    internal static string TypeKey(NamedEventType t) => t switch
    {
        NamedEventType.HiddenItem => "hidden_item",
        NamedEventType.TrainerToggle => "trainer",
        NamedEventType.StoryProgress => "story",
        NamedEventType.FlyToggle => "fly",
        NamedEventType.Statistic => "statistic",
        NamedEventType.Achievement => "achievement",
        NamedEventType.UsefulFeature => "feature",
        NamedEventType.EventEncounter => "encounter",
        NamedEventType.GiftAvailable => "gift",
        NamedEventType.Rebattle => "rebattle",
        _ => "misc",
    };

    // ---- Hall of Fame (read-only; generations 1, 3, 6, 7 from upstream; 2, 4, 5 and Sword/Shield in Legacy) ----

#if GOLDPINS_SWITCH
    public bool HasHallOfFame => sav is SAV1 or SAV4 or SAV5 or SAV6XY or SAV6AO or SAV7 or SAV8SWSH
#else
    public bool HasHallOfFame => sav is SAV1 or SAV4 or SAV5 or SAV6XY or SAV6AO or SAV7
#endif
        || sav is SAV3 { IsFullSaveFile: true } || sav is SAV2 s2 && Gen2HallOfFameOffset(s2) is not null;

    public JsonObject GetHallOfFame()
    {
        var teams = new JsonArray();
        switch (sav)
        {
            case SAV1 s1:
            {
                var hof = s1.HallOfFame;
                var count = Math.Min((int)s1.HallOfFameCount, HallOfFameReader1.TeamCount);
                for (int t = 0; t < count; t++)
                {
                    var members = new JsonArray();
                    for (int m = 0; m < hof.GetTeamMemberCount(t); m++)
                    {
                        var e = hof.GetEntity(t, m);
                        members.Add((JsonNode)Member(e.Species, 0, e.Level, e.Nickname, false));
                    }
                    if (members.Count > 0)
                        teams.Add((JsonNode)new JsonObject { ["number"] = t + 1, ["members"] = members });
                }
                break;
            }
            case SAV3 { IsFullSaveFile: true } s3:
            {
                var entries = HallFame3Entry.GetEntries(s3);
                for (int t = 0; t < entries.Length; t++)
                {
                    var members = new JsonArray();
                    foreach (var pk in entries[t].Team)
                    {
                        if (pk.Species == 0)
                            continue;
                        members.Add((JsonNode)Member(pk.Species, pk.DisplayForm(sav.Version), pk.Level, pk.Nickname, pk.IsShiny));
                    }
                    if (members.Count > 0)
                        teams.Add((JsonNode)new JsonObject { ["number"] = t + 1, ["members"] = members });
                }
                break;
            }
            case SAV6 s6 when sav is SAV6XY or SAV6AO:
            {
                var hof = s6 is SAV6XY xy ? xy.HallOfFame : ((SAV6AO)s6).HallOfFame;
                for (int t = 0; t < HallOfFame6.Entries; t++)
                {
                    var members = new JsonArray();
                    for (int m = 0; m < HallOfFame6.PokeCount; m++)
                    {
                        var e = new HallFame6Entity(hof.GetEntity(t, m), s6.Language);
                        if (e.Species == 0)
                            continue;
                        members.Add((JsonNode)Member(e.Species, e.Form, (int)e.Level, e.Nickname, e.IsShiny));
                    }
                    if (members.Count > 0)
                        teams.Add((JsonNode)new JsonObject { ["number"] = t + 1, ["members"] = members });
                }
                break;
            }
            case SAV7 s7:
            {
                // Generation 7 keeps species only: the first champion team and the latest one.
                var fame = s7.EventWork.Fame;
                string[] kinds = ["first", "latest"];
                for (int t = 0; t < 2; t++)
                {
                    var members = new JsonArray();
                    for (int m = 0; m < 6; m++)
                    {
                        var species = fame.GetEntry(t * 6 + m);
                        if (species == 0 || species > sav.MaxSpeciesID)
                            continue;
                        members.Add((JsonNode)Member(species, 0, 0, "", false));
                    }
                    if (members.Count > 0)
                        teams.Add((JsonNode)new JsonObject { ["number"] = t + 1, ["kind"] = kinds[t], ["members"] = members });
                }
                break;
            }
            case SAV2 s2:
                AddGen2HallOfFame(s2, teams);
                break;
            case SAV4 s4:
                AddGen4HallOfFame(s4, teams);
                break;
            case SAV5 s5:
                AddGen5HallOfFame(s5, teams);
                break;
#if GOLDPINS_SWITCH
            case SAV8SWSH sw:
                AddSwShHallOfFame(sw, teams);
                break;
#endif
        }
        return new JsonObject { ["teams"] = teams };
    }

    private JsonObject Member(ushort species, byte form, int level, string nickname, bool shiny)
    {
        var names = GameInfo.Strings.Species;
        return new JsonObject
        {
            ["species"] = (int)species,
            ["species_name"] = species < names.Count ? names[species] : species.ToString(CultureInfo.InvariantCulture),
            ["level"] = level,
            ["nickname"] = nickname,
            ["is_shiny"] = shiny,
            ["sprite"] = 'b' + SpriteName.GetResourceStringSprite(species, form, 0, 0, sav.Context, shiny),
            ["sprite_fallback"] = 'b' + SpriteName.GetResourceStringSprite(species, form, 0, 0, sav.Context),
        };
    }

    // ---- Battle facilities (battle points and streak records upstream exposes) ----

    /// <summary>
    /// One editable number. <see cref="Mode"/>, <see cref="Level"/> and <see cref="Stat"/> are stable keys the app localizes.
    /// </summary>
    private sealed record Record(string Id, string? Mode, bool Super, string Stat, long Max, Func<long> Get, Action<long> Set, string? Level = null);

    private sealed record Facility(string Id, IReadOnlyList<Record> Records);

    private List<Facility>? _facilities;
    private List<Facility> Facilities => _facilities ??= BuildFacilities();

    public bool HasBattleFacilities => Facilities.Count > 0;

    private List<Facility> BuildFacilities()
    {
        var list = new List<Facility>();
        static Record Bp(string facility, long max, Func<long> get, Action<long> set) => new($"{facility}.bp", null, false, "bp", max, get, set);
        switch (sav)
        {
            case SAV3E s3:
            {
                list.Add(new Facility("frontier", [Bp("frontier", 9999, () => s3.SmallBlock.BP, v => s3.SmallBlock.BP = (ushort)v)]));
                AddGen3Frontier(s3, list);
                break;
            }
            case SAV4 s4:
            {
                // Diamond and Pearl have only the Battle Tower; Platinum and HG/SS the Battle Frontier.
                var id = s4 is SAV4DP ? "tower" : "frontier";
                var bp = Bp(id, ushort.MaxValue, () => s4.BP, v => s4.BP = (int)v);
                AddGen4Frontier(s4, list, bp);
                break;
            }
            case SAV5 s5:
            {
                var bs = s5.BattleSubway;
                var r = new List<Record> { Bp("subway", ushort.MaxValue, () => bs.BP, v => bs.BP = (int)v) };
                void Add(string mode, bool super, Func<int> cur, Action<int> setCur, Func<int> best, Action<int> setBest)
                {
                    var key = $"subway.{mode}{(super ? ".super" : "")}";
                    r.Add(new Record($"{key}.current", mode, super, "current", ushort.MaxValue, () => cur(), v => setCur((int)v)));
                    r.Add(new Record($"{key}.best", mode, super, "best", ushort.MaxValue, () => best(), v => setBest((int)v)));
                }
                Add("single", false, () => bs.SinglePast, v => bs.SinglePast = v, () => bs.SingleRecord, v => bs.SingleRecord = v);
                Add("double", false, () => bs.DoublePast, v => bs.DoublePast = v, () => bs.DoubleRecord, v => bs.DoubleRecord = v);
                Add("multi_npc", false, () => bs.MultiNPCPast, v => bs.MultiNPCPast = v, () => bs.MultiNPCRecord, v => bs.MultiNPCRecord = v);
                Add("multi_friends", false, () => bs.MultiFriendsPast, v => bs.MultiFriendsPast = v, () => bs.MultiFriendsRecord, v => bs.MultiFriendsRecord = v);
                Add("single", true, () => bs.SuperSinglePast, v => bs.SuperSinglePast = v, () => bs.SuperSingleRecord, v => bs.SuperSingleRecord = v);
                Add("double", true, () => bs.SuperDoublePast, v => bs.SuperDoublePast = v, () => bs.SuperDoubleRecord, v => bs.SuperDoubleRecord = v);
                Add("multi_npc", true, () => bs.SuperMultiNPCPast, v => bs.SuperMultiNPCPast = v, () => bs.SuperMultiNPCRecord, v => bs.SuperMultiNPCRecord = v);
                Add("multi_friends", true, () => bs.SuperMultiFriendsPast, v => bs.SuperMultiFriendsPast = v, () => bs.SuperMultiFriendsRecord, v => bs.SuperMultiFriendsRecord = v);
                list.Add(new Facility("subway", r));
                break;
            }
            case SAV6 s6 when sav is SAV6XY or SAV6AO:
            {
                var maison = s6 is SAV6XY xy ? xy.Maison : ((SAV6AO)s6).Maison;
                var r = new List<Record> { Bp("maison", ushort.MaxValue, () => s6.BP, v => s6.BP = (int)v) };
                string[] modes = ["single", "double", "triple", "rotation", "multi"];
                for (int m = 0; m < modes.Length; m++)
                {
                    foreach (var super in new[] { false, true })
                    {
                        foreach (var best in new[] { false, true })
                        {
                            // Upstream index: style << 2 | (best ? 2 : 0) | (super ? 1 : 0).
                            int index = (m << 2) | (best ? 2 : 0) | (super ? 1 : 0);
                            var stat = best ? "best" : "current";
                            r.Add(new Record($"maison.{modes[m]}{(super ? ".super" : "")}.{stat}", modes[m], super, stat, ushort.MaxValue,
                                () => maison.GetMaisonStat(index), v => maison.SetMaisonStat(index, (ushort)v)));
                        }
                    }
                }
                list.Add(new Facility("maison", r));
                break;
            }
            case SAV7 s7:
            {
                var tree = s7.BattleTree;
                var r = new List<Record> { Bp("tree", 9999, () => s7.Misc.BP, v => s7.Misc.BP = (uint)v) };
                string[] modes = ["single", "double", "multi"];
                for (int m = 0; m < modes.Length; m++)
                {
                    foreach (var super in new[] { false, true })
                    {
                        foreach (var best in new[] { false, true })
                        {
                            int type = m;
                            bool sup = super, max = best;
                            var stat = best ? "best" : "current";
                            r.Add(new Record($"tree.{modes[m]}{(super ? ".super" : "")}.{stat}", modes[m], super, stat, ushort.MaxValue,
                                () => tree.GetTreeStreak(type, sup, max), v => tree.SetTreeStreak((int)v, type, sup, max)));
                        }
                    }
                }
                list.Add(new Facility("tree", r));
                break;
            }
#if GOLDPINS_SWITCH
            case SAV8SWSH sw:
                list.Add(new Facility("tower", [Bp("tower", 9999, () => sw.Misc.BP, v => sw.Misc.BP = (int)v)]));
                break;
            case SAV8BS bs:
            {
                var tower = bs.BattleTower;
                var r = new List<Record> { Bp("tower", 9999, () => tower.BP, v => tower.BP = (uint)v) };
                string[] modes = ["single", "double", "multi_npc", "multi_friends"];
                var records = tower.Records;
                for (int m = 0; m < Math.Min(modes.Length, records.Length); m++)
                {
                    var rec = records[m];
                    var key = $"tower.{modes[m]}";
                    r.Add(new Record($"{key}.rank", modes[m], false, "rank", 10, () => rec.Rank, v => rec.Rank = (uint)v));
                    r.Add(new Record($"{key}.current", modes[m], false, "current", 9999, () => rec.RenshouCount, v => rec.RenshouCount = (uint)v));
                    r.Add(new Record($"{key}.best", modes[m], false, "best", 9999, () => rec.RenshouCountOld, v => rec.RenshouCountOld = (uint)v));
                    r.Add(new Record($"{key}.wins", modes[m], false, "wins", 99999, () => rec.TotalWins, v => rec.TotalWins = (uint)v));
                }
                list.Add(new Facility("tower", r));
                break;
            }
#endif
        }
        return list;
    }

    public JsonObject GetBattleFacilities()
    {
        var facilities = new JsonArray();
        foreach (var f in Facilities)
        {
            var records = new JsonArray();
            foreach (var r in f.Records)
            {
                records.Add((JsonNode)new JsonObject
                {
                    ["id"] = r.Id,
                    ["mode"] = r.Mode,
                    ["super"] = r.Super,
                    ["stat"] = r.Stat,
                    ["level"] = r.Level,
                    ["value"] = r.Get(),
                    ["max"] = r.Max,
                });
            }
            facilities.Add((JsonNode)new JsonObject { ["id"] = f.Id, ["records"] = records });
        }
        return new JsonObject { ["facilities"] = facilities };
    }

    public JsonObject SetBattleRecords(JsonArray changes)
    {
        var byId = Facilities.SelectMany(f => f.Records).ToDictionary(r => r.Id);
        if (byId.Count == 0)
            throw new EngineException(ErrorCode.NotAvailable, "No battle facilities.");
        int changed = 0;
        foreach (var c in changes)
        {
            if (c is not JsonObject o)
                throw new EngineException(ErrorCode.InvalidRequest, "Expected objects.");
            var id = o["id"]?.GetValue<string>() ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'id'.");
            if (!byId.TryGetValue(id, out var r))
                throw new EngineException(ErrorCode.InvalidRequest, $"Unknown record {id}.");
            var value = LongOf(o["value"]);
            if (value < 0 || value > r.Max)
                throw new EngineException(ErrorCode.InvalidRequest, $"Value {value} out of range for {id}.");
            if (r.Get() == value)
                continue;
            r.Set(value);
            changed++;
        }
        return new JsonObject { ["changed"] = changed };
    }
}
