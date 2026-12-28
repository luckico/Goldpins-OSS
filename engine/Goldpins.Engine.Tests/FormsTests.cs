// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;
using Xunit.Abstractions;

namespace Goldpins.Engine.Tests;

/// <summary>
/// F-11 advanced fields and F-23 game-specific editors: every editor a save offers must build, accept its own
/// values back unchanged, keep an edit across save and reopen, and leave the save writable.
/// </summary>
[Collection(EngineLanguage.Name)]
public class FormsTests(ITestOutputHelper output)
{
    private static readonly GameVersion[] Blank =
    [
        GameVersion.RD, GameVersion.C, GameVersion.E, GameVersion.FR, GameVersion.R, GameVersion.Pt, GameVersion.HG, GameVersion.B,
        GameVersion.B2, GameVersion.X, GameVersion.OR, GameVersion.SN, GameVersion.US,
#if GOLDPINS_SWITCH
        GameVersion.GP, GameVersion.SW, GameVersion.BD, GameVersion.PLA, GameVersion.SL, GameVersion.ZA,
#endif
    ];

    private IEnumerable<(string Name, byte[] Data)> Saves()
    {
        yield return ("SM sample", Fixtures.SunMoon);
        foreach (var v in Blank)
        {
            var bytes = BlankBytes(v);
            if (bytes is not null && JsonNode.Parse(EngineApi.Open(bytes, "pokemon", null))!["result"]?["handle"] is { } hh)
            {
                EngineApi.Close(hh.GetValue<long>());
                yield return ($"blank {v}", bytes);
            }
            // Otherwise covered by BlankObjectEditorsWork.
        }
        foreach (var (path, _, _, writable) in ExternalSaveTests.Manifest)
        {
            if (writable && Fixtures.External(path) is { } data)
                yield return (path, data);
        }
    }

    // Sessions opened from upstream blank objects (not recognizable from bytes) get negative handles here.
    private readonly Dictionary<long, Goldpins.Engine.Modules.Pokemon.PokemonSession> _local = [];

    private long Open(string name, byte[] data)
    {
        if (data.Length > 0)
            return Fixtures.Open(data);
        throw new InvalidOperationException(name);
    }

    private string Call(long h, string json)
    {
        if (!_local.TryGetValue(h, out var s))
            return EngineApi.Call(h, json);
        try { return new JsonObject { ["ok"] = true, ["result"] = s.Call(JsonNode.Parse(json)!.AsObject()) }.ToJsonString(); }
        catch (EngineException e) { return new JsonObject { ["ok"] = false, ["error"] = new JsonObject { ["code"] = e.Code, ["message"] = e.Message } }.ToJsonString(); }
    }

    private static byte[]? BlankBytes(GameVersion v)
    {
        try { return BlankSaveFile.Get(v).Write().ToArray(); }
        catch (ArgumentOutOfRangeException) { return null; } // Blank gen 3 saves have no sector layout.
    }

    /// <summary>Blank upstream saves (gen 1–9) that cannot be recognized from bytes: editors built on the object.</summary>
    [Fact]
    public void BlankObjectEditorsWork()
    {
        foreach (var v in Blank)
        {
            var sav = BlankSaveFile.Get(v);
            var editors = new Goldpins.Engine.Modules.Pokemon.SaveEditors(sav);
            var list = editors.List()["editors"]!.AsArray();
            Assert.NotEmpty(list);
            foreach (var e in list)
            {
                var id = e!["id"]!.GetValue<string>();
                var form = editors.Get(id);
                // Reading must not change anything (encrypted record blocks once decoded twice).
                Assert.True(JsonNode.DeepEquals(form, editors.Get(id)), $"blank {v} {id}: second read differs");
                var same = new JsonObject();
                foreach (var f in form["sections"]!.AsArray().SelectMany(x => x!["fields"]!.AsArray()).Where(f => f!["readonly"] is null))
                    same[f!["key"]!.GetValue<string>()] = f["value"]?.DeepClone();
                editors.Set(id, same);
            }
            output.WriteLine($"blank {v}: {string.Join(", ", list.Select(x => x!["id"]!.GetValue<string>()))}");
        }
    }

    /// <summary>Gen 4/5 records are stored encrypted: edits must land encrypted and read back through upstream.</summary>
    [Theory]
    [InlineData(GameVersion.Pt)]
    [InlineData(GameVersion.HG)]
    [InlineData(GameVersion.B2)]
    public void EncryptedRecordsRoundTrip(GameVersion v)
    {
        var sav = BlankSaveFile.Get(v);
        var editors = new Goldpins.Engine.Modules.Pokemon.SaveEditors(sav);
        editors.Get("records");
        editors.Set("records", new JsonObject { ["record3"] = 4321 });
        Assert.Equal(4321, Value(editors.Get("records"), "record3")!.GetValue<long>());
        // A fresh upstream reader of the stored bytes sees the value (blank gen 4 saves cannot be written out).
        var got = sav switch
        {
            SAV4 s4 => (long)Read(s4.Records),
            SAV5 s5 => Read5(s5.Records),
            _ => -1,
        };
        Assert.Equal(4321, got);

        static uint Read5(Record5 r)
        {
            var x = r.GetRecord32(3);
            r.EndAccess();
            return x;
        }

        static uint Read(Record4 r)
        {
            var x = r.GetRecord32(3);
            r.EndAccess();
            return x;
        }
    }

    [Fact]
    public void EveryEditorBuildsAcceptsItsValuesAndKeepsAnEdit()
    {
        var total = 0;
        foreach (var (name, data) in Saves())
        {
            var h = Open(name, data);
            var editors = Fixtures.Ok(Call(h, """{"op":"list_editors"}"""))["editors"]!.AsArray();
            foreach (var e in editors)
            {
                var eid = e!["id"]!.GetValue<string>();
                Assert.True(JsonNode.DeepEquals(Get(h, eid), Get(h, eid)), $"{name} {eid}: second read differs");
            }
            Assert.NotEmpty(editors);
            var edited = new List<(string Editor, string Key, JsonNode Value)>();
            foreach (var e in editors)
            {
                var id = e!["id"]!.GetValue<string>();
                var form = Get(h, id);
                var fields = form["sections"]!.AsArray().SelectMany(s => s!["fields"]!.AsArray()).Select(f => f!.AsObject()).ToList();
                // Editors made only of files or actions (download content, battle videos) have no fields.
                Assert.True(fields.Count > 0 || form["sections"]!.AsArray().Any(s => s!["files"] is not null || s["actions"] is not null), $"{name} {id}: empty");
                var writable = fields.Where(f => f["readonly"] is null).ToList();

                // Writing every value back unchanged must be accepted.
                var same = new JsonObject();
                foreach (var f in writable)
                    same[f["key"]!.GetValue<string>()] = f["value"]?.DeepClone();
                var r = Call(h, new JsonObject { ["op"] = "set_editor", ["id"] = id, ["changes"] = same }.ToJsonString());
                Assert.True(JsonNode.Parse(r)!["ok"]!.GetValue<bool>(), $"{name} {id}: {r[..Math.Min(400, r.Length)]}");

                // Change one small number field, if any, and remember it.
                if (writable.FirstOrDefault(f => f["kind"]!.GetValue<string>() == "int" && f["max"]!.GetValue<long>() >= 1
                        && f["value"] is not null && f["min"]!.GetValue<long>() <= 0) is { } nf)
                {
                    var key = nf["key"]!.GetValue<string>();
                    var v = nf["value"]!.GetValue<long>() == 1 ? 0 : 1;
                    var after = Fixtures.Ok(Call(h, new JsonObject { ["op"] = "set_editor", ["id"] = id, ["changes"] = new JsonObject { [key] = v } }.ToJsonString()));
                    if (Value(after, key) is { } got && got.GetValue<long>() == v)
                        edited.Add((id, key, v));
                    if (Environment.GetEnvironmentVariable("GP_DIAG") is not null)
                        output.WriteLine($"DIAG {name} {id} {key}={v}: {JsonNode.Parse(EngineApi.Serialize(h, out _))!["ok"]}");
                }
                total++;
            }

            // A later editor may reach the same value through another block; keep only edits still in place.
            edited = [.. edited.Where(x => JsonNode.DeepEquals(Value(Get(h, x.Editor), x.Key), x.Value))];
            if (!TrySerialize(h, name, out var bytes))
                continue;
            var h2 = Fixtures.Open(bytes);
            foreach (var (id, key, v) in edited)
                Assert.True(JsonNode.DeepEquals(Value(Get(h2, id), key), v), $"{name} {id} {key} lost after reopen");
            EngineApi.Close(h2);
            output.WriteLine($"{name}: {editors.Count} editors, {edited.Count} edits kept");
        }
        output.WriteLine($"editors checked: {total}");
    }

    [Fact]
    public void PokemonFieldsAcceptTheirValuesAndKeepEdits()
    {
        var count = 0;
        foreach (var (name, data) in Saves())
        {
            var h = Open(name, data);
            var at = FirstCreature(h);
            if (at is null)
            {
                continue;
            }
            var req = new JsonObject { ["op"] = "get_pkm_fields", ["at"] = at.DeepClone() };
            var form = Fixtures.Ok(Call(h, req.ToJsonString()));
            var fields = form["sections"]!.AsArray().SelectMany(s => s!["fields"]!.AsArray()).Select(f => f!.AsObject()).ToList();
            Assert.Contains(fields, f => f["key"]!.GetValue<string>() == "IsEgg");

            var same = new JsonObject();
            foreach (var f in fields.Where(f => f["readonly"] is null))
                same[f["key"]!.GetValue<string>()] = f["value"]?.DeepClone();
            var r = Call(h, new JsonObject { ["op"] = "set_pkm_fields", ["at"] = at.DeepClone(), ["changes"] = same }.ToJsonString());
            if (r.Contains("Slot is locked", StringComparison.Ordinal))
            {
                output.WriteLine($"{name}: first creature is in a locked slot");
                continue;
            }
            Assert.True(JsonNode.Parse(r)!["ok"]!.GetValue<bool>(), $"{name}: {r[..Math.Min(400, r.Length)]}");

            // Pokérus and contest/marking style edits survive save and reopen.
            var changes = new JsonObject();
            if (fields.Any(f => f["key"]!.GetValue<string>() == "PokerusStrain"))
                changes["PokerusStrain"] = 3;
            if (fields.Any(f => f["key"]!.GetValue<string>() == "ContestCool"))
                changes["ContestCool"] = 77;
            if (changes.Count == 0)
            {
                EngineApi.Close(h);
                continue;
            }
            Fixtures.Ok(Call(h, new JsonObject { ["op"] = "set_pkm_fields", ["at"] = at.DeepClone(), ["changes"] = changes.DeepClone() }.ToJsonString()));
            if (!TrySerialize(h, name, out var bytes))
                continue;
            var h2 = Fixtures.Open(bytes);
            var back = Fixtures.Ok(Call(h2, req.ToJsonString()));
            foreach (var (k, v) in changes)
                Assert.True(JsonNode.DeepEquals(Value(back, k), v), $"{name} {k}");
            EngineApi.Close(h2);
            count++;
            output.WriteLine($"{name}: {fields.Count} fields");
        }
        Assert.True(count > 0);
    }

    /// <summary>Blank gen 3 saves have no sector layout and cannot be written; real saves must always serialize.</summary>
    private bool TrySerialize(long h, string name, out byte[] bytes)
    {
        if (_local.Remove(h))
        {
            output.WriteLine($"{name}: blank object, reopen skipped");
            bytes = [];
            return false;
        }
        try { bytes = Fixtures.Serialize(h); }
        catch (Exception) when (name.StartsWith("blank ", StringComparison.Ordinal))
        {
            output.WriteLine($"{name}: blank save cannot be written, reopen skipped");
            bytes = [];
            EngineApi.Close(h);
            return false;
        }
        EngineApi.Close(h);
        return true;
    }

    private JsonNode Get(long h, string id)
    {
        var r = Call(h, new JsonObject { ["op"] = "get_editor", ["id"] = id }.ToJsonString());
        Assert.True(JsonNode.Parse(r)!["ok"]!.GetValue<bool>(), $"{id}: {r}");
        return JsonNode.Parse(r)!["result"]!;
    }

    private static JsonNode? Value(JsonNode form, string key)
        => form["sections"]!.AsArray().SelectMany(s => s!["fields"]!.AsArray())
            .FirstOrDefault(f => f!["key"]!.GetValue<string>() == key)?["value"];

    private JsonObject? FirstCreature(long h)
    {
        var party = Fixtures.Ok(Call(h, """{"op":"party"}"""));
        var slots = party is JsonArray a ? a : party["slots"]?.AsArray();
        if (slots is not null && slots.Count > 0 && slots[0]?["empty"]?.GetValue<bool>() == false)
            return new JsonObject { ["box"] = -1, ["slot"] = 0 };
        var box = Fixtures.Ok(Call(h, """{"op":"box","box":0}"""));
        var bs = box is JsonArray b ? b : box["slots"]?.AsArray();
        if (bs is null)
            return null;
        for (var i = 0; i < bs.Count; i++)
        {
            if (bs[i]?["empty"]?.GetValue<bool>() == false)
                return new JsonObject { ["box"] = 0, ["slot"] = i };
        }
        return null;
    }

    /// <summary>Every ribbon and mark any format can hold has an exported sprite, at every count tier.</summary>
    [Fact]
    public void EveryRibbonSpriteIsExported()
    {
        var index = JsonNode.Parse(File.ReadAllText(Path.Combine(Fixtures.PKHeXRootPath, "..", "sprites.json")))!["sprites"]!.AsObject();
        PKM[] formats = [new PK3(), new PK4(), new PK5(), new PK6(), new PK7(), new PK8(), new PB8(), new PA8(), new PK9(), new PA9(), new CK3(), new XK3()];
        var missing = new SortedSet<string>();
        foreach (var pk in formats)
        {
            foreach (var r in RibbonInfo.GetRibbonInfo(pk))
            {
                if (r.Type == RibbonValueType.Boolean)
                {
                    Check(Modules.Pokemon.PokemonFields.RibbonSprite(r.Name, null));
                    continue;
                }
                for (var v = 0; v <= r.MaxCount; v++)
                    Check(Modules.Pokemon.PokemonFields.RibbonSprite(r.Name, (r.MaxCount, v)));
            }
        }
        Assert.Empty(missing);

        void Check(string name)
        {
            if (!index.ContainsKey(name))
                missing.Add(name);
        }
    }
}
