// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;
using Xunit.Abstractions;

namespace Goldpins.Engine.Tests;

/// <summary>
/// K-31: editor actions and files, per-species Pokédex detail, the Pokémon library and box export.
/// </summary>
[Collection(EngineLanguage.Name)]
public class MoreEditorsTests(ITestOutputHelper output)
{
    private static readonly GameVersion[] Blank =
    [
        GameVersion.Pt, GameVersion.HG, GameVersion.D, GameVersion.B, GameVersion.B2, GameVersion.X, GameVersion.OR,
        GameVersion.SN, GameVersion.US,
#if GOLDPINS_SWITCH
        GameVersion.GP, GameVersion.SW, GameVersion.BD, GameVersion.PLA, GameVersion.SL, GameVersion.ZA,
#endif
    ];

    private static IEnumerable<(string Name, byte[] Data)> External()
    {
        foreach (var (path, _, _, writable) in ExternalSaveTests.Manifest)
        {
            if (writable && Fixtures.External(path) is { } data)
                yield return (path, data);
        }
    }

    private static IEnumerable<JsonObject> Sections(JsonNode form) => form["sections"]!.AsArray().Select(s => s!.AsObject());

    /// <summary>Every action runs, every file exports and takes its own bytes back, on blank upstream saves.</summary>
    [Fact]
    public void BlankSaveActionsAndFilesWork()
    {
        var seen = new HashSet<string>();
        foreach (var v in Blank)
        {
            var sav = BlankSaveFile.Get(v);
            var editors = new SaveEditors(sav);
            foreach (var e in editors.List()["editors"]!.AsArray())
            {
                var id = e!["id"]!.GetValue<string>();
                ExerciseEditor(editors, id, $"blank {v}", seen);
            }
        }
        output.WriteLine($"editors with actions or files: {string.Join(", ", seen.Order())}");
        foreach (var expected in new[] { "global_link4", "unity_tower", "dlc5", "chatter" })
            Assert.Contains(expected, seen);
#if GOLDPINS_SWITCH
        Assert.Contains("battle_trainers", seen);
#endif
    }

    private void ExerciseEditor(SaveEditors editors, string id, string name, HashSet<string> seen)
    {
        var form = editors.Get(id);
        var actions = (form["actions"]?.AsArray() ?? []).Concat(Sections(form).SelectMany(s => s["actions"]?.AsArray() ?? []))
            .Select(a => a!["id"]!.GetValue<string>()).ToList();
        var files = Sections(form).SelectMany(s => s["files"]?.AsArray() ?? []).Select(f => f!.AsObject()).ToList();
        if (actions.Count == 0 && files.Count == 0)
            return;
        seen.Add(id);
        // Large lists (battle pass moves, one action per pass) are sampled.
        foreach (var a in actions.Take(12))
            editors.Act(id, a);
        foreach (var f in files)
        {
            var fid = f["id"]!.GetValue<string>();
            var exported = editors.ExportFile(id, fid);
            var bytes = Convert.FromBase64String(exported["data"]!.GetValue<string>());
            Assert.NotEmpty(bytes);
            if (f["readonly"] is null)
            {
                // Importing may mark content as present (footers, checksums); a second import must change nothing more.
                editors.ImportFile(id, fid, bytes);
                var once = Convert.FromBase64String(editors.ExportFile(id, fid)["data"]!.GetValue<string>());
                editors.ImportFile(id, fid, once);
                var twice = Convert.FromBase64String(editors.ExportFile(id, fid)["data"]!.GetValue<string>());
                Assert.True(once.AsSpan().SequenceEqual(twice), $"{name} {id} {fid}: file keeps changing when imported");
                Assert.Equal(bytes.Length, once.Length);
            }
            if (exported["rgba"] is { } rgba)
            {
                var px = Convert.FromBase64String(rgba.GetValue<string>());
                Assert.Equal(exported["width"]!.GetValue<int>() * exported["height"]!.GetValue<int>() * 4, px.Length);
                editors.ImportImage(id, fid, px, exported["width"]!.GetValue<int>(), exported["height"]!.GetValue<int>());
                var back = Convert.FromBase64String(editors.ExportFile(id, fid)["rgba"]!.GetValue<string>());
                Assert.True(px.AsSpan().SequenceEqual(back), $"{name} {id} {fid}: picture changed after importing itself");
            }
        }
    }

    /// <summary>On real saves: actions and file round trips leave a save that writes and reopens.</summary>
    [Fact]
    public void RealSaveActionsKeepTheSaveWritable()
    {
        var count = 0;
        foreach (var (name, data) in External())
        {
            var h = Fixtures.Open(data);
            var list = Fixtures.Ok(EngineApi.Call(h, """{"op":"list_editors"}"""))["editors"]!.AsArray();
            foreach (var e in list)
            {
                var id = e!["id"]!.GetValue<string>();
                if (id.StartsWith("block:", StringComparison.Ordinal))
                    continue;
                var form = Fixtures.Ok(EngineApi.Call(h, new JsonObject { ["op"] = "get_editor", ["id"] = id }.ToJsonString()));
                var acts = Sections(form).SelectMany(s => s["actions"]?.AsArray() ?? []).Concat(form["actions"]?.AsArray() ?? [])
                    .Select(a => a!["id"]!.GetValue<string>()).Where(a => !a.EndsWith(".delete", StringComparison.Ordinal)).Take(4);
                foreach (var a in acts)
                {
                    Fixtures.Ok(EngineApi.Call(h, new JsonObject { ["op"] = "editor_action", ["id"] = id, ["action"] = a }.ToJsonString()));
                    count++;
                }
            }
            var bytes = Fixtures.Serialize(h);
            EngineApi.Close(h);
            var h2 = Fixtures.Open(bytes);
            EngineApi.Close(h2);
        }
        output.WriteLine($"actions run on real saves: {count}");
    }

    [Fact]
    public void ChatterRecordingRoundTripsThroughWav()
    {
        var pcm = new byte[IChatter.SIZE_PCM];
        new Random(4).NextBytes(pcm);
        var wav = ChatterAudio.ToWav(pcm);
        Assert.Equal(44 + (IChatter.SIZE_PCM * 2), wav.Length);
        Assert.Equal(pcm, ChatterAudio.FromWav(wav));
        Assert.Throws<EngineException>(() => ChatterAudio.FromWav([1, 2, 3]));
    }

    private static readonly ushort[] DexSpecies = [1, 25, 133, 201, 386, 412, 479, 493, 550, 649, 666, 676, 718, 720, 745, 800, 849, 890, 899, 902, 1000, 1017];

    /// <summary>Every species form reads, accepts its values back, and keeps a changed flag.</summary>
    [Fact]
    public void PokedexDetailReadsWritesAndKeepsAFlag()
    {
        foreach (var v in Blank)
        {
            var sav = BlankSaveFile.Get(v);
            var dex = new PokedexDetail(sav);
            Assert.True(dex.Supported, $"{v}");
            var done = 0;
            foreach (var sp in DexSpecies.Where(s => s <= sav.MaxSpeciesID))
            {
                var form = dex.Get(sp);
                var fields = Sections(form).SelectMany(s => s["fields"]!.AsArray()).Select(f => f!.AsObject()).ToList();
                var writable = fields.Where(f => f["readonly"] is null).ToList();
                var same = new JsonObject();
                foreach (var f in writable)
                    same[f["key"]!.GetValue<string>()] = f["value"]?.DeepClone();
                dex.Set(sp, same);
                if (writable.FirstOrDefault(f => f["kind"]!.GetValue<string>() == "bool" && f["value"]?.GetValue<bool>() == false) is { } b)
                {
                    var key = b["key"]!.GetValue<string>();
                    var after = dex.Set(sp, new JsonObject { [key] = true });
                    var got = Sections(after).SelectMany(s => s["fields"]!.AsArray()).First(f => f!["key"]!.GetValue<string>() == key)!["value"]!;
                    Assert.True(got.GetValue<bool>(), $"{v} #{sp} {key}");
                }
                // Blank Legends: Arceus saves lack the research rank block the report reads.
                foreach (var a in Sections(form).SelectMany(s => s["actions"]?.AsArray() ?? []).Select(a => a!["id"]!.GetValue<string>()).Where(a => a != "report"))
                    dex.Act(sp, a);
                done++;
            }
            output.WriteLine($"{v}: {done} species");
        }
    }

    /// <summary>Real saves: a detail edit survives saving and reopening.</summary>
    [Fact]
    public void PokedexDetailEditSurvivesReopen()
    {
        foreach (var (name, data) in External())
        {
            var h = Fixtures.Open(data);
            if (!Fixtures.Ok(EngineApi.Call(h, """{"op":"has_dex_detail"}"""))["supported"]!.GetValue<bool>())
            {
                EngineApi.Close(h);
                continue;
            }
            const int sp = 25;
            var form = Fixtures.Ok(EngineApi.Call(h, $$"""{"op":"get_dex_detail","species":{{sp}}}"""));
            var target = Sections(form).SelectMany(s => s["fields"]!.AsArray()).Select(f => f!.AsObject())
                .FirstOrDefault(f => f["readonly"] is null && f["kind"]!.GetValue<string>() == "bool" && f["key"]!.GetValue<string>().StartsWith("lang", StringComparison.Ordinal));
            if (target is null)
            {
                EngineApi.Close(h);
                continue;
            }
            var key = target["key"]!.GetValue<string>();
            var want = !target["value"]!.GetValue<bool>();
            Fixtures.Ok(EngineApi.Call(h, new JsonObject
            {
                ["op"] = "set_dex_detail", ["species"] = sp, ["changes"] = new JsonObject { [key] = want },
            }.ToJsonString()));
            var bytes = Fixtures.Serialize(h);
            EngineApi.Close(h);
            var h2 = Fixtures.Open(bytes);
            var back = Fixtures.Ok(EngineApi.Call(h2, $$"""{"op":"get_dex_detail","species":{{sp}}}"""));
            var got = Sections(back).SelectMany(s => s["fields"]!.AsArray()).First(f => f!["key"]!.GetValue<string>() == key)!["value"]!.GetValue<bool>();
            Assert.Equal(want, got);
            EngineApi.Close(h2);
            output.WriteLine($"{name}: {key} kept");
        }
    }

    [Fact]
    public void LibraryGathersSearchesAndCopiesIntoTheSave()
    {
        var h = Fixtures.Open(Fixtures.SunMoon);
        // Export one Pokémon as a file, then feed the library that file and the whole save.
        var party = Fixtures.Ok(EngineApi.Call(h, """{"op":"party"}"""));
        var first = party["slots"]!.AsArray().First(s => s!["species"]?.GetValue<int>() > 0)!;
        var file = Fixtures.Ok(EngineApi.Call(h, new JsonObject { ["op"] = "export_pkm_file", ["at"] = new JsonObject { ["box"] = -1, ["slot"] = first["slot"]!.GetValue<int>() } }.ToJsonString()));
        var read = Fixtures.Ok(EngineApi.Call(h, new JsonObject
        {
            ["op"] = "library_read",
            ["files"] = new JsonArray(
                new JsonObject { ["name"] = "one.pk7", ["data"] = file["data"]!.GetValue<string>() },
                new JsonObject { ["name"] = "SM.main", ["data"] = Convert.ToBase64String(Fixtures.SunMoon) },
                new JsonObject { ["name"] = "junk.txt", ["data"] = Convert.ToBase64String("hello"u8.ToArray()) }),
        }.ToJsonString()));
        var list = read["items"]!.AsArray();
        Assert.True(list.Count > 1);
        Assert.Equal(1, read["skipped"]!.GetValue<int>());
        // The exported file and its party slot in the save are the same Pokémon: listed once.
        Assert.Single(list, i => i!["source"]!.GetValue<string>() == "one.pk7");
        Assert.DoesNotContain(list, i => i!["source"]!.GetValue<string>() == "SM.main" && i["where"]!.GetValue<string>() == $"P{first["slot"]!.GetValue<int>() + 1}");
        Assert.All(list, i => Assert.True(i!["compatible"]!.GetValue<bool>()));

        var took = Fixtures.Ok(EngineApi.Call(h, new JsonObject { ["op"] = "library_take", ["data"] = list[0]!["data"]!.GetValue<string>() }.ToJsonString()));
        var at = took["at"]!;
        var box = Fixtures.Ok(EngineApi.Call(h, $$"""{"op":"box","box":{{at["box"]!.GetValue<int>()}}}"""));
        Assert.Equal(list[0]!["species"]!.GetValue<int>(), box["slots"]!.AsArray()[at["slot"]!.GetValue<int>()]!["species"]!.GetValue<int>());
        // A save reopened from its bytes takes the Pokémon too (the app keeps the list, not the engine).
        var h2 = Fixtures.Open(Fixtures.Serialize(h));
        Fixtures.Ok(EngineApi.Call(h2, new JsonObject { ["op"] = "library_take", ["data"] = list[1]!["data"]!.GetValue<string>() }.ToJsonString()));
        EngineApi.Close(h2);
        EngineApi.Close(h);
    }

    [Fact]
    public void ExportBoxesWritesOneFilePerOccupiedSlot()
    {
        var h = Fixtures.Open(Fixtures.SunMoon);
        var boxes = JsonNode.Parse(EngineApi.Call(h, """{"op":"box_names"}"""))!["result"]!.AsArray().Count;
        var occupied = 0;
        for (var b = 0; b < boxes; b++)
            occupied += Fixtures.Ok(EngineApi.Call(h, $$"""{"op":"box","box":{{b}}}"""))["slots"]!.AsArray().Count(s => s!["species"]?.GetValue<int>() > 0);
        var all = Fixtures.Ok(EngineApi.Call(h, """{"op":"export_boxes"}"""));
        Assert.Equal(occupied, all["count"]!.GetValue<int>());
        foreach (var f in all["files"]!.AsArray())
        {
            var data = Convert.FromBase64String(f!["data"]!.GetValue<string>());
            Assert.NotNull(EntityFormat.GetFromBytes(data));
            Assert.Contains('/', f["name"]!.GetValue<string>());
        }
        var one = Fixtures.Ok(EngineApi.Call(h, """{"op":"export_boxes","box":0}"""));
        Assert.True(one["count"]!.GetValue<int>() <= occupied);
        EngineApi.Close(h);
    }
}
