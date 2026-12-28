// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using Goldpins.Engine.Modules.Pokemon;

namespace Goldpins.Engine.Tests;

public class RoundTripTests
{
    [Theory]
    [InlineData(0xF700 + 0x12004, true)]            // box-changed flags, first partition
    [InlineData(0xF700 + 0x12310 - 1, true)]        // storage checksum
    [InlineData(0x40000 + 0xF700 + 0x12007, true)]  // second partition
    [InlineData(0xF700 + 0x12008, false)]           // box names: not allowed
    [InlineData(0x100, false)]
    public void HgssAllowsOnlyBoxChangedFlags(int offset, bool expected)
    {
        var original = new byte[0x80000];
        var written = (byte[])original.Clone();
        written[offset] = 0xFF;
        Assert.Equal(expected, RoundTrip.Matches(new SAV4HGSS(), original, written));
    }

    [Fact]
    public void OtherTypesAllowNothing()
    {
        var original = new byte[0x80000];
        var written = (byte[])original.Clone();
        written[0xF700 + 0x12004] = 0xFF;
        Assert.False(RoundTrip.Matches(new SAV4Pt(), original, written));
        Assert.False(RoundTrip.Matches(new SAV4HGSS(), original, written[..^1]));
    }

    [Theory]
    [InlineData(GameVersion.YW, 1, true, true, false, false)]
    [InlineData(GameVersion.C, 2, true, true, false, true)]
    [InlineData(GameVersion.E, 3, true, true, true, true)]
    [InlineData(GameVersion.FR, 3, true, true, true, true)]
    [InlineData(GameVersion.CXD, 3, true, true, true, true)]
    [InlineData(GameVersion.RSBOX, 3, false, true, true, true)]
    [InlineData(GameVersion.Pt, 4, true, true, true, true)]
    [InlineData(GameVersion.HG, 4, true, true, true, true)]
    [InlineData(GameVersion.BATREV, 4, true, true, true, true)]
    [InlineData(GameVersion.B2, 5, true, true, true, true)]
    [InlineData(GameVersion.OR, 6, true, true, true, true)]
    [InlineData(GameVersion.UM, 7, true, true, true, true)]
#if GOLDPINS_SWITCH
    [InlineData(GameVersion.GP, 7, false, true, true, false)]
    [InlineData(GameVersion.SW, 8, true, true, true, true)]
    [InlineData(GameVersion.BD, 8, true, true, true, true)]
    [InlineData(GameVersion.PLA, 8, true, true, true, false)]
    [InlineData(GameVersion.SL, 9, true, true, true, true)]
    [InlineData(GameVersion.ZA, 9, true, true, true, true)]
#endif
    public void AllSaveTypesSummaryBrowseAndDetailSucceed(
        GameVersion version, int gen, bool hasParty, bool hasBox, bool hasNature, bool hasHeldItem)
    {
        SaveFile sav = version == GameVersion.RSBOX ? new SAV3RSBox() : BlankSaveFile.Get(version);
        using var session = new PokemonSession(sav, sav.Data.ToArray());

        var summary = session.Summary();
        Assert.Equal((byte)gen, summary["generation"]!.GetValue<byte>());
        Assert.Equal(hasParty, summary["has_party"]!.GetValue<bool>());
        Assert.Equal(hasBox, summary["has_box"]!.GetValue<bool>());
        Assert.Equal(hasNature, summary["has_nature"]!.GetValue<bool>());
        Assert.Equal(hasHeldItem, summary["has_held_item"]!.GetValue<bool>());

        var names = session.Call(new JsonObject { ["op"] = "box_names" }).AsArray();
        Assert.Equal(sav.BoxCount, names.Count);

        var box = session.Call(new JsonObject { ["op"] = "box", ["box"] = 0 });
        Assert.Equal(hasBox ? sav.BoxSlotCount : 0, box["slots"]!.AsArray().Count);

        var party = session.Call(new JsonObject { ["op"] = "party" });
        Assert.NotNull(party["slots"]);

        var choices = session.Call(new JsonObject { ["op"] = "choices" });
        Assert.NotEmpty(choices["species"]!.AsArray());
        Assert.NotEmpty(choices["moves"]!.AsArray());
        Assert.NotNull(choices["balls"]);
        Assert.NotNull(choices["abilities"]);

        // Place a valid starter Pokémon in box 0 slot 0 (on exportable saves or blank saves with box buffers).
        if (sav.State.Exportable || sav.Data.Length > 0)
        {
            var pk = sav.BlankPKM;
            pk.Species = 25;
            pk.CurrentLevel = 50;
            sav.SetBoxSlotAtIndex(pk, 0, 0);
            var detail = session.Call(new JsonObject
            {
                ["op"] = "get_pkm",
                ["at"] = new JsonObject { ["box"] = 0, ["slot"] = 0 },
            });
            Assert.False(detail["empty"]!.GetValue<bool>());
            Assert.Equal((ushort)25, detail["species"]!.GetValue<ushort>());
            Assert.Equal(hasNature, detail["has_nature"]!.GetValue<bool>());
            Assert.Equal(hasHeldItem, detail["has_held_item"]!.GetValue<bool>());
            Assert.Equal(6, detail["stats"]!.AsArray().Count);
        }
    }
}
