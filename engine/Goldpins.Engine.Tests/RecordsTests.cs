// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;

namespace Goldpins.Engine.Tests;

/// <summary>F-23: event flags and values, Hall of Fame, battle facilities.</summary>
public class RecordsTests
{
    private static JsonNode Call(long h, JsonObject req) => Fixtures.Ok(EngineApi.Call(h, req.ToJsonString()));

    private static long Reopen(long h, string? hints = null)
    {
        var bytes = Fixtures.Serialize(h);
        EngineApi.Close(h);
        return Fixtures.Ok(EngineApi.Open(bytes, "pokemon", hints))["handle"]!.GetValue<long>();
    }

    private static JsonObject Find(JsonNode list, string id) =>
        list.AsArray().Single(x => x!["id"]!.GetValue<string>() == id)!.AsObject();

    private static JsonArray Changes(string id, JsonNode value) =>
        [new JsonObject { ["id"] = id, ["value"] = value }];

#if GOLDPINS_SWITCH
    [Theory]
    [InlineData("KBattleTowerSinglesVictory", "Battle Tower Singles Victory")]
    [InlineData("KCurryDexCount", "Curry Dex Count")]
    [InlineData("KBoxesUnlocked", "Boxes Unlocked")]
    [InlineData("FEVT_1ST_BATTLE_TOURNAMENT_LOST", "FEVT 1ST BATTLE TOURNAMENT LOST")]
    [InlineData("KGSTMaxRaidStat", "GST Max Raid Stat")]
    public void BlockNamesReadAsWords(string raw, string expected) => Assert.Equal(expected, PokemonRecords.Humanize(raw));
#endif

    [Fact]
    public void SunMoonValuesAndBattleTreeSurviveSave()
    {
        var h = Fixtures.Open(Fixtures.SunMoon);
        var summary = Fixtures.Ok(EngineApi.Call(h, """{"op":"summary"}"""));
        Assert.True(summary["has_event_flags"]!.GetValue<bool>());
        Assert.True(summary["has_hall_of_fame"]!.GetValue<bool>());
        Assert.True(summary["has_battle_facilities"]!.GetValue<bool>());

        var events = Call(h, new() { ["op"] = "get_event_flags" });
        Assert.NotEmpty(events["flags"]!.AsArray());
        var starter = events["values"]!.AsArray().First(v => v!["options"] is JsonArray { Count: > 0 })!.AsObject();
        var id = starter["id"]!.GetValue<string>();
        var options = starter["options"]!.AsArray().Select(o => o!["value"]!.GetValue<int>()).ToList();
        var target = options.First(v => v != starter["value"]!.GetValue<long>());
        Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(id, target) });

        // Only named entries, in range, may change.
        Assert.Equal(ErrorCode.InvalidRequest, Fixtures.ErrorCodeOf(EngineApi.Call(h,
            new JsonObject { ["op"] = "set_event_flags", ["changes"] = Changes("w:99999", 1) }.ToJsonString())));
        Assert.Equal(ErrorCode.InvalidRequest, Fixtures.ErrorCodeOf(EngineApi.Call(h,
            new JsonObject { ["op"] = "set_event_flags", ["changes"] = Changes(id, 70000) }.ToJsonString())));

        var tree = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]!.AsArray().Single()!;
        Assert.Equal("tree", tree["id"]!.GetValue<string>());
        Assert.Equal(13, tree["records"]!.AsArray().Count); // BP + 3 modes × normal/super × current/best
        Call(h, new() { ["op"] = "set_battle_records", ["changes"] = Changes("tree.double.super.best", 123) });
        Call(h, new() { ["op"] = "set_battle_records", ["changes"] = Changes("tree.bp", 456) });
        Assert.Equal(ErrorCode.InvalidRequest, Fixtures.ErrorCodeOf(EngineApi.Call(h,
            new JsonObject { ["op"] = "set_battle_records", ["changes"] = Changes("tree.bp", 10000) }.ToJsonString())));

        h = Reopen(h);
        Assert.Equal(target, Find(Call(h, new() { ["op"] = "get_event_flags" })["values"]!, id)["value"]!.GetValue<long>());
        var records = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!["records"]!;
        Assert.Equal(123, Find(records, "tree.double.super.best")["value"]!.GetValue<long>());
        Assert.Equal(456, Find(records, "tree.bp")["value"]!.GetValue<long>());

        // Generation 7 Hall of Fame: species-only teams, tagged first / latest.
        foreach (var t in Call(h, new() { ["op"] = "get_hall_of_fame" })["teams"]!.AsArray())
            Assert.Contains(t!["kind"]!.GetValue<string>(), new[] { "first", "latest" });
        EngineApi.Close(h);
    }

#if GOLDPINS_SWITCH
    [Fact]
    public void BdspFlagsSystemFlagsWorkAndTowerSurviveSave()
    {
        var sav = BlankSaveFile.Get(GameVersion.BD);
        var h = Fixtures.Open(sav.Write().ToArray());
        var events = Call(h, new() { ["op"] = "get_event_flags" });
        var flags = events["flags"]!.AsArray();
        Assert.Contains(flags, f => f!["group"]!.GetValue<string>() == "flag");
        var system = flags.First(f => f!["group"]!.GetValue<string>() == "system")!;
        var work = events["values"]!.AsArray().First()!;
        var sysId = system["id"]!.GetValue<string>();
        var workId = work["id"]!.GetValue<string>();
        Assert.StartsWith("s:", sysId);
        Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(sysId, !system["value"]!.GetValue<bool>()) });
        Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(workId, 7) });

        var tower = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!;
        Assert.Equal("tower", tower["id"]!.GetValue<string>());
        Call(h, new() { ["op"] = "set_battle_records", ["changes"] = Changes("tower.single.best", 49) });

        h = Reopen(h);
        events = Call(h, new() { ["op"] = "get_event_flags" });
        Assert.Equal(!system["value"]!.GetValue<bool>(), Find(events["flags"]!, sysId)["value"]!.GetValue<bool>());
        Assert.Equal(7, Find(events["values"]!, workId)["value"]!.GetValue<long>());
        var records = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!["records"]!;
        Assert.Equal(49, Find(records, "tower.single.best")["value"]!.GetValue<long>());
        EngineApi.Close(h);
    }
#endif

    [Fact]
    public void BattleSubwayRecordsSurviveSave()
    {
        var h = Fixtures.Open(BlankSaveFile.Get(GameVersion.W2).Write().ToArray());
        var subway = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!;
        Assert.Equal("subway", subway["id"]!.GetValue<string>());
        Assert.Equal(17, subway["records"]!.AsArray().Count);
        Call(h, new() { ["op"] = "set_battle_records", ["changes"] = Changes("subway.multi_friends.super.current", 21) });
        h = Reopen(h);
        var records = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!["records"]!;
        Assert.Equal(21, Find(records, "subway.multi_friends.super.current")["value"]!.GetValue<long>());
        EngineApi.Close(h);
    }

#if GOLDPINS_SWITCH
    [ExternalFixtureFact("gen9/scarlet.main")]
    public void NamedBlocksToggleAndKeepValues_Scarlet() => NamedBlocksToggleAndKeepValues("gen9/scarlet.main");

    [ExternalFixtureFact("gen8/shield.main")]
    public void NamedBlocksToggleAndKeepValues_Shield() => NamedBlocksToggleAndKeepValues("gen8/shield.main");

    [ExternalFixtureFact("gen8/legends-arceus.main")]
    public void NamedBlocksToggleAndKeepValues_Arceus() => NamedBlocksToggleAndKeepValues("gen8/legends-arceus.main");

    private static void NamedBlocksToggleAndKeepValues(string path)
    {
        var data = Fixtures.External(path)!;
        Assert.NotNull(data);
        var h = Fixtures.Open(data);
        var events = Call(h, new() { ["op"] = "get_event_flags" });
        var flag = events["flags"]!.AsArray().First()!;
        var value = events["values"]!.AsArray().First(v => v!["max"]!.GetValue<long>() >= 100)!;
        var flagId = flag["id"]!.GetValue<string>();
        var valueId = value["id"]!.GetValue<string>();
        Assert.StartsWith("b:", flagId);
        var newFlag = !flag["value"]!.GetValue<bool>();
        var newValue = value["value"]!.GetValue<long>() == 42 ? 43 : 42;
        Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(flagId, newFlag) });
        Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(valueId, newValue) });

        h = Reopen(h);
        events = Call(h, new() { ["op"] = "get_event_flags" });
        Assert.Equal(newFlag, Find(events["flags"]!, flagId)["value"]!.GetValue<bool>());
        Assert.Equal(newValue, Find(events["values"]!, valueId)["value"]!.GetValue<long>());
        EngineApi.Close(h);
    }
#endif

    [ExternalFixtureFact(anyOf: true, "gen7b/letsgo-pikachu.bin", "gen6/x.main")]
    public void LetsGoFlagsAndMaisonAndHallOfFameFromRealSaves()
    {
        int checkedCount = 0;
#if GOLDPINS_SWITCH
        if (Fixtures.External("gen7b/letsgo-pikachu.bin") is { } gg)
        {
            checkedCount++;
            var h = Fixtures.Open(gg);
            var flag = Call(h, new() { ["op"] = "get_event_flags" })["flags"]!.AsArray().First()!;
            var id = flag["id"]!.GetValue<string>();
            Call(h, new() { ["op"] = "set_event_flags", ["changes"] = Changes(id, !flag["value"]!.GetValue<bool>()) });
            h = Reopen(h);
            Assert.Equal(!flag["value"]!.GetValue<bool>(),
                Find(Call(h, new() { ["op"] = "get_event_flags" })["flags"]!, id)["value"]!.GetValue<bool>());
            EngineApi.Close(h);
        }
#endif
        if (Fixtures.External("gen6/x.main") is { } x)
        {
            checkedCount++;
            var h = Fixtures.Open(x);
            var teams = Call(h, new() { ["op"] = "get_hall_of_fame" })["teams"]!.AsArray();
            Assert.NotEmpty(teams);
            var maison = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!;
            Assert.Equal(21, maison["records"]!.AsArray().Count);
            Call(h, new() { ["op"] = "set_battle_records", ["changes"] = Changes("maison.rotation.super.best", 77) });
            h = Reopen(h);
            var records = Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]![0]!["records"]!;
            Assert.Equal(77, Find(records, "maison.rotation.super.best")["value"]!.GetValue<long>());
            EngineApi.Close(h);
        }
        if (Fixtures.RequireExternalSaves)
        {
            Assert.Equal(2, checkedCount);
        }
        else
        {
            Assert.True(checkedCount > 0, "Expected at least one external fixture to run.");
        }
    }
}
