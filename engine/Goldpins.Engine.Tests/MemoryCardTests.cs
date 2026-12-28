// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Tests;

/// <summary>K-24: whole GameCube memory cards with one or several Pokémon saves.</summary>
public class MemoryCardTests
{
    private static byte[]? Card(params string[] gcis)
    {
        var builder = new GcCardBuilder();
        foreach (var g in gcis)
        {
            var data = Fixtures.External(g);
            if (data is null)
                return null;
            builder.Add(data);
        }
        return builder.Build();
    }

    [Fact]
    public void CardWithoutPokemonSaveIsNotIdentifiedAndCannotOpen()
    {
        var card = new GcCardBuilder().Build();
        var candidates = Fixtures.Ok(EngineApi.Identify(card, null)).AsArray();
        Assert.DoesNotContain(candidates, c => c!["module"]!.GetValue<string>() == "pokemon");
        Assert.Equal(ErrorCode.UnsupportedSave, Fixtures.ErrorCodeOf(EngineApi.Open(card, "pokemon", null)));
    }

    [ExternalFixtureFact("gc/xd-us.gci")]
    public void DamagedCardIsCorrupt()
    {
        var card = Card("gc/xd-us.gci")!;
        Assert.NotNull(card);
        card[0x10] ^= 0xFF; // header checksum no longer matches
        Assert.Equal(ErrorCode.CorruptSave, Fixtures.ErrorCodeOf(EngineApi.Open(card, "pokemon", null)));
    }

    [ExternalFixtureFact("gc/xd-us.gci")]
    public void SingleSaveCardOpensWithoutChoosing()
    {
        var card = Card("gc/xd-us.gci")!;
        Assert.NotNull(card);
        var candidates = Fixtures.Ok(EngineApi.Identify(card, null)).AsArray();
        var pokemon = candidates.Where(c => c!["module"]!.GetValue<string>() == "pokemon").ToList();
        Assert.Single(pokemon);
        Assert.Equal("xd", pokemon[0]!["entry"]!.GetValue<string>());

        var opened = Fixtures.Ok(EngineApi.Open(card, "pokemon", null));
        var summary = opened["summary"]!;
        Assert.Equal("SAV3XD", summary["save_type"]!.GetValue<string>());
        Assert.Equal("memory_card", summary["container"]!.GetValue<string>());
        Assert.True(summary["capabilities"]!["edit"]!.GetValue<bool>());
        var handle = opened["handle"]!.GetValue<long>();
        Assert.Equal(card, Fixtures.Serialize(handle));
        EngineApi.Close(handle);
    }

    [ExternalFixtureFact("gc/colosseum-us.gci", "gc/xd-us.gci", "gc/box-rs-eur.gci")]
    public void MultiSaveCardNeedsEntryAndEditsTouchOnlyThatSave()
    {
        var card = Card("gc/colosseum-us.gci", "gc/xd-us.gci", "gc/box-rs-eur.gci")!;
        Assert.NotNull(card);

        var entries = Fixtures.Ok(EngineApi.Identify(card, null)).AsArray()
            .Where(c => c!["module"]!.GetValue<string>() == "pokemon")
            .Select(c => (Entry: c!["entry"]!.GetValue<string>(), Game: c["game"]!.GetValue<string>()))
            .ToList();
        Assert.Equal([("colosseum", "COLO"), ("xd", "XD"), ("rsbox", "RSBOX")], entries);
        // Titles are display names, not version codes.
        var titles = Fixtures.Ok(EngineApi.Identify(card, null)).AsArray()
            .Where(c => c!["module"]!.GetValue<string>() == "pokemon")
            .Select(c => c!["title"]!.GetValue<string>()).ToList();
        Assert.DoesNotContain("COLO", titles);
        Assert.DoesNotContain("RSBOX", titles);
        Assert.Equal(3, titles.Distinct().Count());

        Assert.Equal(ErrorCode.MultipleSaves, Fixtures.ErrorCodeOf(EngineApi.Open(card, "pokemon", null)));
        Assert.Equal(ErrorCode.InvalidRequest,
            Fixtures.ErrorCodeOf(EngineApi.Open(card, "pokemon", """{"entry":"stadium"}""")));

        foreach (var (entry, game) in entries)
        {
            var hints = new JsonObject { ["entry"] = entry }.ToJsonString();
            var opened = Fixtures.Ok(EngineApi.Open(card, "pokemon", hints));
            Assert.Equal(game, opened["summary"]!["game"]!.GetValue<string>());
            Assert.Equal(entry, opened["summary"]!["entry"]!.GetValue<string>());
            var handle = opened["handle"]!.GetValue<long>();
            Assert.Equal(card, Fixtures.Serialize(handle));

            ExternalSaveTests.EditAndReopen($"card/{entry}", handle, hints);
            var edited = Fixtures.Serialize(handle);
            EngineApi.Close(handle);

            // Card size, system blocks (header, directories, block maps) and the other games are untouched.
            Assert.Equal(card.Length, edited.Length);
            Assert.Equal(card.AsSpan(0, 5 * 0x2000).ToArray(), edited.AsSpan(0, 5 * 0x2000).ToArray());
            int changedBlocks = 0;
            for (int b = 5; b < card.Length / 0x2000; b++)
            {
                if (!card.AsSpan(b * 0x2000, 0x2000).SequenceEqual(edited.AsSpan(b * 0x2000, 0x2000)))
                    changedBlocks++;
            }
            Assert.True(changedBlocks > 0);
            foreach (var (other, otherGame) in entries.Where(e => e.Entry != entry))
            {
                var oh = new JsonObject { ["entry"] = other }.ToJsonString();
                var a = Fixtures.Ok(EngineApi.Open(card, "pokemon", oh));
                var b2 = Fixtures.Ok(EngineApi.Open(edited, "pokemon", oh));
                var ha = a["handle"]!.GetValue<long>();
                var hb = b2["handle"]!.GetValue<long>();
                Assert.Equal(otherGame, b2["summary"]!["game"]!.GetValue<string>());
                Assert.True(JsonNode.DeepEquals(
                    ExternalSaveTests.Stable(Fixtures.Ok(EngineApi.Call(ha, """{"op":"box","box":0}"""))),
                    ExternalSaveTests.Stable(Fixtures.Ok(EngineApi.Call(hb, """{"op":"box","box":0}""")))));
                EngineApi.Close(ha);
                EngineApi.Close(hb);
            }
        }
    }
}
