// SPDX-License-Identifier: GPL-3.0-or-later
using System.Buffers.Binary;
using System.Globalization;
using System.Text.Json.Nodes;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Hall of Fame and battle records that upstream PKHeX.Core does not parse (K-28).
/// Exception to the "no format logic in Goldpins" rule, approved by the user on 2026-12-15:
/// <list type="bullet">
/// <item>Hall of Fame, generation 2 (international Gold/Silver/Crystal), 4 and 5: read-only, layouts from the
/// pret disassemblies (pokecrystal, pokegold, pokeplatinum) and checked against real saves.</item>
/// <item>Battle Frontier records, generation 4: offsets ported from upstream's desktop editor (SAV_Misc4).</item>
/// </list>
/// Emerald's Battle Frontier uses upstream's <see cref="BattleFrontier3"/>. Move any of this into upstream when it lands there.
/// </summary>
internal sealed partial class PokemonRecords
{
    // ---- Hall of Fame: generation 2 ----

    private const int Gen2Teams = 30, Gen2TeamSize = 0x62, Gen2MonSize = 0x10, Gen2NameSize = 10;

    /// <summary>
    /// Start of sHallOfFame in the save (SRAM bank 1). Japanese and Korean saves use other name lengths and
    /// addresses, which no reference covers, so they have none.
    /// </summary>
    private static int? Gen2HallOfFameOffset(SAV2 s) => s.Japanese || s.Korean ? null
        : s.Version == GameVersion.C ? 0x32C0 // pokecrystal: sBox 0x2D10 + 0x550, link battle stats 0x60
        : 0x321A;                              // pokegold:    sBox 0x2D6C + 0x44E, link battle stats 0x60

    private void AddGen2HallOfFame(SAV2 s, JsonArray teams)
    {
        if (Gen2HallOfFameOffset(s) is not int start)
            return;
        var data = s.Data;
        if (start + (Gen2Teams * Gen2TeamSize) > data.Length)
            return;
        // Newest team first; each starts with its Hall of Fame count (capped at 200 by the game), 0 marks an empty slot.
        for (int t = 0; t < Gen2Teams; t++)
        {
            var team = data.Slice(start + (t * Gen2TeamSize), Gen2TeamSize);
            int number = team[0];
            if (number == 0)
                continue;
            var members = new JsonArray();
            bool valid = true;
            for (int m = 0; m < 6; m++)
            {
                var p = team.Slice(1 + (m * Gen2MonSize), Gen2MonSize);
                ushort species = p[0];
                if (species is 0 or 0xFF)
                    break;
                int level = p[5];
                if (species > s.MaxSpeciesID || level is 0 or > 100)
                {
                    valid = false;
                    break;
                }
                int dv = (p[3] << 8) | p[4];
                int atk = dv >> 12, def = (dv >> 8) & 0xF, spe = (dv >> 4) & 0xF, spc = dv & 0xF;
                bool shiny = def == 10 && spe == 10 && spc == 10 && (atk & 2) != 0;
                byte form = species == (ushort)Species.Unown
                    ? (byte)((((atk & 6) << 5) | ((def & 6) << 3) | ((spe & 6) << 1) | ((spc & 6) >> 1)) / 10)
                    : (byte)0;
                var nickname = StringConverter2.GetString(p.Slice(6, Gen2NameSize), s.Language);
                members.Add((JsonNode)Member(species, form, level, nickname, shiny));
            }
            if (valid && members.Count > 0)
                teams.Add((JsonNode)new JsonObject { ["number"] = number, ["members"] = members });
        }
    }

    // ---- Hall of Fame: generations 4 and 5 (same record layout) ----

    private const int HofMonSize = 0x3C, HofEntrySize = 0x16C;
    private const int Gen4HofEntries = 30, Gen4HofBlockSize = 0x2AC0, Gen4Partition = 0x40000;
    private const int Gen5HofEntries = 15;

    private void AddGen4HallOfFame(SAV4 s, JsonArray teams)
    {
        // The Hall of Fame block sits outside the general and storage blocks, one copy per partition.
        int offset = s is SAV4HGSS ? 0x23000 : 0x20000;
        var data = s.Data;
        if (data.Length < 2 * Gen4Partition)
            return;
        var block = new BlockInfo4(0, offset, Gen4HofBlockSize);
        int active = SAV4BlockDetection.CompareExtra(data, data[Gen4Partition..], block);
        if (active < 0)
            return;
        var hof = data.Slice((active == 0 ? 0 : Gen4Partition) + offset, (Gen4HofEntries * HofEntrySize) + 8);
        AddRingHallOfFame(hof, Gen4HofEntries, 4, teams);
    }

    private void AddGen5HallOfFame(SAV5 s, JsonArray teams)
    {
        // Two copies, each followed by a save counter and a CRC; use the newest valid one.
        int[] offsets = s is SAV5B2W2 ? [0x74000, 0x75800] : [0x7C800, 0x7E000];
        var data = s.Data;
        int best = -1, bestCount = -1;
        foreach (var o in offsets)
        {
            if (o + SAV5.HallOfFameSize + 4 > data.Length)
                continue;
            var body = data.Slice(o, SAV5.HallOfFameSize);
            var tail = data.Slice(o + SAV5.HallOfFameSize, 4);
            int count = BinaryPrimitives.ReadUInt16LittleEndian(tail);
            if (BinaryPrimitives.ReadUInt16LittleEndian(tail[2..]) != Checksums.CRC16_CCITT(body) || count <= bestCount)
                continue;
            best = o;
            bestCount = count;
        }
        if (best >= 0)
            AddRingHallOfFame(data.Slice(best, SAV5.HallOfFameSize), Gen5HofEntries, 5, teams);
    }

    /// <summary>
    /// A ring of <paramref name="capacity"/> entries followed by the next write index and the total number of
    /// entries ever made. Lists newest first, numbered by that total.
    /// </summary>
    private void AddRingHallOfFame(ReadOnlySpan<byte> hof, int capacity, int generation, JsonArray teams)
    {
        uint next = BinaryPrimitives.ReadUInt32LittleEndian(hof[(capacity * HofEntrySize)..]);
        uint total = BinaryPrimitives.ReadUInt32LittleEndian(hof[((capacity * HofEntrySize) + 4)..]);
        if (total == 0 || total == uint.MaxValue || next >= capacity)
            return;
        int count = (int)Math.Min(total, (uint)capacity);
        for (int k = 0; k < count; k++)
        {
            int index = ((int)next - 1 - k + (2 * capacity)) % capacity;
            var entry = hof.Slice(index * HofEntrySize, HofEntrySize);
            var members = new JsonArray();
            for (int m = 0; m < 6; m++)
            {
                var p = entry.Slice(m * HofMonSize, HofMonSize);
                ushort species = BinaryPrimitives.ReadUInt16LittleEndian(p);
                if (species == 0 || species > sav.MaxSpeciesID)
                    continue;
                int level = p[2];
                byte form = p[3];
                uint pid = BinaryPrimitives.ReadUInt32LittleEndian(p[4..]);
                uint oid = BinaryPrimitives.ReadUInt32LittleEndian(p[8..]);
                bool shiny = ((pid >> 16) ^ (pid & 0xFFFF) ^ (oid >> 16) ^ (oid & 0xFFFF)) < 8;
                var name = p.Slice(0x0C, 22);
                var nickname = generation == 4 ? StringConverter4.GetString(name) : StringConverter5.GetString(name);
                members.Add((JsonNode)Member(species, form, level, nickname, shiny));
            }
            if (members.Count == 0)
                continue;
            var team = new JsonObject { ["number"] = (long)(total - (uint)k), ["members"] = members };
            if (HofDate(entry[0x168..]) is { } date)
                team["date"] = date;
            teams.Add((JsonNode)team);
        }
    }

    /// <summary>Year (u16, years since 2000), month, day; null when not a real date.</summary>
    private static string? HofDate(ReadOnlySpan<byte> d)
    {
        int year = BinaryPrimitives.ReadUInt16LittleEndian(d);
        int month = d[2], day = d[3];
        if (year > 99 || month is < 1 or > 12 || day is < 1 or > 31)
            return null;
        return string.Create(CultureInfo.InvariantCulture, $"{2000 + year:D4}-{month:D2}-{day:D2}");
    }

#if GOLDPINS_SWITCH
    // ---- Hall of Fame: Sword/Shield keeps only when the player first entered ----

    private static void AddSwShHallOfFame(SAV8SWSH s, JsonArray teams)
    {
        var fame = s.Blocks.FameTime;
        if (fame.TimeStamp <= 0)
            return;
        teams.Add((JsonNode)new JsonObject
        {
            ["number"] = 1,
            ["kind"] = "entered",
            ["date"] = fame.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            ["members"] = new JsonArray(),
        });
    }

#endif
    // ---- Battle Frontier: Emerald (upstream BattleFrontier3) ----

    private static void AddGen3Frontier(SAV3E s, List<Facility> list)
    {
        (BattleFrontierFacility3 Facility, string Id)[] facilities =
        [
            (BattleFrontierFacility3.Tower, "tower"), (BattleFrontierFacility3.Dome, "dome"),
            (BattleFrontierFacility3.Palace, "palace"), (BattleFrontierFacility3.Arena, "arena"),
            (BattleFrontierFacility3.Factory, "factory"), (BattleFrontierFacility3.Pike, "pike"),
            (BattleFrontierFacility3.Pyramid, "pyramid"),
        ];
        string[] modes = ["single", "double", "multi", "multi_link"];
        foreach (var (facility, id) in facilities)
        {
            var r = new List<Record>();
            int modeCount = BattleFrontier3.GetModeCount(facility);
            for (int m = 0; m < modeCount; m++)
            {
                foreach (var level in new[] { BattleFrontierRecordType3.Level50, BattleFrontierRecordType3.OpenLevel })
                {
                    foreach (var stat in BattleFrontier3.GetValidStats(facility))
                    {
                        var mode = (BattleFrontierBattleMode3)m;
                        var levelKey = level == BattleFrontierRecordType3.Level50 ? "lv50" : "open";
                        var statKey = Gen3StatKey(stat);
                        string? modeKey = modeCount > 1 ? modes[m] : null;
                        var key = string.Join('.', new[] { id, modeKey, levelKey, statKey }.Where(x => x != null));
                        var (f, md, lv, st) = (facility, mode, level, stat);
                        r.Add(new Record(key, modeKey, false, statKey, 9999,
                            () => s.SmallBlock.BattleFrontier.GetStat(f, md, lv, st),
                            v => s.SmallBlock.BattleFrontier.SetStat(f, md, lv, st, (ushort)v),
                            levelKey));
                    }
                }
            }
            list.Add(new Facility(id, r));
        }
    }

    private static string Gen3StatKey(BattleFrontierStatType3 stat) => stat switch
    {
        BattleFrontierStatType3.CurrentStreak => "current",
        BattleFrontierStatType3.RecordStreak => "best",
        BattleFrontierStatType3.Championships => "championships",
        BattleFrontierStatType3.CurrentSwapped => "swaps_current",
        BattleFrontierStatType3.RecordSwapped => "swaps_best",
        BattleFrontierStatType3.RecordCleared => "cleared",
        _ => stat.ToString(),
    };

    // ---- Battle Frontier: generation 4 (offsets from upstream SAV_Misc4) ----

    /// <summary>
    /// <paramref name="Values"/>: 0 = best, current (u16 each); 1 = best, current, best swaps, current swaps, then the
    /// same for Open Level 8 bytes on; 2 = best, current, current CP, used CP (skipped), best CP.
    /// </summary>
    private sealed record Gen4Facility(string Id, int Values, bool FiveModes, int Offset, int Stride);

    private static void AddGen4Frontier(SAV4 s, List<Facility> list, Record bp)
    {
        Gen4Facility[] facilities = s switch
        {
            SAV4DP => [new("tower", 0, true, 0x5FCA, 0x04)],
            SAV4Pt =>
            [
                new("tower", 0, true, 0x68E0, 0x04), new("factory", 1, false, 0x68F4, 0x10),
                new("hall", 0, false, 0x6924, 0x18), new("castle", 2, false, 0x696C, 0x10),
                new("arcade", 0, false, 0x699C, 0x04),
            ],
            SAV4HGSS =>
            [
                new("tower", 0, true, 0x5264, 0x04), new("factory", 1, false, 0x5278, 0x10),
                new("hall", 0, false, 0x52A8, 0x18), new("castle", 2, false, 0x52F0, 0x10),
                new("arcade", 0, false, 0x5320, 0x04),
            ],
            _ => [],
        };
        // Diamond and Pearl: the Battle Tower card holds the points; elsewhere a Battle Frontier card does.
        if (s is not SAV4DP)
            list.Add(new Facility("frontier", [bp]));
        string[] fiveModes = ["single", "double", "multi_npc", "multi_friends", "wifi"];
        string[] threeModes = ["single", "double", "multi"];
        foreach (var f in facilities)
        {
            var r = new List<Record>();
            if (s is SAV4DP)
                r.Add(bp);
            var modes = f.FiveModes ? fiveModes : threeModes;
            for (int m = 0; m < modes.Length; m++)
            {
                int baseOffset = f.Offset + (f.Stride * m);
                void Add(string? level, string stat, int offset)
                {
                    var key = string.Join('.', new[] { f.Id, modes[m], level, stat }.Where(x => x != null));
                    r.Add(new Record(key, modes[m], false, stat, 9999,
                        () => BinaryPrimitives.ReadUInt16LittleEndian(s.General[offset..]),
                        v => BinaryPrimitives.WriteUInt16LittleEndian(s.General[offset..], (ushort)v),
                        level));
                }
                switch (f.Values)
                {
                    case 0:
                        Add(null, "current", baseOffset + 2);
                        Add(null, "best", baseOffset);
                        break;
                    case 1:
                        foreach (var (level, shift) in new[] { ("lv50", 0), ("open", 8) })
                        {
                            Add(level, "current", baseOffset + shift + 2);
                            Add(level, "best", baseOffset + shift);
                            Add(level, "swaps_current", baseOffset + shift + 6);
                            Add(level, "swaps_best", baseOffset + shift + 4);
                        }
                        break;
                    case 2:
                        Add(null, "current", baseOffset + 2);
                        Add(null, "best", baseOffset);
                        Add(null, "cp_current", baseOffset + 4);
                        Add(null, "cp_best", baseOffset + 8);
                        break;
                }
            }
            list.Add(new Facility(f.Id, r));
        }
    }
}
