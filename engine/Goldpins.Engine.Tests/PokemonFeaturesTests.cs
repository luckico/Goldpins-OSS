// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;
using static Goldpins.Engine.Tests.Fixtures;

namespace Goldpins.Engine.Tests;

/// <summary>Tests for SP-07 (Legality), SP-08 (Trainer & Save Data), and SP-09 (Tools, Batch, Encounters, Gifts).</summary>
public class PokemonFeaturesTests
{
    private static JsonNode Call(long h, string json) => Ok(EngineApi.Call(h, json));

    private static (int Box, int Slot) FirstFilled(long h)
    {
        var slots = Call(h, """{"op":"box","box":0}""")["slots"]!.AsArray();
        var s = slots.First(z => !z!["empty"]!.GetValue<bool>())!;
        return (0, s["slot"]!.GetValue<int>());
    }

    private static (int Box, int Slot) FirstEmpty(long h)
    {
        int boxes = Call(h, """{"op":"summary"}""")["box_count"]!.GetValue<int>();
        for (int b = 0; b < boxes; b++)
        {
            var e = Call(h, $$$"""{"op":"box","box":{{{b}}}}""")["slots"]!.AsArray()
                .FirstOrDefault(z => z!["empty"]!.GetValue<bool>());
            if (e is not null)
                return (b, e["slot"]!.GetValue<int>());
        }
        throw new InvalidOperationException("No empty slot.");
    }

    // ---- SP-07: Legality ----

    [Fact]
    public void LegalityCheckAndFixWorkAndLocalize()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, s) = FirstFilled(h);
            var box = Call(h, $$$"""{"op":"box","box":{{{b}}}}""");
            var slot = box["slots"]!.AsArray()[s]!;
            Assert.NotNull(slot["is_legal"]);

            // Give an illegal move (Judgment = 449) to trigger an invalid legality check.
            Call(h, $$$"""{"op":"set_pkm","at":{"box":{{{b}}},"slot":{{{s}}}},"changes":{"moves":[449,0,0,0]}}""");

            Ok(EngineApi.SetLanguage("en"));
            var enReport = Call(h, $$$"""{"op":"check_legality","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            Assert.False(enReport["valid"]!.GetValue<bool>());
            Assert.NotEmpty(enReport["items"]!.AsArray());
            Assert.False(string.IsNullOrWhiteSpace(enReport["report"]!.GetValue<string>()));

            Ok(EngineApi.SetLanguage("zh"));
            var zhReport = Call(h, $$$"""{"op":"check_legality","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            Assert.False(zhReport["valid"]!.GetValue<bool>());
            Assert.NotEqual(enReport["report"]!.GetValue<string>(), zhReport["report"]!.GetValue<string>());
            Ok(EngineApi.SetLanguage("en"));

            // Fix legality (with regenerate fallback enabled so even edge-case fixtures legalize cleanly).
            var fixedRes = Call(h, $$$"""{"op":"fix_legality","at":{"box":{{{b}}},"slot":{{{s}}}},"regenerate":true}""");
            Assert.True(fixedRes["fixed"]!.GetValue<bool>());
            Assert.True(fixedRes["valid"]!.GetValue<bool>());

            // Serialized save still reopens cleanly.
            var bytes = Serialize(h);
            Assert.NotEmpty(bytes);
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    // ---- SP-08: Trainer, Bag, Pokédex, Misc ----

    [Fact]
    public void TrainerBagPokedexAndMiscRoundTrip()
    {
        var h = Open(SunMoon);
        try
        {
            // Trainer
            var tr = Call(h, """{"op":"get_trainer"}""");
            Assert.False(string.IsNullOrWhiteSpace(tr["name"]!.GetValue<string>()));
            // Gen 7 has no gym badges, so no badge images.
            Assert.Empty(tr["badge_images"]!.AsArray());
            var updatedTr = Call(h, """{"op":"set_trainer","changes":{"name":"Goldpin","money":123456,"played_hours":42,"played_minutes":15,"played_seconds":30}}""");
            Assert.Equal("Goldpin", updatedTr["name"]!.GetValue<string>());
            Assert.Equal(123456L, updatedTr["money"]!.GetValue<long>());
            Assert.Equal(42, updatedTr["played_hours"]!.GetValue<int>());

            // Bag
            var bag = Call(h, """{"op":"get_bag"}""");
            Assert.True(bag["has_bag"]!.GetValue<bool>());
            var pouches = bag["pouches"]!.AsArray();
            Assert.NotEmpty(pouches);
            var firstValid = pouches[0]!["valid_items"]!.AsArray()[0]!.AsArray()[0]!.GetValue<int>();
            var bagAfter = Call(h, $$$"""{"op":"set_bag_pouch","pouch":0,"items":[{"id":{{{firstValid}}},"count":25}]}""");
            var pouch0Items = bagAfter["pouches"]!.AsArray()[0]!["items"]!.AsArray();
            Assert.Contains(pouch0Items, it => it!["id"]!.GetValue<int>() == firstValid && it["count"]!.GetValue<int>() == 25);

            // Pokédex
            var dex = Call(h, """{"op":"get_pokedex"}""");
            Assert.True(dex["has_pokedex"]!.GetValue<bool>());
            var dexEntry = Call(h, """{"op":"set_pokedex_entry","species":25,"seen":true,"caught":true}""");
            Assert.True(dexEntry["seen"]!.GetValue<bool>());
            Assert.True(dexEntry["caught"]!.GetValue<bool>());
            var batchAll = Call(h, """{"op":"pokedex_batch","action":"caught_all"}""");
            Assert.True(batchAll["caught_count"]!.GetValue<int>() > 0);

            // Misc (Box renaming)
            var misc = Call(h, """{"op":"get_misc"}""");
            if (misc["can_rename_boxes"]!.GetValue<bool>())
            {
                var renamed = Call(h, """{"op":"set_box_name","box":0,"name":"TeamA"}""");
                Assert.Equal("TeamA", renamed["name"]!.GetValue<string>());
            }

            // Serialize and reopen to verify persistence.
            var bytes = Serialize(h);
            var h2 = Open(bytes);
            try
            {
                var tr2 = Call(h2, """{"op":"get_trainer"}""");
                Assert.Equal("Goldpin", tr2["name"]!.GetValue<string>());
                Assert.Equal(123456L, tr2["money"]!.GetValue<long>());
            }
            finally
            {
                EngineApi.Close(h2);
            }
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    // ---- SP-09: File Import/Export, Cross-Gen Conversion, Showdown, Batch, Encounters, Gifts ----

    [Fact]
    public void PkmFileAndCrossGenConversionWork()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, s) = FirstFilled(h);
            var exported = Call(h, $$$"""{"op":"export_pkm_file","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            var dataB64 = exported["data"]!.GetValue<string>();
            Assert.False(string.IsNullOrWhiteSpace(dataB64));
            Assert.EndsWith(".pk7", exported["file_name"]!.GetValue<string>(), StringComparison.OrdinalIgnoreCase);

            var origDetail = Call(h, $$$"""{"op":"get_pkm","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            var (eb, es) = FirstEmpty(h);
            var imported = Call(h, $$$"""{"op":"import_pkm_file","at":{"box":{{{eb}}},"slot":{{{es}}}},"data":"{{{dataB64}}}"}""");
            Assert.Equal(origDetail["species"]!.GetValue<int>(), imported["detail"]!["species"]!.GetValue<int>());

            // Cross-gen conversion: synthesize a Gen 3 PK3 Pikachu and import into Gen 7 Sun/Moon.
            var pk3 = new PK3
            {
                Species = 25,
                CurrentLevel = 20,
                OriginalTrainerName = "Red",
                TID16 = 12345,
                Version = GameVersion.E,
                Language = (int)LanguageID.English,
                Move1 = 84, // Thunder Shock
            };
            pk3.RefreshChecksum();
            var pk3B64 = Convert.ToBase64String(pk3.Data.ToArray());

            var convRes = Call(h, $$$"""{"op":"import_pkm_file","at":{"box":{{{eb}}},"slot":{{{es}}}},"data":"{{{pk3B64}}}"}""");
            Assert.True(convRes["converted"]!.GetValue<bool>());
            Assert.Equal(25, convRes["detail"]!["species"]!.GetValue<int>());
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void ShowdownBatchEncountersAndGiftsWork()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, s) = FirstFilled(h);
            var sd = Call(h, $$$"""{"op":"export_showdown","at":{"box":{{{b}}},"slot":{{{s}}}}}""");
            var text = sd["text"]!.GetValue<string>();
            Assert.False(string.IsNullOrWhiteSpace(text));

            var (eb, es) = FirstEmpty(h);
            var imp = Call(h, $$$"""{"op":"import_showdown","at":{"box":{{{eb}}},"slot":{{{es}}}},"text":{{{JsonValue.Create("Pikachu @ Light Ball\nLevel: 50\nTimid Nature\nEVs: 252 SpA / 4 SpD / 252 Spe\n- Thunderbolt\n- Volt Switch\n- Grass Knot\n- Protect")!.ToJsonString()}}}}""");
            Assert.Equal(25, imp["detail"]!["species"]!.GetValue<int>());
            Assert.Equal(50, imp["detail"]!["level"]!.GetValue<int>());

            // Encounter search & generate
            var encs = Call(h, """{"op":"search_encounters","species":25,"limit":10}""");
            Assert.NotEmpty(encs["encounters"]!.AsArray());
            var encDetail = Call(h, """{"op":"encounter_detail","species":25,"encounter_index":0}""");
            Assert.Equal(6, encDetail["base_stats"]!.AsArray().Count);
            Assert.NotEmpty(encDetail["moves"]!.AsArray());
            Assert.NotEmpty(encDetail["types"]!.AsArray());
            var gen = Call(h, """{"op":"generate_encounter","species":25,"encounter_index":0}""");
            Assert.Equal(25, gen["detail"]!["species"]!.GetValue<int>());
            Assert.True(gen["legality"]!["valid"]!.GetValue<bool>());

            // Batch edit & box sort
            var batch = Call(h, """{"op":"batch_edit","scope":"box","box":0,"action":"max_ivs"}""");
            Assert.True(batch["modified"]!.GetValue<int>() > 0);
            var sorted = Call(h, """{"op":"batch_edit","scope":"box","box":0,"action":"sort_box","sort_by":"species"}""");
            Assert.True(sorted["modified"]!.GetValue<int>() > 0);

            // Mystery Gifts
            var gifts = Call(h, """{"op":"get_mystery_gifts"}""");
            Assert.True(gifts["supported"]!.GetValue<bool>());
            Assert.True(gifts["max_count"]!.GetValue<int>() > 0);
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Fact]
    public void CreatePokemonInEmptySlot_PopulatesSlotAndMarksDirty()
    {
        var h = Open(SunMoon);
        try
        {
            var (b, emptySlot) = FirstEmpty(h);

            var res = Call(h, $$$"""{"op":"create_pokemon","species":25,"at":{"box":{{{b}}},"slot":{{{emptySlot}}}},"shiny":true}""");
            Assert.Equal(25, res["detail"]!["species"]!.GetValue<int>());
            Assert.True(res["detail"]!["is_shiny"]!.GetValue<bool>());

            var afterBox = Call(h, $$$"""{"op":"box","box":{{{b}}}}""");
            var created = afterBox["slots"]!.AsArray()[emptySlot]!;
            Assert.False(created["empty"]!.GetValue<bool>());
            Assert.Equal(25, created["species"]!.GetValue<int>());
            Assert.True(created["is_shiny"]!.GetValue<bool>());
            Assert.True(res["detail"]!["level"]!.GetValue<int>() >= 1);
        }
        finally
        {
            EngineApi.Close(h);
        }
    }

    [Theory]
    [InlineData(GameVersion.RD)]
    [InlineData(GameVersion.YW)]
    [InlineData(GameVersion.GD)]
    [InlineData(GameVersion.C)]
    [InlineData(GameVersion.R)]
    [InlineData(GameVersion.E)]
    [InlineData(GameVersion.FR)]
    [InlineData(GameVersion.D)]
    [InlineData(GameVersion.Pt)]
    [InlineData(GameVersion.HG)]
    [InlineData(GameVersion.B)]
    [InlineData(GameVersion.W2)]
    [InlineData(GameVersion.X)]
    [InlineData(GameVersion.OR)]
    [InlineData(GameVersion.SN)]
    [InlineData(GameVersion.US)]
#if GOLDPINS_SWITCH
    [InlineData(GameVersion.GP)]
    [InlineData(GameVersion.SW)]
    [InlineData(GameVersion.BD)]
    [InlineData(GameVersion.PLA)]
    [InlineData(GameVersion.SL)]
    [InlineData(GameVersion.ZA)]
#endif
    public void PokedexEntryAndBatchActuallyMutateFlagsAcrossGenerations(GameVersion version)
    {
        var sav = BlankSaveFile.Get(version);
        var data = new Goldpins.Engine.Modules.Pokemon.PokemonSaveData(sav);

        var initial = data.GetPokedex();
        var initialEntries = initial["entries"]!.AsArray();
        Assert.NotEmpty(initialEntries);
        var firstSpecies = initialEntries[0]!["species"]!.GetValue<int>();

        // Toggle first in-dex species: none -> seen -> caught -> seen -> none
        var s1 = data.SetPokedexEntry(firstSpecies, seen: true, caught: false);
        Assert.True(s1["seen"]!.GetValue<bool>(), $"{version}: SetPokedexEntry seen");
        Assert.False(s1["caught"]!.GetValue<bool>(), $"{version}: SetPokedexEntry !caught");
        Assert.Equal(1, s1["seen_count"]!.GetValue<int>());
        Assert.Equal(0, s1["caught_count"]!.GetValue<int>());

        var c1 = data.SetPokedexEntry(firstSpecies, seen: true, caught: true);
        Assert.True(c1["seen"]!.GetValue<bool>(), $"{version}: SetPokedexEntry caught->seen");
        Assert.True(c1["caught"]!.GetValue<bool>(), $"{version}: SetPokedexEntry caught");
        Assert.Equal(1, c1["caught_count"]!.GetValue<int>());

        var u1 = data.SetPokedexEntry(firstSpecies, seen: false, caught: false);
        Assert.False(u1["seen"]!.GetValue<bool>(), $"{version}: SetPokedexEntry clear seen");
        Assert.False(u1["caught"]!.GetValue<bool>(), $"{version}: SetPokedexEntry clear caught");
        Assert.Equal(0, u1["seen_count"]!.GetValue<int>());

        // Batch operations: seen_all -> caught_all -> clear_all
        var seenAll = data.PokedexBatch("seen_all");
        Assert.Equal(initialEntries.Count, seenAll["seen_count"]!.GetValue<int>());
        Assert.Equal(0, seenAll["caught_count"]!.GetValue<int>());

        var caughtAll = data.PokedexBatch("caught_all");
        var caughtCount = caughtAll["caught_count"]!.GetValue<int>();
        Assert.Equal(initialEntries.Count, caughtCount);

        var dexAfterCaught = data.GetPokedex();
        var entriesAfterCaught = dexAfterCaught["entries"]!.AsArray();
        Assert.All(entriesAfterCaught, e =>
        {
            Assert.True(e!["seen"]!.GetValue<bool>(), $"{version}: #{e["species"]} not seen after caught_all");
            Assert.True(e["caught"]!.GetValue<bool>(), $"{version}: #{e["species"]} not caught after caught_all");
        });

        var cleared = data.PokedexBatch("clear_all");
        Assert.Equal(0, cleared["seen_count"]!.GetValue<int>());
        Assert.Equal(0, cleared["caught_count"]!.GetValue<int>());

        var dexAfterClear = data.GetPokedex();
        Assert.All(dexAfterClear["entries"]!.AsArray(), e =>
        {
            Assert.False(e!["seen"]!.GetValue<bool>(), $"{version}: #{e["species"]} still seen after clear_all");
            Assert.False(e["caught"]!.GetValue<bool>(), $"{version}: #{e["species"]} still caught after clear_all");
        });
    }
}
