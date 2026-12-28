// SPDX-License-Identifier: GPL-3.0-or-later
using System.IO.Compression;
using System.Text;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Tests;

[Collection(EngineLanguage.Name)]
public class PkmCollectionTests
{
#if GOLDPINS_SWITCH
    private static readonly bool Switch = true;
#else
    private static readonly bool Switch = false;
#endif

    private static byte[] MakePkmBytes(GameVersion version, ushort species, byte level = 15, bool party = false)
    {
        var pk = BlankSaveFile.Get(version).BlankPKM;
        pk.Species = species;
        pk.Version = version;
        pk.CurrentLevel = level;
        pk.OriginalTrainerName = "RED";
        pk.RefreshChecksum();
        if (party && pk.SIZE_PARTY != pk.SIZE_STORED)
        {
            pk.ForcePartyData();
            var buf = new byte[pk.SIZE_PARTY];
            pk.WriteDecryptedDataParty(buf);
            return buf;
        }
        var stored = new byte[pk.SIZE_STORED];
        pk.WriteDecryptedDataStored(stored);
        return stored;
    }

    private static byte[] MakeZip(params (string Name, byte[] Data)[] entries)
    {
        using var ms = new MemoryStream();
        using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, leaveOpen: true))
        {
            foreach (var (name, data) in entries)
            {
                var e = zip.CreateEntry(name, CompressionLevel.NoCompression);
                using var s = e.Open();
                s.Write(data, 0, data.Length);
            }
        }
        return ms.ToArray();
    }

    [Theory]
    [InlineData(GameVersion.E, false)]
    [InlineData(GameVersion.E, true)]
    [InlineData(GameVersion.US, false)]
    [InlineData(GameVersion.US, true)]
    public void SinglePkmRoundTripsAndEditsInSameGeneration(GameVersion version, bool partySize)
    {
        var raw = MakePkmBytes(version, 25, level: 20, party: partySize);
        var candidates = Fixtures.Ok(EngineApi.Identify(raw, null)).AsArray();
        Assert.Contains(candidates, c => c!["module"]!.GetValue<string>() == "pokemon" && c["reason"]!.GetValue<string>() == "pkm");

        var opened = Fixtures.Ok(EngineApi.Open(raw, "pokemon", """{"file_name":"pikachu.pk"}"""));
        var handle = opened["handle"]!.GetValue<long>();
        try
        {
            var summary = opened["summary"]!.AsObject();
            Assert.Equal("pkm", summary["session_kind"]!.GetValue<string>());
            Assert.False(summary["has_box"]!.GetValue<bool>());

            // Unmodified: exact byte-for-byte round-trip.
            Fixtures.Ok(EngineApi.Serialize(handle, out var untouched));
            Assert.Equal(raw, untouched);

            // Edit level and verify serialized output preserves original size and updates level.
            var detail = Fixtures.Ok(EngineApi.Call(handle, """{"op":"set_pkm","at":{"box":0,"slot":0},"changes":{"level":50}}"""));
            Assert.Equal(50, detail["level"]!.GetValue<int>());

            Fixtures.Ok(EngineApi.Serialize(handle, out var updated));
            Assert.NotNull(updated);
            Assert.Equal(raw.Length, updated!.Length);
            Assert.NotEqual(raw, updated);

            // Reopen serialized file and verify level persisted.
            var reopened = Fixtures.Ok(EngineApi.Open(updated, "pokemon", null));
            var h2 = reopened["handle"]!.GetValue<long>();
            try
            {
                var d2 = Fixtures.Ok(EngineApi.Call(h2, """{"op":"get_pkm","at":{"box":0,"slot":0}}"""));
                Assert.Equal(50, d2["level"]!.GetValue<int>());
                Assert.Equal(25, d2["species"]!.GetValue<int>());
            }
            finally { EngineApi.Close(h2); }
        }
        finally { EngineApi.Close(handle); }
    }

    [Fact]
    public void SinglePkmRejectsCrossGenImportFile()
    {
        var pk3 = MakePkmBytes(GameVersion.E, 25);
        var pk7 = MakePkmBytes(GameVersion.US, 1);
        var handle = Fixtures.Ok(EngineApi.Open(pk3, "pokemon", null))["handle"]!.GetValue<long>();
        try
        {
            var req = new JsonObject
            {
                ["op"] = "import_pkm_file",
                ["at"] = new JsonObject { ["box"] = 0, ["slot"] = 0 },
                ["data"] = Convert.ToBase64String(pk7),
            };
            var res = EngineApi.Call(handle, req.ToJsonString());
            Assert.Equal(ErrorCode.UnsupportedSave, Fixtures.ErrorCodeOf(res));
        }
        finally { EngineApi.Close(handle); }
    }

    [Fact]
    public void ZipBundleSupportsMixedGenerationsBatchEditDeleteAndPreservesNonPkm()
    {
        var pk3 = MakePkmBytes(GameVersion.E, 25, level: 10);
        var pk7 = MakePkmBytes(GameVersion.US, 133, level: 12);
        var readme = Encoding.UTF8.GetBytes("keep me");
        var zip = MakeZip(
            ("box1/01_pikachu.pk3", pk3),
            ("box1/02_eevee.pk7", pk7),
            ("readme.txt", readme));

        var candidates = Fixtures.Ok(EngineApi.Identify(zip, null)).AsArray();
        Assert.Contains(candidates, c => c!["module"]!.GetValue<string>() == "pokemon" && c["reason"]!.GetValue<string>() == "pkm_bundle");

        var opened = Fixtures.Ok(EngineApi.Open(zip, "pokemon", null));
        var handle = opened["handle"]!.GetValue<long>();
        try
        {
            var summary = opened["summary"]!.AsObject();
            Assert.Equal("pkm_bundle", summary["session_kind"]!.GetValue<string>());
            Assert.True(summary["has_box"]!.GetValue<bool>());
            Assert.Equal(2, summary["pkm_count"]!.GetValue<int>());

            // Per-slot choices match each Pokémon's own generation.
            var c0 = Fixtures.Ok(EngineApi.Call(handle, """{"op":"choices","at":{"box":0,"slot":0}}"""))["species"]!.AsArray();
            var c1 = Fixtures.Ok(EngineApi.Call(handle, """{"op":"choices","at":{"box":0,"slot":1}}"""))["species"]!.AsArray();
            Assert.True(c1.Count > c0.Count);

            // Batch edit level across all entries.
            var batch = Fixtures.Ok(EngineApi.Call(handle, """{"op":"batch_edit","scope":"all","action":"set_level","level":42}"""));
            Assert.Equal(2, batch["matched"]!.GetValue<int>());
            Assert.Equal(2, batch["modified"]!.GetValue<int>());

            // Delete second entry.
            Fixtures.Ok(EngineApi.Call(handle, """{"op":"delete","at":{"box":0,"slot":1}}"""));

            // Serialize ZIP: readme preserved, eevee removed, pikachu updated to level 42.
            Fixtures.Ok(EngineApi.Serialize(handle, out var outZip));
            Assert.NotNull(outZip);
            using var ms = new MemoryStream(outZip!);
            using var za = new ZipArchive(ms, ZipArchiveMode.Read);
            Assert.Equal(2, za.Entries.Count);
            Assert.Null(za.GetEntry("box1/02_eevee.pk7"));

            var readmeEntry = za.GetEntry("readme.txt");
            Assert.NotNull(readmeEntry);
            using (var rs = readmeEntry!.Open())
            using (var rms = new MemoryStream())
            {
                rs.CopyTo(rms);
                Assert.Equal(readme, rms.ToArray());
            }

            var pkmEntry = za.GetEntry("box1/01_pikachu.pk3");
            Assert.NotNull(pkmEntry);
            using var ps = pkmEntry!.Open();
            using var pms = new MemoryStream();
            ps.CopyTo(pms);
            var parsed = EntityFormat.GetFromBytes(pms.ToArray());
            Assert.NotNull(parsed);
            Assert.Equal(42, parsed!.CurrentLevel);
            Assert.Equal(3, parsed.Format);
        }
        finally { EngineApi.Close(handle); }
    }

    [Fact]
    public void NonPokemonZipIsNotIdentifiedAsPokemon()
    {
        var zip = MakeZip(("notes.txt", Encoding.UTF8.GetBytes("hello world")));
        var candidates = Fixtures.Ok(EngineApi.Identify(zip, null)).AsArray();
        Assert.DoesNotContain(candidates, c => c!["module"]!.GetValue<string>() == "pokemon");
    }

    [Fact]
    public void SwitchPkmAndZipFollowEditionRules()
    {
        var pk9 = MakePkmBytes(GameVersion.SL, 25, level: 25);
        var singleOpen = EngineApi.Open(pk9, "pokemon", null);
        if (Switch)
            EngineApi.Close(Fixtures.Ok(singleOpen)["handle"]!.GetValue<long>());
        else
            Assert.Equal(ErrorCode.UnsupportedSave, Fixtures.ErrorCodeOf(singleOpen));

        var mixedZip = MakeZip(("a.pk3", MakePkmBytes(GameVersion.E, 25)), ("b.pk9", pk9));
        var opened = Fixtures.Ok(EngineApi.Open(mixedZip, "pokemon", null));
        var handle = opened["handle"]!.GetValue<long>();
        try
        {
            var summary = opened["summary"]!.AsObject();
            Assert.Equal(Switch ? 2 : 1, summary["pkm_count"]!.GetValue<int>());
            Assert.Equal(Switch ? 0 : 1, summary["skipped_count"]!.GetValue<int>());
        }
        finally { EngineApi.Close(handle); }
    }

    [Fact]
    public void BatchImportIntoSaveBoxHandlesMultipleFilesZipAndStartSlot()
    {
        var handle = Fixtures.Ok(EngineApi.Open(Fixtures.SunMoon, "pokemon", null))["handle"]!.GetValue<long>();
        try
        {
            // Clear 3 slots in box 1 (slots 2, 3, 4) so they are empty targets.
            Fixtures.Ok(EngineApi.Call(handle, """{"op":"delete","at":{"box":1,"slot":2}}"""));
            Fixtures.Ok(EngineApi.Call(handle, """{"op":"delete","at":{"box":1,"slot":3}}"""));
            Fixtures.Ok(EngineApi.Call(handle, """{"op":"delete","at":{"box":1,"slot":4}}"""));

            var pk3 = MakePkmBytes(GameVersion.E, 25, level: 20);
            var pk7 = MakePkmBytes(GameVersion.SN, 133, level: 30);
            var zip = MakeZip(("a.pk3", pk3), ("b.pk7", pk7), ("note.txt", Encoding.UTF8.GetBytes("ignore")));

            var req = new JsonObject
            {
                ["op"] = "import_pkm_batch",
                ["box"] = 1,
                ["start_slot"] = 2,
                ["files"] = new JsonArray(
                    new JsonObject { ["name"] = "pack.zip", ["data"] = Convert.ToBase64String(zip) },
                    new JsonObject { ["name"] = "extra.pk7", ["data"] = Convert.ToBase64String(MakePkmBytes(GameVersion.SN, 1, level: 5)) }),
            };
            var res = Fixtures.Ok(EngineApi.Call(handle, req.ToJsonString()));
            Assert.Equal(3, res["imported"]!.GetValue<int>());
            Assert.Equal(1, res["skipped"]!.GetValue<int>());
            Assert.Equal(1, res["converted"]!.GetValue<int>());
            Assert.False(res["box_full"]!.GetValue<bool>());

            // Placed into box 1 starting at slot 2, 3, 4.
            var d2 = Fixtures.Ok(EngineApi.Call(handle, """{"op":"get_pkm","at":{"box":1,"slot":2}}"""));
            var d3 = Fixtures.Ok(EngineApi.Call(handle, """{"op":"get_pkm","at":{"box":1,"slot":3}}"""));
            var d4 = Fixtures.Ok(EngineApi.Call(handle, """{"op":"get_pkm","at":{"box":1,"slot":4}}"""));
            Assert.Equal(25, d2["species"]!.GetValue<int>());
            Assert.Equal(133, d3["species"]!.GetValue<int>());
            Assert.Equal(1, d4["species"]!.GetValue<int>());
        }
        finally { EngineApi.Close(handle); }
    }
}
