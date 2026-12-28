// SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics.CodeAnalysis;
using System.Text.Json.Nodes;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Every field of one creature beyond the simple editor (F-11 advanced mode): origin, moves detail, training values,
/// contest stats, memories, ribbons, records, and finally all remaining upstream properties. Section titles and
/// field labels are ids the app localizes; upstream names (ribbons, memories, moves) come as text.
/// </summary>
internal static class PokemonFields
{
    private static readonly string[] Stats = ["HP", "ATK", "DEF", "SPA", "SPD", "SPE"];

    public static Form Build(SaveFile sav, PKM pk, Action commit)
    {
        var form = new Form { Commit = commit };
        var strings = GameInfo.Strings;

        // ---- Origin ----
        var origin = form.Add("origin");
        if (pk.Format >= 3)
        {
            var langs = GameInfo.LanguageDataSource(pk.Format, pk.Context).Select(c => (c.Value, c.Text));
            origin.Fields.Add(Fields.Options("Language", () => pk.Language, v => pk.Language = v, langs));
            origin.Fields.Add(Fields.Options("Version", () => (int)pk.Version, v => pk.Version = (GameVersion)v,
                WithCurrent([(0, "—"), .. GameInfo.Sources.VersionDataSource.Where(c => SupportedGames.Contains((GameVersion)c.Value)).Select(c => (c.Value, c.Text))], (int)pk.Version)));
        }
        if (pk.Format >= 2)
        {
            origin.Fields.Add(Fields.Options("OriginalTrainerGender", () => pk.OriginalTrainerGender,
                v => pk.OriginalTrainerGender = (byte)v, [(0, "♂"), (1, "♀")]));
            var version = pk.Version == 0 ? sav.Version : pk.Version;
            origin.Fields.Add(Fields.Options("MetLocation", () => pk.MetLocation, v => pk.MetLocation = (ushort)v,
                Locations(version, pk.Context, false, pk.MetLocation)));
        }
        if (pk.Format >= 4)
        {
            origin.Fields.Add(Fields.Date("MetDate", () => pk.MetDate, v => pk.MetDate = v));
            var version = pk.Version == 0 ? sav.Version : pk.Version;
            origin.Fields.Add(Fields.Options("EggLocation", () => pk.EggLocation, v => pk.EggLocation = (ushort)v,
                Locations(version, pk.Context, true, pk.EggLocation)));
            origin.Fields.Add(Fields.Date("EggMetDate", () => pk.EggMetDate, v => pk.EggMetDate = v));
        }
        if (pk.Format >= 3)
            origin.Fields.Add(Fields.Bool("FatefulEncounter", () => pk.FatefulEncounter, v => pk.FatefulEncounter = v));
        origin.Fields.Add(Fields.Bool("IsEgg", () => pk.IsEgg, v => pk.IsEgg = v));
        origin.Fields.Add(Fields.Bool("IsNicknamed", () => pk.IsNicknamed, v => pk.IsNicknamed = v));
#if GOLDPINS_SWITCH
        if (pk is IBattleVersion bv)
            origin.Fields.Add(Fields.Options("BattleVersion", () => (int)bv.BattleVersion, v => bv.BattleVersion = (GameVersion)v,
                GameInfo.Sources.VersionDataSource.Select(c => (c.Value, c.Text)).Prepend((0, "—"))));
        if (pk is IObedienceLevel ob)
            origin.Fields.Add(Fields.Int("ObedienceLevel", () => ob.ObedienceLevel, v => ob.ObedienceLevel = (byte)v, 0, 100));
#endif

        // ---- Moves detail ----
        var moves = form.Add("moves_detail");
        for (var i = 0; i < 4; i++)
        {
            var n = i + 1;
            var idx = i;
            // Empty slots too: the app shows a row once a move is picked for the slot.
            var moveName = MoveName(strings, pk.GetMove(i));
            // Current PP follows the PP Ups (refilled to the new maximum), as in the game.
            // Read-only; options give the full PP for each PP Ups count so the app can preview a change.
            var move = pk.GetMove(i);
            moves.Fields.Add(new Field
            {
                Key = $"Move{n}_PP", Label = "MovePP", Text = moveName, Kind = "int", Min = 0, Max = 99,
                Get = () => PP(pk, idx),
                Options = [.. Enumerable.Range(0, 4).Select(u => (JsonNode)new JsonArray(u, pk.GetMovePP(move, u).ToString(System.Globalization.CultureInfo.InvariantCulture)))],
            });
            moves.Fields.Add(Fields.Int($"Move{n}_PPUps", () => PPUps(pk, idx), v => { SetPPUps(pk, idx, (int)v); pk.HealPPIndex(idx); }, 0, 3, "MovePPUps", moveName));
        }
        if (pk.Format >= 6)
        {
            var relearn = form.Add("relearn_moves");
            relearn.Fields.Add(Fields.Choice("RelearnMove1", () => pk.RelearnMove1, v => pk.RelearnMove1 = (ushort)v, "moves", "MoveSlot", "1"));
            relearn.Fields.Add(Fields.Choice("RelearnMove2", () => pk.RelearnMove2, v => pk.RelearnMove2 = (ushort)v, "moves", "MoveSlot", "2"));
            relearn.Fields.Add(Fields.Choice("RelearnMove3", () => pk.RelearnMove3, v => pk.RelearnMove3 = (ushort)v, "moves", "MoveSlot", "3"));
            relearn.Fields.Add(Fields.Choice("RelearnMove4", () => pk.RelearnMove4, v => pk.RelearnMove4 = (ushort)v, "moves", "MoveSlot", "4"));
        }

        // ---- Condition ----
        var cond = form.Add("condition");
        if (pk.Format >= 2)
        {
            cond.Fields.Add(Fields.Int("PokerusStrain", () => pk.PokerusStrain, v => pk.PokerusStrain = (int)v, 0, 15));
            cond.Fields.Add(Fields.Int("PokerusDays", () => pk.PokerusDays, v => pk.PokerusDays = (int)v, 0, 15));
        }
#if GOLDPINS_SWITCH
        if (pk.Format >= 8)
            cond.Fields.Add(Fields.Choice("StatNature", () => (int)pk.StatAlignment, v => pk.StatAlignment = (Nature)v, "natures"));
#endif
        AddMarkings(cond, pk);

        // ---- Training values ----
        var train = form.Add("training");
        if (pk is IHyperTrain ht)
        {
            train.Fields.Add(Fields.Bool("HT_HP", () => ht.HT_HP, v => ht.HT_HP = v));
            train.Fields.Add(Fields.Bool("HT_ATK", () => ht.HT_ATK, v => ht.HT_ATK = v));
            train.Fields.Add(Fields.Bool("HT_DEF", () => ht.HT_DEF, v => ht.HT_DEF = v));
            train.Fields.Add(Fields.Bool("HT_SPA", () => ht.HT_SPA, v => ht.HT_SPA = v));
            train.Fields.Add(Fields.Bool("HT_SPD", () => ht.HT_SPD, v => ht.HT_SPD = v));
            train.Fields.Add(Fields.Bool("HT_SPE", () => ht.HT_SPE, v => ht.HT_SPE = v));
        }
#if GOLDPINS_SWITCH
        if (pk is IAwakened av)
        {
            train.Fields.Add(Fields.Int("AV_HP", () => av.AV_HP, v => av.AV_HP = (byte)v, 0, 200));
            train.Fields.Add(Fields.Int("AV_ATK", () => av.AV_ATK, v => av.AV_ATK = (byte)v, 0, 200));
            train.Fields.Add(Fields.Int("AV_DEF", () => av.AV_DEF, v => av.AV_DEF = (byte)v, 0, 200));
            train.Fields.Add(Fields.Int("AV_SPA", () => av.AV_SPA, v => av.AV_SPA = (byte)v, 0, 200));
            train.Fields.Add(Fields.Int("AV_SPD", () => av.AV_SPD, v => av.AV_SPD = (byte)v, 0, 200));
            train.Fields.Add(Fields.Int("AV_SPE", () => av.AV_SPE, v => av.AV_SPE = (byte)v, 0, 200));
        }
        if (pk is IGanbaru gv)
        {
            train.Fields.Add(Fields.Int("GV_HP", () => gv.GV_HP, v => gv.GV_HP = (byte)v, 0, 10));
            train.Fields.Add(Fields.Int("GV_ATK", () => gv.GV_ATK, v => gv.GV_ATK = (byte)v, 0, 10));
            train.Fields.Add(Fields.Int("GV_DEF", () => gv.GV_DEF, v => gv.GV_DEF = (byte)v, 0, 10));
            train.Fields.Add(Fields.Int("GV_SPA", () => gv.GV_SPA, v => gv.GV_SPA = (byte)v, 0, 10));
            train.Fields.Add(Fields.Int("GV_SPD", () => gv.GV_SPD, v => gv.GV_SPD = (byte)v, 0, 10));
            train.Fields.Add(Fields.Int("GV_SPE", () => gv.GV_SPE, v => gv.GV_SPE = (byte)v, 0, 10));
        }
        if (pk is IDynamaxLevel dl)
            train.Fields.Add(Fields.Int("DynamaxLevel", () => dl.DynamaxLevel, v => dl.DynamaxLevel = (byte)v, 0, 10));
        if (pk is IGigantamax gm)
            train.Fields.Add(Fields.Bool("CanGigantamax", () => gm.CanGigantamax, v => gm.CanGigantamax = v));
        if (pk is IAlpha al)
            train.Fields.Add(Fields.Bool("IsAlpha", () => al.IsAlpha, v => al.IsAlpha = v));
        if (pk is INoble nb)
            train.Fields.Add(Fields.Bool("IsNoble", () => nb.IsNoble, v => nb.IsNoble = v));
        if (pk is ITeraType tt)
        {
            train.Fields.Add(Fields.Choice("TeraTypeOriginal", () => (int)tt.TeraTypeOriginal, v => tt.TeraTypeOriginal = (MoveType)v, "types"));
            train.Fields.Add(Fields.Options("TeraTypeOverride", () => (int)tt.TeraTypeOverride, v => tt.TeraTypeOverride = (MoveType)v,
                TypeOptions(strings).Prepend((TeraTypeUtil.OverrideNone, "—")).Append((TeraTypeUtil.Stellar, strings.Types.Count > TeraTypeUtil.Stellar ? strings.Types[TeraTypeUtil.Stellar] : "Stellar"))));
        }
        if (pk is IScaledSize sz)
        {
            train.Fields.Add(Fields.Int("HeightScalar", () => sz.HeightScalar, v => sz.HeightScalar = (byte)v, 0, 255));
            train.Fields.Add(Fields.Int("WeightScalar", () => sz.WeightScalar, v => sz.WeightScalar = (byte)v, 0, 255));
        }
        if (pk is IScaledSize3 s3)
            train.Fields.Add(Fields.Int("Scale", () => s3.Scale, v => s3.Scale = (byte)v, 0, 255));
#endif
        if (pk is IFormArgument fa)
        {
            train.Fields.Add(Fields.Int("FormArgument", () => fa.FormArgument, v => fa.FormArgument = (uint)v, 0, uint.MaxValue));
        }
#if GOLDPINS_SWITCH
        if (pk is ISociability so)
            train.Fields.Add(Fields.Int("Sociability", () => so.Sociability, v => so.Sociability = (uint)v, 0, uint.MaxValue));
#endif

        // ---- Contest ----
        if (pk is IContestStats cs)
        {
            var contest = form.Add("contest");
            contest.Fields.Add(Fields.Int("ContestCool", () => cs.ContestCool, v => cs.ContestCool = (byte)v, 0, 255));
            contest.Fields.Add(Fields.Int("ContestBeauty", () => cs.ContestBeauty, v => cs.ContestBeauty = (byte)v, 0, 255));
            contest.Fields.Add(Fields.Int("ContestCute", () => cs.ContestCute, v => cs.ContestCute = (byte)v, 0, 255));
            contest.Fields.Add(Fields.Int("ContestSmart", () => cs.ContestSmart, v => cs.ContestSmart = (byte)v, 0, 255));
            contest.Fields.Add(Fields.Int("ContestTough", () => cs.ContestTough, v => cs.ContestTough = (byte)v, 0, 255));
            contest.Fields.Add(Fields.Int("ContestSheen", () => cs.ContestSheen, v => cs.ContestSheen = (byte)v, 0, 255));
        }

        // ---- Handler, memories, affection ----
        if (pk.Format >= 6)
            AddMemories(form, pk);

        // ---- Super training ----
        if (pk is ISuperTrain st)
        {
            var sec = form.Add("super_training");
            sec.Fields.Add(Fields.Int("SuperTrainBitFlags", () => st.SuperTrainBitFlags, v => st.SuperTrainBitFlags = (uint)v, 0, uint.MaxValue));
            sec.Fields.Add(Fields.Bool("SecretSuperTrainingUnlocked", () => st.SecretSuperTrainingUnlocked, v => st.SecretSuperTrainingUnlocked = v));
            sec.Fields.Add(Fields.Bool("SuperTrainSupremelyTrained", () => st.SuperTrainSupremelyTrained, v => st.SuperTrainSupremelyTrained = v));
        }

        AddRibbons(form, pk, strings);
#if GOLDPINS_SWITCH
        AddRecords(form, pk, strings);
#endif
        AddAll(form, pk);
        return form;
    }

    private static IEnumerable<(int, string)> Locations(GameVersion version, EntityContext context, bool egg, int current)
    {
        IReadOnlyList<ComboItem> list;
        try { list = GameInfo.GetLocationList(version, context, egg); }
        catch (Exception) { list = []; }
        var items = list.Select(c => (c.Value, c.Text)).ToList();
        if (!items.Any(i => i.Value == current))
            items.Insert(0, (current, current.ToString()));
        return items;
    }

    private static IEnumerable<(int, string)> TypeOptions(GameStrings strings)
    {
        for (var i = 0; i <= (int)MoveType.Fairy && i < strings.Types.Count; i++)
            yield return (i, strings.Types[i]);
    }

    private static string MoveName(GameStrings s, ushort move) => move == 0 ? "—" : (uint)move < (uint)s.Move.Count ? s.Move[move] : move.ToString();

    private static int PP(PKM pk, int i) => i switch { 0 => pk.Move1_PP, 1 => pk.Move2_PP, 2 => pk.Move3_PP, _ => pk.Move4_PP };
    private static int PPUps(PKM pk, int i) => i switch { 0 => pk.Move1_PPUps, 1 => pk.Move2_PPUps, 2 => pk.Move3_PPUps, _ => pk.Move4_PPUps };

    private static void SetPPUps(PKM pk, int i, int v)
    {
        switch (i) { case 0: pk.Move1_PPUps = v; break; case 1: pk.Move2_PPUps = v; break; case 2: pk.Move3_PPUps = v; break; default: pk.Move4_PPUps = v; break; }
    }

    private static void AddMarkings(Section sec, PKM pk)
    {
        switch (pk)
        {
            case IAppliedMarkings<bool> mb:
                for (var i = 0; i < mb.MarkingCount; i++)
                {
                    var idx = i;
                    sec.Fields.Add(Fields.Bool($"Marking{i}", () => mb.GetMarking(idx), v => mb.SetMarking(idx, v), "Marking", Shape(i)));
                }
                break;
            case IAppliedMarkings<MarkingColor> mc:
                for (var i = 0; i < mc.MarkingCount; i++)
                {
                    var idx = i;
                    sec.Fields.Add(Fields.Options($"Marking{i}", () => (int)mc.GetMarking(idx), v => mc.SetMarking(idx, (MarkingColor)v),
                        [(0, "—"), (1, "●"), (2, "●")], "MarkingColor", Shape(i)));
                }
                break;
        }
        static string Shape(int i) => i switch { 0 => "●", 1 => "▲", 2 => "■", 3 => "♥", 4 => "★", 5 => "◆", _ => $"#{i + 1}" };
    }

    private static void AddMemories(Form form, PKM pk)
    {
        var mem = form.Add("memories");
        var ms = new MemoryStrings(GameInfo.Strings);
        var memGen = pk.Format >= 8 ? 8 : 6;
        var memories = ms.Memory.Select(c => (c.Value, c.Text)).ToList();
        var feelings = Indexed(ms.GetMemoryFeelings(memGen));
        var intensity = Indexed(ms.GetMemoryQualities());
        mem.Fields.Add(Fields.Options("HandlingTrainerGender", () => pk.HandlingTrainerGender, v => pk.HandlingTrainerGender = (byte)v, [(0, "♂"), (1, "♀")]));
        mem.Fields.Add(Fields.Int("HandlingTrainerFriendship", () => pk.HandlingTrainerFriendship, v => pk.HandlingTrainerFriendship = (byte)v, 0, 255));
        mem.Fields.Add(Fields.Int("OriginalTrainerFriendship", () => pk.OriginalTrainerFriendship, v => pk.OriginalTrainerFriendship = (byte)v, 0, 255));
#if GOLDPINS_SWITCH
        if (pk is IHandlerLanguage hl)
            mem.Fields.Add(Fields.Options("HandlingTrainerLanguage", () => hl.HandlingTrainerLanguage, v => hl.HandlingTrainerLanguage = (byte)v,
                GameInfo.LanguageDataSource(pk.Format, pk.Context).Select(c => (c.Value, c.Text)).Prepend((0, "—"))));
#endif
        if (pk is IMemoryOT ot)
        {
            mem.Fields.Add(Fields.Options("OriginalTrainerMemory", () => ot.OriginalTrainerMemory, v => ot.OriginalTrainerMemory = (byte)v, WithCurrent(memories, ot.OriginalTrainerMemory)));
            mem.Fields.Add(Fields.Int("OriginalTrainerMemoryVariable", () => ot.OriginalTrainerMemoryVariable, v => ot.OriginalTrainerMemoryVariable = (ushort)v, 0, ushort.MaxValue));
            mem.Fields.Add(Fields.Options("OriginalTrainerMemoryFeeling", () => ot.OriginalTrainerMemoryFeeling, v => ot.OriginalTrainerMemoryFeeling = (byte)v, WithCurrent(feelings, ot.OriginalTrainerMemoryFeeling)));
            mem.Fields.Add(Fields.Options("OriginalTrainerMemoryIntensity", () => ot.OriginalTrainerMemoryIntensity, v => ot.OriginalTrainerMemoryIntensity = (byte)v, WithCurrent(intensity, ot.OriginalTrainerMemoryIntensity)));
        }
        if (pk is IMemoryHT hm)
        {
            mem.Fields.Add(Fields.Options("HandlingTrainerMemory", () => hm.HandlingTrainerMemory, v => hm.HandlingTrainerMemory = (byte)v, WithCurrent(memories, hm.HandlingTrainerMemory)));
            mem.Fields.Add(Fields.Int("HandlingTrainerMemoryVariable", () => hm.HandlingTrainerMemoryVariable, v => hm.HandlingTrainerMemoryVariable = (ushort)v, 0, ushort.MaxValue));
            mem.Fields.Add(Fields.Options("HandlingTrainerMemoryFeeling", () => hm.HandlingTrainerMemoryFeeling, v => hm.HandlingTrainerMemoryFeeling = (byte)v, WithCurrent(feelings, hm.HandlingTrainerMemoryFeeling)));
            mem.Fields.Add(Fields.Options("HandlingTrainerMemoryIntensity", () => hm.HandlingTrainerMemoryIntensity, v => hm.HandlingTrainerMemoryIntensity = (byte)v, WithCurrent(intensity, hm.HandlingTrainerMemoryIntensity)));
        }
        if (pk is IAffection af)
        {
            mem.Fields.Add(Fields.Int("OriginalTrainerAffection", () => af.OriginalTrainerAffection, v => af.OriginalTrainerAffection = (byte)v, 0, 255));
            mem.Fields.Add(Fields.Int("HandlingTrainerAffection", () => af.HandlingTrainerAffection, v => af.HandlingTrainerAffection = (byte)v, 0, 255));
        }
        if (pk is IFullnessEnjoyment fe)
        {
            mem.Fields.Add(Fields.Int("Fullness", () => fe.Fullness, v => fe.Fullness = (byte)v, 0, 255));
            mem.Fields.Add(Fields.Int("Enjoyment", () => fe.Enjoyment, v => fe.Enjoyment = (byte)v, 0, 255));
        }
#if GOLDPINS_SWITCH
        if (pk is IHomeTrack home)
            mem.Fields.Add(Fields.Int("Tracker", () => (long)home.Tracker, v => home.Tracker = (ulong)v, 0, long.MaxValue));
#endif
    }

    private static List<(int, string)> Indexed(ReadOnlySpan<string> list)
    {
        var r = new List<(int, string)>(list.Length);
        for (var i = 0; i < list.Length; i++)
            r.Add((i, string.IsNullOrEmpty(list[i]) ? "—" : list[i]));
        return r;
    }

    private static List<(int, string)> WithCurrent(List<(int, string)> list, int current)
        => list.Any(i => i.Item1 == current) ? list : [(current, current.ToString()), .. list];

    [UnconditionalSuppressMessage("Trimming", "IL2026", Justification = "PKHeX.Core is rooted (TrimmerRootAssembly).")]
    private static void AddRibbons(Form form, PKM pk, GameStrings strings)
    {
        var sec = form.Add("ribbons");
        foreach (var r in RibbonInfo.GetRibbonInfo(pk))
        {
            var name = r.Name;
            var text = strings.Ribbons.GetNameSafe(name, out var t) ? t : Fields.Humanize(name.Replace("Ribbon", ""));
            var prop = pk.GetType().GetProperty(name)!;
            var field = r.Type == RibbonValueType.Boolean
                ? Fields.Bool(name, () => (bool)prop.GetValue(pk)!, v => prop.SetValue(pk, v), "Ribbon", text)
                : Fields.Int(name, () => (byte)prop.GetValue(pk)!, v => prop.SetValue(pk, (byte)v), 0, r.MaxCount, "RibbonCount", text);
            field.Sprite = RibbonSprite(name, r.Type == RibbonValueType.Boolean ? null : (r.MaxCount, (byte)prop.GetValue(pk)!));
            sec.Fields.Add(field);
        }
    }

    /// <summary>Upstream ribbon sprite name (PKHeX.Drawing.Misc RibbonSpriteUtil); counted ribbons show their current tier.</summary>
    internal static string RibbonSprite(string name, (int Max, int Value)? count)
    {
        if (count is not { } c)
            return name.Replace("CountG3", "G3").ToLowerInvariant();
        if (c.Max != 4)
            return name.ToLowerInvariant() + (c.Value >= c.Max ? "2" : "");
        var n = name.Replace("Count", "").ToLowerInvariant();
        return c.Value switch { 2 => n + "super", 3 => n + "hyper", 4 => n + "master", _ => n };
    }

#if GOLDPINS_SWITCH
    private static void AddRecords(Form form, PKM pk, GameStrings s)
    {
        if (pk is ITechRecord tr)
        {
            var sec = form.Add("tech_records");
            var idx = tr.Permit.RecordPermitIndexes;
            for (var i = 0; i < idx.Length; i++)
            {
                if (!tr.Permit.IsRecordPermitted(i))
                    continue;
                var n = i;
                sec.Fields.Add(Fields.Bool($"TR{i}", () => tr.GetMoveRecordFlag(n), v => tr.SetMoveRecordFlag(n, v), "TechRecord", MoveName(s, idx[i])));
            }
        }
        if (pk is IMoveShop8Mastery shop)
        {
            var sec = form.Add("move_shop");
            var idx = shop.Permit.RecordPermitIndexes;
            for (var i = 0; i < idx.Length; i++)
            {
                if (!shop.Permit.IsRecordPermitted(i))
                    continue;
                var n = i;
                var name = MoveName(s, idx[i]);
                sec.Fields.Add(Fields.Bool($"Purchased{i}", () => shop.GetPurchasedRecordFlag(n), v => shop.SetPurchasedRecordFlag(n, v), "MovePurchased", name));
                sec.Fields.Add(Fields.Bool($"Mastered{i}", () => shop.GetMasteredRecordFlag(n), v => shop.SetMasteredRecordFlag(n, v), "MoveMastered", name));
            }
        }
        if (pk is IPlusRecord plus && pk.PersonalInfo is IPermitPlus permitPlus)
        {
            var sec = form.Add("plus_moves");
            var idx = permitPlus.RecordPermitIndexes;
            for (var i = 0; i < idx.Length; i++)
            {
                if (!permitPlus.IsRecordPermitted(i))
                    continue;
                var n = i;
                sec.Fields.Add(Fields.Bool($"Plus{i}", () => plus.GetMovePlusFlag(n), v => plus.SetMovePlusFlag(n, v), "MovePlus", MoveName(s, idx[i])));
            }
        }
    }

#endif
    /// <summary>Every other writable upstream property, for completeness (prefixed so keys stay unique).</summary>
    private static void AddAll(Form form, PKM pk)
    {
        var sec = form.Add("all_fields");
        var covered = new HashSet<string>(form.Sections.SelectMany(x => x.Fields).Select(f => f.Key));
        // Shown in the simple editor or derived; editing them here would bypass its checks.
        string[] simple = ["Species", "Nickname", "OriginalTrainerName", "HandlingTrainerName", "PID", "EncryptionConstant", "EXP",
            "CurrentLevel", "Stat_Level", "Stat_HPCurrent", "Stat_HPMax", "Stat_ATK", "Stat_DEF", "Stat_SPA", "Stat_SPD", "Stat_SPE"];
        covered.UnionWith(simple);
        Fields.AddProperties(sec, pk, "all.", exclude: covered);
        sec.Fields.Sort((a, b) => string.CompareOrdinal(a.Key, b.Key));
    }
}
