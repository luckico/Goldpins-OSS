// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;
using Xunit.Abstractions;
using static Goldpins.Engine.Tests.Fixtures;

namespace Goldpins.Engine.Tests;

public class PokemonEditTests(ITestOutputHelper output)
{
    private static JsonNode Call(long h, string json) => Ok(EngineApi.Call(h, json));

    private static (int Box, int Slot) FirstFilled(long h)
    {
        var slots = Call(h, """{"op":"box","box":0}""")["slots"]!.AsArray();
        var s = slots.First(z => !z!["empty"]!.GetValue<bool>())!;
        return (0, s["slot"]!.GetValue<int>());
    }

    /// <summary>First empty slot in the first box at or after <paramref name="from"/> that has one.</summary>
    private static (int Box, int Slot) FirstEmpty(long h, int from)
    {
        int boxes = Call(h, """{"op":"summary"}""")["box_count"]!.GetValue<int>();
        for (int b = from; b < boxes; b++)
        {
            var e = Call(h, $$$"""{"op":"box","box":{{{b}}}}""")["slots"]!.AsArray()
                .FirstOrDefault(z => z!["empty"]!.GetValue<bool>());
            if (e is not null)
                return (b, e["slot"]!.GetValue<int>());
        }
        throw new InvalidOperationException("No empty slot.");
    }

    [Fact]
    public void DetailReportsSimpleModeFields()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, s) = FirstFilled(h);
            var d = Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            Assert.False(d["empty"]!.GetValue<bool>());
            Assert.Equal(4, d["moves"]!.AsArray().Count);
            Assert.Equal(6, d["ivs"]!.AsArray().Count);
            Assert.Equal(6, d["stats"]!.AsArray().Count);
            Assert.True(d["stats"]![0]!.GetValue<int>() > 0);
            Assert.False(string.IsNullOrEmpty(d["nature_name"]!.GetValue<string>()));
            Assert.StartsWith("b_", d["sprite"]!.GetValue<string>());
            // The shiny preview is the plain sprite with the shiny mark.
            if (d["is_egg"]!.GetValue<bool>() == false)
                Assert.Equal(d["sprite_fallback"]!.GetValue<string>() + "s", d["sprite_shiny"]!.GetValue<string>());
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void EditSurvivesSerializeAndReopen()
    {
        var h = Open(SunMoon);
        long h2 = 0;
        try
        {
            var (b, s) = FirstFilled(h);
            var at = $$$"""{"box":{{{b}}},"slot":{{{s}}}}""";
            var after = Call(h, $$$"""{"op":"set_pkm","at":{{{at}}},"changes":{"level":77,"nickname":"Silver","nature":3,"ivs":[31,31,31,31,31,31],"moves":[33,45,0,0]}}""");
            Assert.Equal(77, after["level"]!.GetValue<int>());

            var bytes = Serialize(h);
            Assert.NotEqual(SunMoon, bytes);
            h2 = Open(bytes);
            var d = Call(h2, $$$"""{"op":"get_pkm","at":{{{at}}}}""");
            Assert.Equal(77, d["level"]!.GetValue<int>());
            Assert.Equal("Silver", d["nickname"]!.GetValue<string>());
            Assert.Equal(3, d["nature"]!.GetValue<int>());
            Assert.All(d["ivs"]!.AsArray(), v => Assert.Equal(31, v!.GetValue<int>()));
            Assert.Equal(33, d["moves"]![0]!["id"]!.GetValue<int>());
            // The reopened save is still writable (checksums valid, round-trips).
            Assert.True(Call(h2, """{"op":"summary"}""")["capabilities"]!["edit"]!.GetValue<bool>());
        }
        finally { EngineApi.Close(h); EngineApi.Close(h2); }
    }

    [Fact]
    public void MoveSwapDeleteAndClipboard()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, s) = FirstFilled(h);
            var species = Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{b}}},"slot":{{{s}}}}}""")["species"]!.GetValue<int>();
            var (eb, empty) = FirstEmpty(h, 1);

            Call(h, $$$"""{"op":"move","from":{"box":{{{b}}},"slot":{{{s}}}},"to":{"box":{{{eb}}},"slot":{{{empty}}}}}""");
            Assert.True(Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{b}}},"slot":{{{s}}}}}""")["empty"]!.GetValue<bool>());
            Assert.Equal(species, Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{eb}}},"slot":{{{empty}}}}}""")["species"]!.GetValue<int>());

            var clip = Call(h, $$$"""{"op":"export_pkm","at":{"box":{{{eb}}},"slot":{{{empty}}}}}""")["data"]!.GetValue<string>();
            Call(h, $$$"""{"op":"import_pkm","at":{"box":{{{b}}},"slot":{{{s}}}},"data":"{{{clip}}}"}""");
            Assert.Equal(species, Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{b}}},"slot":{{{s}}}}}""")["species"]!.GetValue<int>());

            Call(h, $$$"""{"op":"delete","at":{"box":{{{eb}}},"slot":{{{empty}}}}}""");
            Assert.True(Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{eb}}},"slot":{{{empty}}}}}""")["empty"]!.GetValue<bool>());
            Assert.NotNull(Serialize(h));
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void PartyStaysPackedAndNeverEmpty()
    {
        var h = Open(SunMoon);
        try
        {
            int count = Call(h, """{"op":"summary"}""")["party_count"]!.GetValue<int>();
            Assert.True(count >= 1);
            // Move every party member but the last into box 2; the last must be refused.
            for (int i = 0; i < count - 1; i++)
            {
                var (tb, ts) = FirstEmpty(h, 0);
                Call(h, $$$"""{"op":"move","from":{"box":-1,"slot":0},"to":{"box":{{{tb}}},"slot":{{{ts}}}}}""");
            }
            var (lb, ls) = FirstEmpty(h, 0);
            var last = EngineApi.Call(h, $$$"""{"op":"move","from":{"box":-1,"slot":0},"to":{"box":{{{lb}}},"slot":{{{ls}}}}}""");
            Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(last));
            Assert.Equal(1, Call(h, """{"op":"summary"}""")["party_count"]!.GetValue<int>());
            // Moving a box Pokémon into an empty party slot appends it.
            var (b, s) = FirstFilled(h);
            Call(h, $$$"""{"op":"move","from":{"box":{{{b}}},"slot":{{{s}}}},"to":{"box":-1,"slot":5}}""");
            Assert.Equal(2, Call(h, """{"op":"summary"}""")["party_count"]!.GetValue<int>());
            Assert.False(Call(h, """{"op":"get_pkm","at":{"box":-1,"slot":1}}""")["empty"]!.GetValue<bool>());
            Assert.NotNull(Serialize(h));
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void BadRequestsUseStableCodes()
    {
        var h = Open(SunMoon);
        try
        {
            Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"get_pkm","at":{"box":99,"slot":0}}""")));
            Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"set_pkm","at":{"box":0,"slot":0}}""")));
            Assert.Equal(ErrorCode.InvalidRequest, ErrorCodeOf(EngineApi.Call(h, """{"op":"import_pkm","at":{"box":0,"slot":0},"data":"%%"}""")));
            var (b, s) = FirstFilled(h);
            Assert.Equal(ErrorCode.InvalidRequest,
                ErrorCodeOf(EngineApi.Call(h, $$$"""{"op":"set_pkm","at":{"box":{{{b}}},"slot":{{{s}}}},"changes":{"evs":[252,252,252,0,0,0]}}""")));
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void ReadOnlySaveRefusesEdits()
    {
        // A flipped byte inside box data breaks a checksum: the save opens read-only.
        var data = (byte[])SunMoon.Clone();
        data[0x4E00 + 0x100] ^= 0xFF;
        var h = Ok(EngineApi.Open(data, "pokemon", null))["handle"]!.GetValue<long>();
        try
        {
            Assert.False(Call(h, """{"op":"summary"}""")["capabilities"]!["edit"]!.GetValue<bool>());
            Assert.Equal(ErrorCode.NotAvailable, ErrorCodeOf(EngineApi.Call(h, """{"op":"delete","at":{"box":0,"slot":0}}""")));
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void ChoicesAreFilteredForTheGame()
    {
        var h = Open(SunMoon);
        try
        {
            var c = Call(h, """{"op":"choices"}""");
            Assert.True(c["species"]!.AsArray().Count >= 802);
            Assert.Equal(25, c["natures"]!.AsArray().Count);
            Assert.NotEmpty(c["moves"]!.AsArray());
            Assert.NotEmpty(c["items"]!.AsArray());
            // Colour coding: move 33 Tackle is Normal (0), 52 Ember is Fire (9).
            var mt = c["move_types"]!.AsArray();
            Assert.Equal(0, mt[33]!.GetValue<int>());
            Assert.Equal(9, mt[52]!.GetValue<int>());
            // Species picker metadata: Pikachu is Electric (12) from generation 1; Magearna is Steel/Fairy, gen 7.
            var si = c["species_info"]!.AsArray();
            Assert.Equal([12, 12, 1], si[25]!.AsArray().Select(n => n!.GetValue<int>()));
            Assert.Equal([8, 17, 7], si[801]!.AsArray().Select(n => n!.GetValue<int>()));
            Assert.Empty(si[0]!.AsArray());
            // Item picker categories: Sun/Moon's bag pockets. Potion (17) is Medicine; balls sit in Items there.
            var pouches = c["item_pouches"]!.AsArray().ToDictionary(
                e => e![0]!.GetValue<string>(),
                e => e![1]!.AsArray().Select(n => n!.GetValue<int>()).ToHashSet());
            Assert.Contains(17, pouches["Medicine"]);
            Assert.Contains(4, pouches["Items"]);
            Assert.Contains("ZCrystals", pouches.Keys);
            Assert.DoesNotContain("PCItems", pouches.Keys);
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void PartySlotsCarryHpAndDetailCarriesTypes()
    {
        var h = Open(SunMoon);
        try
        {
            var first = Call(h, """{"op":"party"}""")["slots"]!.AsArray().First(s => s!["empty"]!.GetValue<bool>() == false)!;
            Assert.True(first["hp_max"]!.GetValue<int>() > 0);
            Assert.InRange(first["hp"]!.GetValue<int>(), 0, first["hp_max"]!.GetValue<int>());
            var box = Call(h, """{"op":"box","box":0}""")["slots"]!.AsArray().First(s => s!["empty"]!.GetValue<bool>() == false)!;
            Assert.Null(box["hp"]);
            var at = new JsonObject { ["box"] = -1, ["slot"] = first["slot"]!.GetValue<int>() };
            var d = Call(h, new JsonObject { ["op"] = "get_pkm", ["at"] = at }.ToJsonString());
            Assert.NotEmpty(d["types"]!.AsArray());
            Assert.InRange(d["origin_generation"]!.GetValue<int>(), 1, 9);
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void GenderCanBeSetWithinTheSpeciesRatio()
    {
        var h = Open(SunMoon);
        try
        {
            // Pikachu (dual gender): both options offered, switching works.
            var at = new JsonObject { ["box"] = 0, ["slot"] = FirstFilled(h).Slot };
            Call(h, new JsonObject { ["op"] = "set_pkm", ["at"] = at.DeepClone(), ["changes"] = new JsonObject { ["species"] = 25 } }.ToJsonString());
            var d = Call(h, new JsonObject { ["op"] = "get_pkm", ["at"] = at.DeepClone() }.ToJsonString());
            Assert.Equal([0, 1], d["genders"]!.AsArray().Select(g => g!.GetValue<int>()));
            var other = 1 - d["gender"]!.GetValue<int>();
            d = Call(h, new JsonObject { ["op"] = "set_pkm", ["at"] = at.DeepClone(), ["changes"] = new JsonObject { ["gender"] = other } }.ToJsonString());
            Assert.Equal(other, d["gender"]!.GetValue<int>());

            // Changing to a female-only species fixes the gender; male is then refused.
            d = Call(h, new JsonObject { ["op"] = "set_pkm", ["at"] = at.DeepClone(), ["changes"] = new JsonObject { ["species"] = 29 } }.ToJsonString());
            Assert.Equal(1, d["gender"]!.GetValue<int>());
            Assert.Equal([1], d["genders"]!.AsArray().Select(g => g!.GetValue<int>()));
            var bad = EngineApi.Call(h, new JsonObject { ["op"] = "set_pkm", ["at"] = at.DeepClone(), ["changes"] = new JsonObject { ["gender"] = 0 } }.ToJsonString());
            Assert.Contains("invalid_request", bad);
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void CurrentHandlerCanBeSetAndCleared()
    {
        var h = Open(SunMoon);
        try
        {
            var at = new JsonObject { ["box"] = 0, ["slot"] = FirstFilled(h).Slot };
            string Set(string name) => Call(h, new JsonObject
            {
                ["op"] = "set_pkm", ["at"] = at.DeepClone(), ["changes"] = new JsonObject { ["ht_name"] = name },
            }.ToJsonString())["ht_name"]!.GetValue<string>();
            Assert.True(Call(h, new JsonObject { ["op"] = "get_pkm", ["at"] = at.DeepClone() }.ToJsonString())["has_handler"]!.GetValue<bool>());
            Assert.Equal("Kiri", Set("Kiri"));
            Assert.Equal("", Set(""));
        }
        finally { EngineApi.Close(h); }
    }

    [Fact]
    public void GenderChangeKeepsPidBasedShiny()
    {
        // Gen 3: gender and shininess both derive from the PID.
        var pk = new PK3 { Species = 25, CurrentLevel = 20, TID16 = 12345, SID16 = 54321, PID = 1, Version = GameVersion.E };
        pk.SetIsShiny(true);
        foreach (var g in new byte[] { 0, 1, 0 })
        {
            Goldpins.Engine.Modules.Pokemon.PokemonEdit.SetGenderKeepShiny(pk, g);
            Assert.Equal(g, pk.Gender);
            Assert.True(pk.IsShiny);
        }
    }

    /// <summary>
    /// Real saves from local folders (never committed; see fixtures/EXTERNAL_FIXTURES.md). Set
    /// GOLDPINS_REAL_SAVES to a folder of Pokémon saves; each must open writable, round-trip,
    /// accept an edit and reopen with it.
    /// </summary>
    [RealSavesFact]
    public void RealSavesRoundTripAndEdit()
    {
        var dir = Environment.GetEnvironmentVariable("GOLDPINS_REAL_SAVES");
        Assert.False(string.IsNullOrEmpty(dir) || !Directory.Exists(dir), "GOLDPINS_REAL_SAVES not set.");
        var files = Directory.GetFiles(dir).Where(f => f.EndsWith(".sav") || f.EndsWith(".srm")).Order().ToArray();
        Assert.NotEmpty(files);
        // Each save also runs inside the emulator container it would come in (SP-06): a DeSmuME footer for
        // 512 KB DS saves, an RTC footer for GB/GBA saves. The footer must survive an edit unchanged.
        var cases = files.Select(f => (f, File.ReadAllBytes(f), Footer: Array.Empty<byte>())).ToList();
        foreach (var (f, b, _) in cases.ToArray())
        {
            var footer = b.Length switch
            {
                0x80000 => DeSmuMEFooter(),
                0x8000 or 0x10000 or 0x20000 => Enumerable.Range(1, 0x10).Select(i => (byte)i).ToArray(),
                _ => [],
            };
            if (footer.Length != 0)
                cases.Add((f + (footer.Length == 0x7A ? " [dsv]" : " [rtc]"), [.. b, .. footer], footer));
        }
        foreach (var (f, bytes, tail) in cases)
        {
            output.WriteLine($"open {Path.GetFileName(f)} ({bytes.Length} bytes)");
            var opened = Ok(EngineApi.Open(bytes, "pokemon", null));
            var h = opened["handle"]!.GetValue<long>();
            long h2 = 0;
            try
            {
                var sum = opened["summary"]!;
                output.WriteLine($"{Path.GetFileName(f)}: {sum["save_type"]} edit={sum["capabilities"]!["edit"]} issues={sum["issues"]!.ToJsonString()}");
                if (!sum["capabilities"]!["edit"]!.GetValue<bool>())
                {
                    // Read-only types are tracked as known issues; gens 1-3 must remain writable.
                    Assert.True(sum["generation"]!.GetValue<int>() > 3, f);
                    var diff = Serialize(h).Select((b, i) => (b, i)).Where(z => z.b != bytes[z.i]).Select(z => z.i).ToArray();
                    output.WriteLine($"  read-only: {diff.Length} bytes differ, first 0x{diff.FirstOrDefault():X} last 0x{diff.LastOrDefault():X}");
                    continue;
                }
                Assert.Equal(bytes, Serialize(h));

                var party = Call(h, """{"op":"party"}""")["slots"]!.AsArray();
                Assert.NotEmpty(party);
                var lv = Call(h, """{"op":"get_pkm","at":{"box":-1,"slot":0}}""")["level"]!.GetValue<int>();
                var target = lv == 100 ? 99 : lv + 1;
                Call(h, $$$"""{"op":"set_pkm","at":{"box":-1,"slot":0},"changes":{"level":{{{target}}}}}""");
                var edited = Serialize(h);
                Assert.Equal(bytes.Length, edited.Length);
                Assert.Equal(tail, edited[^tail.Length..]);
                h2 = Open(edited);
                Assert.Equal(target, Call(h2, """{"op":"get_pkm","at":{"box":-1,"slot":0}}""")["level"]!.GetValue<int>());
            }
            finally { EngineApi.Close(h); EngineApi.Close(h2); }
        }
    }

    private static byte[] DeSmuMEFooter()
    {
        var f = new byte[0x7A];
        "|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:"u8.CopyTo(f);
        "|-DESMUME SAVE-|"u8.CopyTo(f.AsSpan(f.Length - 16));
        return f;
    }

    [Fact]
    public void Gen3Chinese_NicknameAndBoxName_RoundTrip()
    {
        var raw = new byte[0x20000];
        raw[6] = 0xFF;
        raw[7] = 0xFF;
        for (int i = 0; i < 14; i++)
        {
            int off = i * 0x1000;
            System.Buffers.Binary.BinaryPrimitives.WriteUInt16LittleEndian(raw.AsSpan(off + 0xFF4), (ushort)i);
            System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(raw.AsSpan(off + 0xFF8), 0x08012025);
            System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(raw.AsSpan(off + 0xFFC), 1);
        }
        var sav = new PKHeX.Core.SAV3E(raw);
        var pk = new PKHeX.Core.PK3
        {
            Species = 255, // Torchic
            CurrentLevel = 6,
            Language = (int)PKHeX.Core.LanguageID.English,
            IsNicknamed = true,
        };
        ReadOnlySpan<byte> torchicChs = [0x05, 0x7D, 0x10, 0x9A, 0x05, 0x91, 0xFF, 0xFF, 0xFF, 0xFF];
        torchicChs.CopyTo(pk.NicknameTrash);
        sav.SetBoxSlotAtIndex(pk, 0, 0);

        var h = Open(sav.Write().ToArray());
        long h2 = 0;
        try
        {
            var slot = Call(h, """{"op":"get_pkm","at":{"box":0,"slot":0}}""");
            Assert.Equal("火稚鸡", slot["nickname"]!.GetValue<string>());

            Call(h, """{"op":"set_pkm","at":{"box":0,"slot":0},"changes":{"nickname":"木守宫"}}""");
            Call(h, """{"op":"set_box_name","box":0,"name":"火系盒"}""");

            var saved = Serialize(h);
            h2 = Open(saved);
            Assert.Equal("木守宫", Call(h2, """{"op":"get_pkm","at":{"box":0,"slot":0}}""")["nickname"]!.GetValue<string>());
            Assert.Equal("火系盒", Call(h2, """{"op":"box","box":0}""")["name"]!.GetValue<string>());
        }
        finally { EngineApi.Close(h); EngineApi.Close(h2); }
    }
}
