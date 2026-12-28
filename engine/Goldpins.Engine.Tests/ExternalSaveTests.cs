// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Xunit.Abstractions;

namespace Goldpins.Engine.Tests;

/// <summary>
/// SP-06 / K-23: real saves of generations 6–9, GameCube, spin-offs and storage games.
/// Each must open as the expected type; an unmodified save must serialize byte-identically; writable types must
/// survive an edit (move a Pokémon) and reopen with the edit and every other box unchanged.
/// </summary>
public class ExternalSaveTests(ITestOutputHelper output)
{
    public static readonly (string Path, string SaveType, string Game, bool Writable)[] Manifest =
    [
        ("gen6/x.main", "SAV6XY", "X", true),
        ("gen6/or.main", "SAV6AO", "OR", true),
        ("gen6/as.main", "SAV6AO", "AS", true),
        ("gen7/sun.main", "SAV7SM", "SN", true),
        ("gen7/moon.main", "SAV7SM", "MN", true),
        ("gen7/ultrasun.main", "SAV7USUM", "US", true),
        ("gen7/ultramoon.main", "SAV7USUM", "UM", true),
#if GOLDPINS_SWITCH
        ("gen7b/letsgo-pikachu.bin", "SAV7b", "GP", true),
        ("gen7b/letsgo-eevee.bin", "SAV7b", "GE", true),
        ("gen8/openhome-sword.main", "SAV8SWSH", "SW", true),
        ("gen8/shield.main", "SAV8SWSH", "SH", true),
        ("gen8/bdsp.bin", "SAV8BS", "BD", true),
        ("gen8/legends-arceus.main", "SAV8LA", "PLA", true),
        ("gen9/scarlet.main", "SAV9SV", "SL", true),
        ("gen9/violet.main", "SAV9SV", "VL", true),
        ("gen9/legends-za.main", "SAV9ZA", "ZA", true),
#endif
        ("gc/colosseum-us.gci", "SAV3Colosseum", "COLO", true),
        ("gc/colosseum-jp.gci", "SAV3Colosseum", "COLO", true),
        ("gc/colosseum-pal.gci", "SAV3Colosseum", "COLO", true),
        ("gc/xd-us.gci", "SAV3XD", "XD", true),
        ("gc/box-rs-eur.gci", "SAV3RSBox", "RSBOX", true),
        ("spinoff/battle-revolution-us.PbrSaveData", "SAV4BR", "BATREV", true),
        // Upstream rewrites every registered team on write, so Stadium saves stay read-only (K-27).
        ("spinoff/stadium-gs.fla", "SAV2Stadium", "Stadium2", false),
        ("storage/ranch.savedata.bin", "SAV4Ranch", "DP", true),
    ];

    [AttributeUsage(AttributeTargets.Method)]
    private sealed class ExternalManifestFactAttribute : FactAttribute
    {
        public ExternalManifestFactAttribute()
        {
            if (Fixtures.RequireExternalSaves)
                return;
            if (!Manifest.Any(m => Fixtures.HasExternal(m.Path)))
                Skip = $"External save fixtures not found (0 of {Manifest.Length}). Set GOLDPINS_TEST_SAVES; see fixtures/EXTERNAL_FIXTURES.md.";
        }
    }

    [ExternalManifestFact]
    public void RealSavesOpenRoundTripAndKeepEdits()
    {
        int checkedCount = 0;
        var missing = new List<string>();
        foreach (var (path, saveType, game, writable) in Manifest)
        {
            var data = Fixtures.External(path);
            if (data is null)
            {
                missing.Add(path);
                output.WriteLine($"skip {path} (not present)");
                continue;
            }
            Check(path, data, saveType, game, writable);
            checkedCount++;
        }
        output.WriteLine($"checked {checkedCount} of {Manifest.Length}");
        Assert.True(checkedCount > 0, $"External save gate ran 0 of {Manifest.Length} fixtures.");
        if (Fixtures.RequireExternalSaves)
            Assert.Empty(missing);
    }

    private void Check(string path, byte[] data, string saveType, string game, bool writable)
    {
        var hints = new JsonObject { ["file_name"] = Path.GetFileName(path) }.ToJsonString();
        var opened = Fixtures.Ok(EngineApi.Open(data, "pokemon", hints));
        var handle = opened["handle"]!.GetValue<long>();
        var summary = opened["summary"]!;
        Assert.True(saveType == summary["save_type"]!.GetValue<string>(), $"{path}: {summary["save_type"]}");
        Assert.Equal(game, summary["game"]!.GetValue<string>());
        Assert.True(writable == summary["capabilities"]!["edit"]!.GetValue<bool>(), $"{path}: edit");
        Assert.Equal(data, Fixtures.Serialize(handle));

        if (writable)
            EditAndReopen(path, handle, hints);
        EngineApi.Close(handle);
        output.WriteLine($"ok {path} {saveType}");
    }

    /// <summary>Box contents without display names, which follow the engine language other tests may switch.</summary>
    internal static JsonNode Stable(JsonNode box)
    {
        var copy = box.DeepClone();
        foreach (var s in copy["slots"]!.AsArray())
            s!.AsObject().Remove("species_name");
        return copy;
    }

    internal static void EditAndReopen(string path, long handle, string hints)
    {
        var boxes = Fixtures.Ok(EngineApi.Call(handle, """{"op":"box_names"}""")).AsArray().Count;
        var before = new List<JsonNode>();
        for (int b = 0; b < boxes; b++)
            before.Add(Fixtures.Ok(EngineApi.Call(handle, $$"""{"op":"box","box":{{b}}}""")));

        // First unlocked occupied slot and first unlocked empty slot, anywhere in the boxes.
        (int Box, int Slot)? from = null, to = null;
        for (int b = 0; b < boxes && (from is null || to is null); b++)
        {
            foreach (var s in before[b]["slots"]!.AsArray())
            {
                if (s!["locked"]?.GetValue<bool>() == true)
                    continue;
                var slot = s["slot"]!.GetValue<int>();
                if (s["empty"]!.GetValue<bool>()) to ??= (b, slot);
                else from ??= (b, slot);
            }
        }
        Assert.True(from is not null && to is not null, $"{path}: no slot pair to move");
        var species = before[from.Value.Box]["slots"]![from.Value.Slot]!["species"]!.GetValue<int>();

        var move = new JsonObject
        {
            ["op"] = "move",
            ["from"] = new JsonObject { ["box"] = from.Value.Box, ["slot"] = from.Value.Slot },
            ["to"] = new JsonObject { ["box"] = to.Value.Box, ["slot"] = to.Value.Slot },
        };
        Fixtures.Ok(EngineApi.Call(handle, move.ToJsonString()));
        var edited = Fixtures.Serialize(handle);

        var again = Fixtures.Ok(EngineApi.Open(edited, "pokemon", hints))["handle"]!.GetValue<long>();
        try
        {
            for (int b = 0; b < boxes; b++)
            {
                var box = Fixtures.Ok(EngineApi.Call(again, $$"""{"op":"box","box":{{b}}}"""));
                if (b != from.Value.Box && b != to.Value.Box)
                {
                    Assert.True(JsonNode.DeepEquals(Stable(before[b]), Stable(box)), $"{path}: box {b} changed");
                    continue;
                }
                var slots = box["slots"]!.AsArray();
                if (b == to.Value.Box)
                    Assert.Equal(species, slots[to.Value.Slot]!["species"]!.GetValue<int>());
                if (b == from.Value.Box)
                    Assert.True(slots[from.Value.Slot]!["empty"]!.GetValue<bool>(), $"{path}: source not empty");
            }
        }
        finally
        {
            EngineApi.Close(again);
        }
    }
}
