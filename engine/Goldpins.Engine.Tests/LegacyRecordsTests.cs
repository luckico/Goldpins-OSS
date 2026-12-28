// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;

namespace Goldpins.Engine.Tests;

/// <summary>K-28: Hall of Fame for generations 2, 4, 5 and Sword/Shield; Battle Frontier for Emerald and generation 4.</summary>
public class LegacyRecordsTests
{
    private static JsonNode Call(long h, JsonObject req) => Fixtures.Ok(EngineApi.Call(h, req.ToJsonString()));

    private static long Reopen(long h)
    {
        var bytes = Fixtures.Serialize(h);
        EngineApi.Close(h);
        return Fixtures.Open(bytes);
    }

    private static JsonArray Teams(long h) => Call(h, new() { ["op"] = "get_hall_of_fame" })["teams"]!.AsArray();

    private static JsonArray Facilities(long h) => Call(h, new() { ["op"] = "get_battle_facilities" })["facilities"]!.AsArray();

    private static JsonArray Records(long h, string facility) =>
        Facilities(h).Single(f => f!["id"]!.GetValue<string>() == facility)!["records"]!.AsArray();

    private static long Value(long h, string facility, string id) =>
        Records(h, facility).Single(r => r!["id"]!.GetValue<string>() == id)!["value"]!.GetValue<long>();

    private static void Set(long h, string id, long value) => Call(h, new()
    {
        ["op"] = "set_battle_records",
        ["changes"] = new JsonArray { new JsonObject { ["id"] = id, ["value"] = value } },
    });

    private static (int Species, int Level, string Nickname) Mon(JsonNode team, int i)
    {
        var m = team["members"]![i]!;
        return (m["species"]!.GetValue<int>(), m["level"]!.GetValue<int>(), m["nickname"]!.GetValue<string>());
    }

    [Fact]
    public void BlankGen2ToGen5HallOfFameIsEmpty()
    {
        foreach (var v in new[] { GameVersion.GD, GameVersion.C, GameVersion.D, GameVersion.Pt, GameVersion.HG, GameVersion.W, GameVersion.B2 })
            Assert.Empty(new PokemonRecords(BlankSaveFile.Get(v)).GetHallOfFame()["teams"]!.AsArray());
    }

    [ExternalFixtureFact(anyOf: true, "gen2/crystal.sav", "gen2/gold-vc.dat")]
    public void Gen2HallOfFameNewestFirst()
    {
        int checkedCount = 0;
        if (Fixtures.External("gen2/crystal.sav") is { } c)
        {
            checkedCount++;
            var h = Fixtures.Open(c);
            var teams = Teams(h);
            Assert.Equal(2, teams.Count);
            Assert.Equal(2, teams[0]!["number"]!.GetValue<int>());
            Assert.Equal(6, teams[0]!["members"]!.AsArray().Count);
            Assert.Equal(((int)Species.Charizard, 51, "CHARIZARD"), Mon(teams[0]!, 0));
            Assert.Equal(1, teams[1]!["number"]!.GetValue<int>());
            EngineApi.Close(h);
        }
        if (Fixtures.External("gen2/gold-vc.dat") is { } g)
        {
            checkedCount++;
            var h = Fixtures.Open(g);
            var first = Teams(h)[0]!;
            Assert.Equal(((int)Species.Gyarados, 46, "GYARADOS"), Mon(first, 0));
            Assert.Equal((int)Species.Typhlosion, Mon(first, 1).Species);
            EngineApi.Close(h);
        }
        Assert.True(checkedCount > 0);
    }

    [ExternalFixtureFact(anyOf: true, "gen4/platinum.sav", "gen5/white2.sav", "gen5/black.sav")]
    public void Gen4AndGen5HallOfFame()
    {
        int checkedCount = 0;
        if (Fixtures.External("gen4/platinum.sav") is { } pt)
        {
            checkedCount++;
            var h = Fixtures.Open(pt);
            var teams = Teams(h);
            Assert.Equal(19, teams.Count);
            Assert.Equal(19, teams[0]!["number"]!.GetValue<long>());
            Assert.Equal(1, teams[^1]!["number"]!.GetValue<long>());
            // Oldest entry: Giratina leads, entered 2030-07-20 by the console clock.
            Assert.Equal(((int)Species.Giratina, 54), (Mon(teams[^1]!, 0).Species, Mon(teams[^1]!, 0).Level));
            Assert.Equal("2030-07-20", teams[^1]!["date"]!.GetValue<string>());
            EngineApi.Close(h);
        }
        if (Fixtures.External("gen5/white2.sav") is { } w2)
        {
            checkedCount++;
            var h = Fixtures.Open(w2);
            var teams = Teams(h);
            Assert.Single(teams);
            Assert.Equal(((int)Species.Unfezant, 76, "Unfezant"), Mon(teams[0]!, 0));
            Assert.Equal((int)Species.Krookodile, Mon(teams[0]!, 1).Species);
            Assert.NotNull(teams[0]!["date"]);
            EngineApi.Close(h);
        }
        if (Fixtures.External("gen5/black.sav") is { } b)
        {
            checkedCount++;
            var h = Fixtures.Open(b);
            Assert.Empty(Teams(h));
            EngineApi.Close(h);
        }
        Assert.True(checkedCount > 0);
    }

#if GOLDPINS_SWITCH
    [ExternalFixtureFact(anyOf: true, "gen8/openhome-sword.main", "gen8/shield.main")]
    public void SwordShieldHallOfFameIsOnlyADate()
    {
        int checkedCount = 0;
        foreach (var path in new[] { "gen8/openhome-sword.main", "gen8/shield.main" })
        {
            if (Fixtures.External(path) is not { } data)
                continue;
            checkedCount++;
            var h = Fixtures.Open(data);
            foreach (var t in Teams(h))
            {
                Assert.Equal("entered", t!["kind"]!.GetValue<string>());
                Assert.Matches(@"^\d{4}-\d{2}-\d{2}$", t["date"]!.GetValue<string>());
                Assert.Empty(t["members"]!.AsArray());
            }
            EngineApi.Close(h);
        }
        Assert.True(checkedCount > 0);
    }
#endif

    [Fact]
    public void EmeraldFrontierRecordsSurviveSave()
    {
        // A blank Emerald save has no sector layout until it is given a full-size buffer.
        var raw = new byte[0x20000];
        new SAV3E().Data.CopyTo(raw);
        var sav = new SAV3E(raw);
        var facilities = new PokemonRecords(sav).GetBattleFacilities()["facilities"]!.AsArray();
        Assert.Equal(["frontier", "tower", "dome", "palace", "arena", "factory", "pike", "pyramid"],
            facilities.Select(f => f!["id"]!.GetValue<string>()));
        int Count(string id) => facilities.Single(f => f!["id"]!.GetValue<string>() == id)!["records"]!.AsArray().Count;
        Assert.Equal(16, Count("tower"));   // 4 modes × 2 levels × current/best
        Assert.Equal(12, Count("dome"));    // 2 modes × 2 levels × current/best/championships
        Assert.Equal(16, Count("factory")); // 2 modes × 2 levels × 4
        Assert.Equal(6, Count("pike"));     // 1 mode × 2 levels × 3
        Assert.Null(facilities.Single(f => f!["id"]!.GetValue<string>() == "pike")!["records"]![0]!["mode"]);

        SetObject(sav, "frontier.bp", 1234);
        SetObject(sav, "tower.multi_link.lv50.best", 123);
        SetObject(sav, "pike.open.cleared", 42);
        SetObject(sav, "factory.double.open.swaps_best", 9);
        Assert.Throws<EngineException>(() => SetObject(sav, "pike.open.cleared", 10000));

        var reread = new SAV3E(sav.Write().ToArray());
        Assert.Equal(1234, ObjectValue(reread, "frontier.bp"));
        Assert.Equal(123, ObjectValue(reread, "tower.multi_link.lv50.best"));
        Assert.Equal(42, ObjectValue(reread, "pike.open.cleared"));
        Assert.Equal(9, ObjectValue(reread, "factory.double.open.swaps_best"));
        Assert.Equal(0, ObjectValue(reread, "factory.double.lv50.swaps_best"));
    }

    [ExternalFixtureFact("gen4/platinum.sav")]
    public void PlatinumFrontierRecordsSurviveSave()
    {
        var pt = Fixtures.External("gen4/platinum.sav")!;
        Assert.NotNull(pt);
        var h = Fixtures.Open(pt);
        var ids = Facilities(h).Select(f => f!["id"]!.GetValue<string>()).ToArray();
        Assert.Equal(["frontier", "tower", "factory", "hall", "castle", "arcade"], ids);
        Assert.Equal(10, Records(h, "tower").Count);   // 5 modes × current/best
        Assert.Equal(24, Records(h, "factory").Count); // 3 modes × 2 levels × 4
        Assert.Equal(12, Records(h, "castle").Count);  // 3 modes × 4
        Assert.All(Facilities(h).SelectMany(f => f!["records"]!.AsArray()),
            r => Assert.InRange(r!["value"]!.GetValue<long>(), 0, r["max"]!.GetValue<long>()));

        var before = Value(h, "tower", "tower.wifi.current");
        Set(h, "tower.wifi.best", 49);
        Set(h, "factory.multi.open.swaps_current", 7);
        Set(h, "castle.double.cp_best", 2500);
        Set(h, "arcade.single.current", 3);
        h = Reopen(h);
        Assert.Equal(49, Value(h, "tower", "tower.wifi.best"));
        Assert.Equal(before, Value(h, "tower", "tower.wifi.current"));
        Assert.Equal(7, Value(h, "factory", "factory.multi.open.swaps_current"));
        Assert.Equal(2500, Value(h, "castle", "castle.double.cp_best"));
        Assert.Equal(3, Value(h, "arcade", "arcade.single.current"));
        EngineApi.Close(h);
    }

    // Parsed rather than built: the engine reads numbers as they arrive over the wire.
    private static void SetObject(SaveFile sav, string id, long value) => new PokemonRecords(sav).SetBattleRecords(
        JsonNode.Parse($$"""[{"id":"{{id}}","value":{{value}}}]""")!.AsArray());

    private static long ObjectValue(SaveFile sav, string id) => new PokemonRecords(sav).GetBattleFacilities()["facilities"]!.AsArray()
        .SelectMany(f => f!["records"]!.AsArray()).Single(r => r!["id"]!.GetValue<string>() == id)!["value"]!.GetValue<long>();

    [Fact]
    public void HeartGoldAndDiamondFrontierRecords()
    {
        var hg = BlankSaveFile.Get(GameVersion.HG);
        var facilities = new PokemonRecords(hg).GetBattleFacilities()["facilities"]!.AsArray();
        Assert.Equal(["frontier", "tower", "factory", "hall", "castle", "arcade"], facilities.Select(f => f!["id"]!.GetValue<string>()));
        SetObject(hg, "hall.multi.best", 170);
        Assert.Equal(170, ObjectValue(hg, "hall.multi.best"));
        Assert.Equal(0, ObjectValue(hg, "hall.multi.current"));

        // Diamond and Pearl: only the Battle Tower, which also holds the points.
        var d = BlankSaveFile.Get(GameVersion.D);
        var tower = new PokemonRecords(d).GetBattleFacilities()["facilities"]!.AsArray().Single()!;
        Assert.Equal("tower", tower["id"]!.GetValue<string>());
        Assert.Equal(11, tower["records"]!.AsArray().Count); // BP + 5 modes × current/best
        SetObject(d, "tower.double.best", 21);
        Assert.Equal(21, ObjectValue(d, "tower.double.best"));
    }
}
