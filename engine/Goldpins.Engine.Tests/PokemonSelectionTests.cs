// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;
using static Goldpins.Engine.Tests.Fixtures;

namespace Goldpins.Engine.Tests;

/// <summary>Selection (F-12), type filter (F-10), name aliases, event flags and Hall of Fame (F-23).</summary>
public class PokemonSelectionTests
{
    private static JsonNode Call(long h, string json) => Ok(EngineApi.Call(h, json));

    private static List<int> Filled(long h, int box) => [.. Call(h, $$$"""{"op":"box","box":{{{box}}}}""")["slots"]!.AsArray()
        .Where(z => !z!["empty"]!.GetValue<bool>()).Select(z => z!["slot"]!.GetValue<int>())];

    [Fact]
    public void SlotsCarryTypesAndChoicesCarryEnglishAliases()
    {
        var h = Open(SunMoon);
        try
        {
            var slot = Call(h, """{"op":"box","box":0}""")["slots"]!.AsArray().First(z => !z!["empty"]!.GetValue<bool>())!;
            Assert.NotEmpty(slot["types"]!.AsArray());

            Ok(EngineApi.SetLanguage("zh"));
            var zh = Call(h, """{"op":"choices"}""");
            var pikachu = zh["species"]!.AsArray().First(e => e![0]!.GetValue<int>() == 25)!.AsArray();
            Assert.Equal("Pikachu", pikachu[2]!.GetValue<string>());
            Assert.Equal(18, zh["types"]!.AsArray().Count);
            Ok(EngineApi.SetLanguage("en"));
            var en = Call(h, """{"op":"choices"}""");
            Assert.Equal(2, en["species"]!.AsArray().First(e => e![0]!.GetValue<int>() == 25)!.AsArray().Count);
        }
        finally
        {
            Ok(EngineApi.SetLanguage("en"));
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void SelectionBatchMoveAndDelete()
    {
        var h = Open(SunMoon);
        try
        {
            var filled = Filled(h, 0);
            Assert.True(filled.Count >= 3);
            var locs = $"[{string.Join(',', filled.Take(2).Select(s => $$"""{"box":0,"slot":{{s}}}"""))}]";

            var target = Enumerable.Range(1, 31).First(b => Filled(h, b).Count == 0);
            var moved = Call(h, $$"""{"op":"move_many","locs":{{locs}},"box":{{target}}}""");
            Assert.Equal(2, moved["modified"]!.GetValue<int>());
            Assert.Equal(2, Filled(h, target).Count);
            Assert.Equal(filled.Count - 2, Filled(h, 0).Count);

            var targetLocs = $"[{string.Join(',', Filled(h, target).Select(s => $$"""{"box":{{target}},"slot":{{s}}}"""))}]";
            var levelled = Call(h, $$"""{"op":"batch_edit","scope":"selection","locs":{{targetLocs}},"action":"set_level","level":77}""");
            Assert.Equal(2, levelled["matched"]!.GetValue<int>());
            var deleted = Call(h, $$"""{"op":"batch_edit","scope":"selection","locs":{{targetLocs}},"action":"delete"}""");
            Assert.Equal(2, deleted["modified"]!.GetValue<int>());
            Assert.Empty(Filled(h, target));
            Assert.NotEmpty(Serialize(h));
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void TypeFilterLimitsBatch()
    {
        var h = Open(SunMoon);
        try
        {
            var slots = Call(h, """{"op":"box","box":0}""")["slots"]!.AsArray().Where(z => !z!["empty"]!.GetValue<bool>()).ToList();
            var type = slots[0]!["types"]![0]!.GetValue<int>();
            var expected = slots.Count(z => z!["types"]!.AsArray().Any(t => t!.GetValue<int>() == type) && !z["is_egg"]!.GetValue<bool>());
            var res = Call(h, $$$"""{"op":"batch_edit","scope":"box","box":0,"action":"heal_pp","filter":{"type":{{{type}}}}}""");
            Assert.Equal(expected, res["matched"]!.GetValue<int>());
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void EventFlagsAreLabelledAndWritable()
    {
        var h = Open(SunMoon);
        try
        {
            Assert.True(Call(h, """{"op":"summary"}""")["has_event_flags"]!.GetValue<bool>());
            var flags = Call(h, """{"op":"get_event_flags"}""")["flags"]!.AsArray();
            Assert.NotEmpty(flags);
            var f = flags[0]!;
            var index = f["index"]!.GetValue<int>();
            var value = f["value"]!.GetValue<bool>();
            var res = Call(h, $$$"""{"op":"set_event_flags","changes":[{"index":{{{index}}},"value":{{{(!value).ToString().ToLowerInvariant()}}}}]}""");
            Assert.Equal(1, res["changed"]!.GetValue<int>());
            var after = Call(h, """{"op":"get_event_flags"}""")["flags"]!.AsArray().First(z => z!["index"]!.GetValue<int>() == index)!;
            Assert.Equal(!value, after["value"]!.GetValue<bool>());

            // Unlabelled flags are refused.
            var bad = EngineApi.Call(h, """{"op":"set_event_flags","changes":[{"index":999999,"value":true}]}""");
            Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(bad));
            Assert.NotEmpty(Serialize(h));
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void HallOfFameReadsGen3Teams()
    {
        var blank = new SAV3E();
        var raw = new byte[0x20000];
        blank.Data.CopyTo(raw);
        var sav = new SAV3E(raw);
        Assert.True(sav.IsFullSaveFile);
        var entries = HallFame3Entry.GetEntries(sav);
        var pk = new PK3 { Species = 25, CurrentLevel = 50, Nickname = "PIKACHU", PID = 1 };
        entries[0].GetMember(0).CopyFrom(pk);
        HallFame3Entry.SetEntries(sav, entries);

        var records = new PokemonRecords(sav);
        Assert.True(records.HasHallOfFame);
        var teams = records.GetHallOfFame()["teams"]!.AsArray();
        Assert.Single(teams);
        var m = teams[0]!["members"]!.AsArray()[0]!;
        Assert.Equal(25, m["species"]!.GetValue<int>());
        Assert.Equal(50, m["level"]!.GetValue<int>());
    }
}
