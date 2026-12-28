// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using Goldpins.Engine.Host;
using static Goldpins.Engine.Tests.Fixtures;

namespace Goldpins.Engine.Tests;

[Collection(EngineLanguage.Name)]
public class EngineApiTests
{
    [Fact]
    public void VersionReportsAbiAndUpstreamCommit()
    {
        var v = Ok(EngineApi.Version());
        Assert.Equal(EngineApi.AbiVersion, v["abi_version"]!.GetValue<int>());
        Assert.Matches("^[0-9a-f]{40}$", v["upstream_commit"]!.GetValue<string>());
    }

    [Fact]
    public void ListsPokemonAndRawModules()
    {
        var ids = Ok(EngineApi.ListModules()).AsArray().Select(m => m!["id"]!.GetValue<string>()).ToArray();
        Assert.Equal(["pokemon", "raw"], ids);
    }

    [Fact]
    public void IdentifyRanksPokemonFirstAndAlwaysOffersRaw()
    {
        var c = Ok(EngineApi.Identify(SunMoon, """{"file_name":"main"}""")).AsArray();
        Assert.Equal("pokemon", c[0]!["module"]!.GetValue<string>());
        Assert.Equal("raw", c[^1]!["module"]!.GetValue<string>());
    }

    [Fact]
    public void IdentifyUnknownBytesOffersOnlyRaw()
    {
        var c = Ok(EngineApi.Identify(new byte[1234], null)).AsArray();
        Assert.Single(c);
        Assert.Equal("raw", c[0]!["module"]!.GetValue<string>());
    }

    [Fact]
    public void OpensSunMoonAndReadsBoxes()
    {
        var h = Open(SunMoon);
        try
        {
            var summary = Ok(EngineApi.Call(h, """{"op":"summary"}"""));
            Assert.Equal("SAV7SM", summary["save_type"]!.GetValue<string>());
            Assert.NotEqual(summary["game"]!.GetValue<string>(), summary["game_name"]!.GetValue<string>());
            Assert.True(summary["capabilities"]!["edit"]!.GetValue<bool>());
            int boxes = summary["box_count"]!.GetValue<int>();
            Assert.Equal(boxes, Ok(EngineApi.Call(h, """{"op":"box_names"}""")).AsArray().Count);

            var box = Ok(EngineApi.Call(h, """{"op":"box","box":0}"""));
            var slots = box["slots"]!.AsArray();
            Assert.Equal(summary["box_slot_count"]!.GetValue<int>(), slots.Count);
            var first = slots.First(s => !s!["empty"]!.GetValue<bool>())!;
            Assert.StartsWith("b_", first["sprite"]!.GetValue<string>());
            Assert.False(string.IsNullOrEmpty(first["species_name"]!.GetValue<string>()));
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void EverySlotSpriteIsInTheExportedIndex()
    {
        var index = JsonNode.Parse(File.ReadAllText(Path.Combine(PKHeXRootPath, "..", "sprites.json")))!["sprites"]!.AsObject();
        var h = Open(SunMoon);
        int boxes = Ok(EngineApi.Call(h, """{"op":"summary"}"""))["box_count"]!.GetValue<int>();
        for (int b = 0; b < boxes; b++)
        {
            foreach (var s in Ok(EngineApi.Call(h, $$"""{"op":"box","box":{{b}}}"""))["slots"]!.AsArray())
            {
                if (s!["empty"]!.GetValue<bool>())
                    continue;
                var sprite = s["sprite"]!.GetValue<string>();
                var fallback = s["sprite_fallback"]!.GetValue<string>();
                Assert.True(index.ContainsKey(sprite) || index.ContainsKey(fallback), $"{sprite} / {fallback}");
            }
        }
        EngineApi.Close(h);
    }

    [Fact]
    public void UnmodifiedSunMoonRoundTripsByteForByte()
    {
        var original = SunMoon;
        var h = Open(original);
        Assert.Equal(original, Serialize(h));
        EngineApi.Close(h);
    }

    [Fact]
    public void RawModuleOpensAnythingAndRoundTrips()
    {
        var data = new byte[] { 1, 2, 3, 4 };
        var h = Open(data, "raw");
        Assert.Equal("01020304", Ok(EngineApi.Call(h, """{"op":"read","offset":0,"length":4}"""))["hex"]!.GetValue<string>());
        Assert.Equal(data, Serialize(h));
        EngineApi.Close(h);
    }

    [Fact]
    public void ErrorCodesAreStable()
    {
        Assert.Equal(ErrorCode.CorruptSave, ErrorCodeOf(EngineApi.Open([], "pokemon", null)));
        Assert.Equal(ErrorCode.UnsupportedSave, ErrorCodeOf(EngineApi.Open(new byte[1234], "pokemon", null)));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Open([1], "nope", null)));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(987654, """{"op":"summary"}""")));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Serialize(987654, out _)));

        var h = Open(SunMoon);
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, "{not json")));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"fly"}""")));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"box","box":999}""")));
        Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"box","box":"x"}""")));
        EngineApi.Close(h);
        Assert.False(Ok(EngineApi.Close(h))["closed"]!.GetValue<bool>()); // idempotent
    }

    [Fact]
    public void CorruptedInputNeverCrashesAndUsesKnownCodes()
    {
        string[] known = [ErrorCode.UnsupportedSave, ErrorCode.CorruptSave, ErrorCode.BadChecksum];
        var original = SunMoon;
        var rng = new Random(802);
        for (int i = 0; i < 40; i++)
        {
            byte[] data;
            if (i % 2 == 0)
            {
                data = original.AsSpan(0, rng.Next(0, original.Length)).ToArray();
            }
            else
            {
                data = (byte[])original.Clone();
                for (int j = 0; j < 64; j++)
                    data[rng.Next(data.Length)] = (byte)rng.Next(256);
            }

            Ok(EngineApi.Identify(data, null));
            var env = JsonNode.Parse(EngineApi.Open(data, "pokemon", null))!;
            if (env["ok"]!.GetValue<bool>())
            {
                var h = env["result"]!["handle"]!.GetValue<long>();
                Ok(EngineApi.Call(h, """{"op":"box","box":0}"""));
                EngineApi.Close(h);
            }
            else
            {
                Assert.Contains(env["error"]!["code"]!.GetValue<string>(), known);
            }
        }
    }

    [Fact]
    public void LanguageSwitchChangesGameText()
    {
        try
        {
            Assert.Equal("zh-Hans", Ok(EngineApi.SetLanguage("zh_CN"))["language"]!.GetValue<string>());
            Assert.Equal("妙蛙种子", GameInfo.Strings.Species[1]);
            Assert.Equal("ja", Ok(EngineApi.SetLanguage("ja"))["language"]!.GetValue<string>());
            Assert.Equal("es-419", Ok(EngineApi.SetLanguage("es_419"))["language"]!.GetValue<string>());
            Assert.Equal("en", Ok(EngineApi.SetLanguage("xx"))["language"]!.GetValue<string>());
        }
        finally
        {
            EngineApi.SetLanguage("en");
        }
    }

    [Fact]
    public void BoxSlotsExposeIsNicknamedAndLocalizedSpeciesName()
    {
        var h = Open(SunMoon);
        try
        {
            EngineApi.SetLanguage("en");
            var enSlot = Ok(EngineApi.Call(h, """{"op":"box","box":0}"""))["slots"]!.AsArray()
                .First(s => !s!["empty"]!.GetValue<bool>())!;
            var idx = enSlot["slot"]!.GetValue<int>();
            Assert.NotNull(enSlot["is_nicknamed"]);
            var enSpecies = enSlot["species_name"]!.GetValue<string>();

            EngineApi.SetLanguage("zh");
            var zhSlot = Ok(EngineApi.Call(h, """{"op":"box","box":0}"""))["slots"]![idx]!;
            var zhSpecies = zhSlot["species_name"]!.GetValue<string>();
            Assert.NotEqual(enSpecies, zhSpecies);

            var choices = Ok(EngineApi.Call(h, """{"op":"choices"}"""));
            var firstNature = choices["natures"]!.AsArray()[0]!.AsArray();
            Assert.Equal(3, firstNature.Count);
            var firstBall = choices["balls"]!.AsArray()[0]!.AsArray();
            Assert.Equal(3, firstBall.Count);
        }
        finally
        {
            EngineApi.SetLanguage("en");
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void LanguageSwitchRefreshesEventFlagLabels()
    {
        var h = Open(SunMoon);
        try
        {
            EngineApi.SetLanguage("en");
            var enItems = Ok(EngineApi.Call(h, """{"op":"get_event_flags"}"""))["flags"]!.AsArray();
            var enNames = enItems.Select(x => x!["name"]!.GetValue<string>()).ToList();

            EngineApi.SetLanguage("ja");
            var jaItems = Ok(EngineApi.Call(h, """{"op":"get_event_flags"}"""))["flags"]!.AsArray();
            var jaNames = jaItems.Select(x => x!["name"]!.GetValue<string>()).ToList();

            Assert.Equal(enNames.Count, jaNames.Count);
            Assert.NotEqual(enNames, jaNames);
        }
        finally
        {
            EngineApi.SetLanguage("en");
            EngineApi.Close(h);
        }
    }
}
