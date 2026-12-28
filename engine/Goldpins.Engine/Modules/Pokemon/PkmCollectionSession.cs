// SPDX-License-Identifier: GPL-3.0-or-later
using System.IO.Compression;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Session for editing a single Pokémon file (.pk*, .pb7, .pa8, .pa9, .ck3, .xk3, ...)
/// or a collection of Pokémon files packaged in a ZIP archive (or multi-file/folder bundle
/// packed in memory by the app). Each Pokémon stays in its own generation and format.
/// </summary>
internal sealed class PkmCollectionSession : ISession
{
    private const int MaxEntries = 4096;
    private const int MaxEntryBytes = 16 * 1024 * 1024;
    private const int BoxSize = 30;

    private sealed class Entry
    {
        public required string Key { get; init; }
        public required string Group { get; init; }
        public required PKM Pk { get; set; }
        public required byte[] OriginalBytes { get; init; }
        public required bool IsPartySize { get; init; }
        public required bool IsEncrypted { get; init; }
        public bool Dirty { get; set; }
        public bool Deleted { get; set; }
    }

    private sealed class BoxGroup(string name, List<Entry> entries)
    {
        public string Name { get; } = name;
        public List<Entry> Entries { get; } = entries;
    }

    private readonly bool _isSingle;
    private readonly byte[] _original;
    private readonly List<Entry> _entries;
    private readonly List<BoxGroup> _boxes;
    private readonly int _skippedCount;
    private readonly Dictionary<(EntityContext Context, LanguageID Lang), (SaveFile Sav, PokemonEdit Edit)> _contexts = [];
    private bool _dirty;

    private PkmCollectionSession(bool isSingle, byte[] original, List<Entry> entries, int skippedCount)
    {
        _isSingle = isSingle;
        _original = (byte[])original.Clone();
        _entries = entries;
        _skippedCount = skippedCount;
        _boxes = BuildBoxes(isSingle, entries);
    }

    public string ModuleId => PokemonModule.ModuleId;

    public Capabilities Capabilities => Capabilities.Read | Capabilities.Edit | Capabilities.Legality;

    /// <summary>Checks whether <paramref name="data"/> starts with a ZIP signature.</summary>
    public static bool IsZip(ReadOnlySpan<byte> data)
        => data.Length >= 4 && data[0] == 0x50 && data[1] == 0x4B
           && ((data[2] == 0x03 && data[3] == 0x04) || (data[2] == 0x05 && data[3] == 0x06));

    /// <summary>Parses a single Pokémon file if supported by this edition.</summary>
    public static PKM? TryParseSingle(ReadOnlySpan<byte> data)
    {
        if (!EntityDetection.IsSizePlausible(data.Length))
            return null;
        var pk = SupportedGames.GetEntity(data.ToArray());
        return pk is not null && pk.Species != 0 ? pk : null;
    }

    /// <summary>Returns the number of supported Pokémon entries in a ZIP archive, or 0 if not a valid PKM ZIP.</summary>
    public static int CountZipEntities(ReadOnlyMemory<byte> data)
    {
        if (!IsZip(data.Span))
            return 0;
        try
        {
            using var ms = new MemoryStream(data.ToArray(), writable: false);
            using var zip = new ZipArchive(ms, ZipArchiveMode.Read, leaveOpen: false);
            int count = 0;
            foreach (var entry in zip.Entries)
            {
                if (IsIgnoredZipEntry(entry))
                    continue;
                if (entry.Length <= 0 || entry.Length > MaxEntryBytes)
                    continue;
                if (!EntityDetection.IsSizePlausible((int)entry.Length))
                    continue;
                var raw = ReadZipEntry(entry);
                if (TryParseSingle(raw) is not null)
                {
                    count++;
                    if (count >= 1)
                        return count;
                }
            }
            return count;
        }
        catch (Exception)
        {
            return 0;
        }
    }

    public static PkmCollectionSession FromSingle(PKM pk, byte[] original, string? fileName)
    {
        var name = string.IsNullOrWhiteSpace(fileName) ? $"{pk.Species:0000}.{pk.Extension}" : fileName;
        var entry = MakeEntry(name, "", pk, original);
        return new PkmCollectionSession(isSingle: true, original, [entry], skippedCount: 0);
    }

    public static PkmCollectionSession FromZip(byte[] zipBytes)
    {
        if (!IsZip(zipBytes))
            throw new EngineException(ErrorCode.UnsupportedSave, "Not a ZIP archive.");
        var entries = new List<Entry>();
        int skipped = 0;
        try
        {
            using var ms = new MemoryStream(zipBytes, writable: false);
            using var zip = new ZipArchive(ms, ZipArchiveMode.Read, leaveOpen: false);
            foreach (var ze in zip.Entries)
            {
                if (IsIgnoredZipEntry(ze))
                    continue;
                if (entries.Count >= MaxEntries)
                {
                    skipped++;
                    continue;
                }
                if (ze.Length <= 0 || ze.Length > MaxEntryBytes || !EntityDetection.IsSizePlausible((int)ze.Length))
                {
                    skipped++;
                    continue;
                }
                var raw = ReadZipEntry(ze);
                var pk = TryParseSingle(raw);
                if (pk is null)
                {
                    skipped++;
                    continue;
                }
                var fullName = NormalizeKey(ze.FullName);
                var slash = fullName.LastIndexOf('/');
                var group = slash > 0 ? fullName[..slash] : "";
                entries.Add(MakeEntry(fullName, group, pk, raw));
            }
        }
        catch (EngineException) { throw; }
        catch (Exception e)
        {
            throw new EngineException(ErrorCode.CorruptSave, $"{e.GetType().Name}: {e.Message}");
        }

        if (entries.Count == 0)
            throw new EngineException(ErrorCode.UnsupportedSave, "No supported Pokémon files found.");

        return new PkmCollectionSession(isSingle: false, zipBytes, entries, skipped);
    }

    private static Entry MakeEntry(string key, string group, PKM pk, byte[] raw)
    {
        var isParty = raw.Length == pk.SIZE_PARTY && pk.SIZE_PARTY != pk.SIZE_STORED;
        var encrypted = DetectEncrypted(pk, raw, isParty);
        return new Entry
        {
            Key = key,
            Group = group,
            Pk = pk,
            OriginalBytes = (byte[])raw.Clone(),
            IsPartySize = isParty,
            IsEncrypted = encrypted,
        };
    }

    private static byte[] WriteData(PKM pk, bool isParty, bool encrypted)
    {
        var buf = new byte[isParty ? pk.SIZE_PARTY : pk.SIZE_STORED];
        if (isParty)
        {
            if (encrypted) pk.WriteEncryptedDataParty(buf);
            else pk.WriteDecryptedDataParty(buf);
        }
        else
        {
            if (encrypted) pk.WriteEncryptedDataStored(buf);
            else pk.WriteDecryptedDataStored(buf);
        }
        return buf;
    }

    private static bool DetectEncrypted(PKM pk, byte[] raw, bool isParty)
    {
        try
        {
            var dec = WriteData(pk, isParty, encrypted: false);
            if (raw.AsSpan().SequenceEqual(dec))
                return false;
            var enc = WriteData(pk, isParty, encrypted: true);
            return raw.AsSpan().SequenceEqual(enc);
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static bool IsIgnoredZipEntry(ZipArchiveEntry entry)
    {
        if (string.IsNullOrEmpty(entry.Name) || entry.FullName.EndsWith('/'))
            return true;
        var norm = NormalizeKey(entry.FullName);
        if (norm.StartsWith("__MACOSX/", StringComparison.OrdinalIgnoreCase))
            return true;
        var baseName = norm.Contains('/') ? norm[(norm.LastIndexOf('/') + 1)..] : norm;
        return baseName.StartsWith('.');
    }

    private static string NormalizeKey(string path) => path.Replace('\\', '/').TrimStart('/');

    private static byte[] ReadZipEntry(ZipArchiveEntry entry)
    {
        using var s = entry.Open();
        using var ms = new MemoryStream((int)Math.Min(entry.Length, MaxEntryBytes));
        s.CopyTo(ms);
        return ms.ToArray();
    }

    private static List<BoxGroup> BuildBoxes(bool isSingle, List<Entry> entries)
    {
        if (isSingle)
            return [new BoxGroup("Pokémon", entries)];

        var byGroup = new Dictionary<string, List<Entry>>(StringComparer.Ordinal);
        var groupOrder = new List<string>();
        foreach (var e in entries)
        {
            if (!byGroup.TryGetValue(e.Group, out var list))
            {
                list = [];
                byGroup[e.Group] = list;
                groupOrder.Add(e.Group);
            }
            list.Add(e);
        }

        var boxes = new List<BoxGroup>();
        foreach (var g in groupOrder)
        {
            var list = byGroup[g];
            var baseName = string.IsNullOrEmpty(g) ? "Pokémon" : g;
            if (list.Count <= BoxSize)
            {
                boxes.Add(new BoxGroup(baseName, list));
                continue;
            }
            int part = 1;
            for (int i = 0; i < list.Count; i += BoxSize)
            {
                var slice = list.GetRange(i, Math.Min(BoxSize, list.Count - i));
                boxes.Add(new BoxGroup($"{baseName} ({part++})", slice));
            }
        }
        return boxes;
    }

    private (SaveFile Sav, PokemonEdit Edit) ContextFor(PKM pk)
    {
        var lang = pk.Format <= 2
            ? (pk.Japanese ? LanguageID.Japanese : pk.Korean ? LanguageID.Korean : LanguageID.English)
            : LanguageID.English;
        var key = (pk.Context, lang);
        if (!_contexts.TryGetValue(key, out var pair))
        {
            var sav = BlankSaveFile.Get(pk.Context, language: lang);
            pair = (sav, new PokemonEdit(sav));
            _contexts[key] = pair;
        }
        return pair;
    }

    private Entry PrimaryEntry()
    {
        foreach (var e in _entries)
        {
            if (!e.Deleted)
                return e;
        }
        return _entries[0];
    }

    private Entry? EntryAt(Loc loc)
    {
        if (loc.IsParty || (uint)loc.Box >= (uint)_boxes.Count)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {loc.Box} out of range.");
        var box = _boxes[loc.Box];
        if ((uint)loc.Slot >= (uint)Math.Max(box.Entries.Count, BoxSize))
            throw new EngineException(ErrorCode.InvalidRequest, $"Slot {loc.Box}/{loc.Slot} out of range.");
        if (loc.Slot >= box.Entries.Count)
            return null;
        var e = box.Entries[loc.Slot];
        return e.Deleted ? null : e;
    }

    private T WithEntry<T>(Loc loc, Func<Entry, SaveFile, PokemonEdit, T> fn, bool writeBack = false)
    {
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        var (sav, edit) = ContextFor(entry.Pk);
        var virtualLoc = new Loc(0, 0);
        edit.Put(virtualLoc, entry.Pk.Clone(), adapt: false);
        var result = fn(entry, sav, edit);
        if (writeBack)
        {
            var updated = edit.Get(virtualLoc);
            if (updated.Species == 0)
            {
                entry.Deleted = true;
            }
            else
            {
                updated.RefreshChecksum();
                entry.Pk = updated;
            }
            entry.Dirty = true;
            _dirty = true;
        }
        return result;
    }

    public JsonObject Summary()
    {
        var primary = PrimaryEntry();
        var (sav, _) = ContextFor(primary.Pk);
        var generations = _entries.Where(e => !e.Deleted).Select(e => e.Pk.Format).Distinct().Order().ToList();
        var singleGen = generations.Count == 1;
        var aliveCount = _entries.Count(e => !e.Deleted);
        var gameId = _isSingle ? primary.Pk.Version.ToString() : (singleGen ? sav.Version.ToString() : "PKM_BUNDLE");
        var gameName = _isSingle
            ? (primary.Pk.Version != GameVersion.Invalid ? GameNames.Of(primary.Pk.Version) : $"Gen {primary.Pk.Format}")
            : (singleGen ? $"Gen {primary.Pk.Format} ({aliveCount})" : $"Pokémon ({aliveCount})");

        return new JsonObject
        {
            ["module"] = ModuleId,
            ["session_kind"] = _isSingle ? "pkm" : "pkm_bundle",
            ["game"] = gameId,
            ["game_name"] = gameName,
            ["save_type"] = _isSingle ? primary.Pk.GetType().Name : "PKM Bundle",
            ["generation"] = singleGen ? generations[0] : (int)primary.Pk.Format,
            ["context"] = primary.Pk.Context.ToString(),
            ["trainer_name"] = _isSingle ? Gen3ChineseText.GetOriginalTrainerName(primary.Pk) : null,
            ["trainer_id"] = _isSingle ? (int)primary.Pk.DisplayTID : 0,
            ["play_time"] = null,
            ["box_count"] = _boxes.Count,
            ["box_slot_count"] = _isSingle ? 1 : BoxSize,
            ["has_box"] = !_isSingle,
            ["has_party"] = false,
            ["party_count"] = 0,
            ["pkm_count"] = aliveCount,
            ["skipped_count"] = _skippedCount,
            ["max_iv"] = sav.MaxIV,
            ["max_ev"] = sav.MaxEV,
            ["has_nature"] = sav.Generation >= 3,
            ["has_ability"] = sav.Generation >= 3 && sav.MaxAbilityID > 0,
            ["has_held_item"] = PokemonSession.HasHeldItems(sav),
            ["has_friendship"] = sav.Generation >= 2,
            ["has_ball"] = sav.Generation >= 3 && sav.MaxBallID > 0,
            ["has_pokedex"] = false,
            ["has_bag"] = false,
            ["has_mystery_gifts"] = false,
            ["can_rename_boxes"] = false,
            ["has_daycare"] = false,
            ["has_event_flags"] = false,
            ["has_hall_of_fame"] = false,
            ["has_battle_facilities"] = false,
            ["container"] = _isSingle ? "pkm" : "pkm_bundle",
            ["entry"] = _isSingle ? primary.Key : null,
            ["checksums_valid"] = true,
            ["issues"] = new JsonArray(),
            ["capabilities"] = Capabilities.ToJson(),
        };
    }

    public JsonNode Call(JsonObject request)
    {
        var op = request["op"]!.GetValue<string>();
        return op switch
        {
            "box_names" => BoxNames(),
            "box" => Box(Json.Int(request, "box")),
            "party" => new JsonObject { ["slots"] = new JsonArray() },
            "types" => Types(request["at"]),
            "choices" => Choices(request["at"]),
            "get_pkm" => GetDetail(Loc.Parse(request["at"], "at")),
            "set_pkm" => SetPkm(Loc.Parse(request["at"], "at"),
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'.")),
            "get_pkm_fields" => WithEntry(Loc.Parse(request["at"], "at"), (_, _, edit) => edit.Fields(new Loc(0, 0))),
            "set_pkm_fields" => WithEntry(Loc.Parse(request["at"], "at"), (_, _, edit) =>
                edit.SetFields(new Loc(0, 0), request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'.")),
                writeBack: true),
            "export_pkm" => ExportRaw(Loc.Parse(request["at"], "at")),
            "import_pkm" => ImportRaw(Loc.Parse(request["at"], "at"), request["data"]?.GetValue<string>() ?? ""),
            "delete" => DeleteEntry(Loc.Parse(request["at"], "at")),
            "check_legality" => WithEntry(Loc.Parse(request["at"], "at"), (e, sav, _) =>
                PokemonLegality.Analyze(sav, e.Pk, new Loc(0, 0))),
            "fix_legality" => FixLegality(Loc.Parse(request["at"], "at"), request["regenerate"]?.GetValue<bool>() ?? false),
            "export_pkm_file" => ExportPkmFile(Loc.Parse(request["at"], "at")),
            "import_pkm_file" => ImportPkmFile(Loc.Parse(request["at"], "at"), request["data"]?.GetValue<string>() ?? ""),
            "export_showdown" => WithEntry(Loc.Parse(request["at"], "at"), (e, _, _) =>
                new JsonObject { ["text"] = ShowdownParsing.GetShowdownText(e.Pk) }),
            "import_showdown" => ImportShowdown(Loc.Parse(request["at"], "at"), request["text"]?.GetValue<string>() ?? ""),
            "batch_edit" => BatchEdit(request),
            "export_boxes" => ExportBoxes(request["box"] is null ? null : Json.Int(request, "box")),
            "bundle_entries" => BundleEntries(),
            _ => throw new EngineException(ErrorCode.InvalidRequest, $"Unsupported operation '{op}' for Pokémon file session."),
        };
    }

    private JsonArray BoxNames()
    {
        var names = new JsonArray();
        foreach (var b in _boxes)
            names.Add((JsonNode)b.Name);
        return names;
    }

    private JsonObject Box(int boxIndex)
    {
        if ((uint)boxIndex >= (uint)_boxes.Count)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {boxIndex} out of range.");
        var box = _boxes[boxIndex];
        var slots = new JsonArray();
        int count = _isSingle ? 1 : Math.Max(box.Entries.Count, BoxSize);
        for (int i = 0; i < count; i++)
        {
            if (i >= box.Entries.Count || box.Entries[i].Deleted)
            {
                slots.Add((JsonNode)new JsonObject { ["slot"] = i, ["empty"] = true });
                continue;
            }
            var e = box.Entries[i];
            var (sav, _) = ContextFor(e.Pk);
            var slot = PokemonSession.SlotJson(sav, i, e.Pk, StorageSlotType.Box);
            slot["file_name"] = e.Key;
            slots.Add((JsonNode)slot);
        }
        return new JsonObject
        {
            ["box"] = boxIndex,
            ["name"] = box.Name,
            ["slots"] = slots,
        };
    }

    private JsonObject Types(JsonNode? atNode)
    {
        var entry = atNode is not null ? EntryAt(Loc.Parse(atNode, "at")) ?? PrimaryEntry() : PrimaryEntry();
        var (sav, _) = ContextFor(entry.Pk);
        var types = new JsonArray();
        var list = GameInfo.Strings.Types;
        var max = sav.Generation switch { 1 => 15, <= 5 => 17, _ => 18 };
        for (int i = 0; i < Math.Min(max, list.Count); i++)
            types.Add((JsonNode)new JsonObject { ["id"] = i, ["name"] = list[i] });
        return new JsonObject { ["types"] = types };
    }

    private JsonObject Choices(JsonNode? atNode)
    {
        var entry = atNode is not null ? EntryAt(Loc.Parse(atNode, "at")) ?? PrimaryEntry() : PrimaryEntry();
        var (_, edit) = ContextFor(entry.Pk);
        return edit.Choices();
    }

    private JsonObject GetDetail(Loc loc)
    {
        var entry = EntryAt(loc);
        if (entry is null)
            return new JsonObject { ["box"] = loc.Box, ["slot"] = loc.Slot, ["empty"] = true };
        var detail = WithEntry(loc, (_, _, edit) => edit.Detail(new Loc(0, 0)));
        detail["box"] = loc.Box;
        detail["slot"] = loc.Slot;
        detail["file_name"] = entry.Key;
        return detail;
    }

    private JsonObject SetPkm(Loc loc, JsonObject changes)
    {
        var detail = WithEntry(loc, (_, _, edit) => edit.Set(new Loc(0, 0), changes), writeBack: true);
        detail["box"] = loc.Box;
        detail["slot"] = loc.Slot;
        if (EntryAt(loc) is { } e)
            detail["file_name"] = e.Key;
        return detail;
    }

    private JsonObject FixLegality(Loc loc, bool regenerate)
        => WithEntry(loc, (_, sav, edit) => PokemonLegality.Fix(sav, edit, new Loc(0, 0), regenerate), writeBack: true);

    private JsonObject ExportRaw(Loc loc)
    {
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        var bytes = SerializeEntry(entry);
        return new JsonObject { ["data"] = Convert.ToBase64String(bytes) };
    }

    private JsonObject ImportRaw(Loc loc, string base64)
    {
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        byte[] raw;
        try { raw = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, "Invalid base64 data."); }
        var parsed = TryParseSingle(raw)
            ?? throw new EngineException(ErrorCode.UnsupportedSave, "Unrecognized Pokémon file.");
        if (parsed.GetType() != entry.Pk.GetType())
            throw new EngineException(ErrorCode.UnsupportedSave, $"Expected {entry.Pk.GetType().Name}, got {parsed.GetType().Name}.");
        parsed.RefreshChecksum();
        entry.Pk = parsed;
        entry.Dirty = true;
        _dirty = true;
        return new JsonObject { ["done"] = true };
    }

    private JsonObject DeleteEntry(Loc loc)
    {
        if (_isSingle)
            throw new EngineException(ErrorCode.NotAvailable, "Cannot delete the only Pokémon in a single file.");
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        entry.Deleted = true;
        entry.Dirty = true;
        _dirty = true;
        return new JsonObject { ["done"] = true };
    }

    private JsonObject ExportPkmFile(Loc loc)
    {
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        var bytes = SerializeEntry(entry);
        var pk = entry.Pk;
        var speciesName = pk.Species < GameInfo.Strings.Species.Count
            ? GameInfo.Strings.Species[pk.Species]
            : pk.Species.ToString();
        var safeName = string.Concat(speciesName.Where(c => char.IsLetterOrDigit(c) || c == '_' || c == '-'));
        if (string.IsNullOrEmpty(safeName))
            safeName = $"pkm_{pk.Species}";
        return new JsonObject
        {
            ["file_name"] = $"{pk.Species:0000}_{safeName}.{pk.Extension}",
            ["extension"] = pk.Extension,
            ["data"] = Convert.ToBase64String(bytes),
        };
    }

    private JsonObject ImportPkmFile(Loc loc, string base64)
    {
        var entry = EntryAt(loc)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        byte[] raw;
        try { raw = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, "Invalid base64 data."); }

        var parsed = SupportedGames.GetEntity(raw, entry.Pk.Context);
        if (parsed is null || parsed.Species == 0)
            throw new EngineException(ErrorCode.UnsupportedSave, "Unrecognized Pokémon file.");
        if (parsed.GetType() != entry.Pk.GetType())
            throw new EngineException(ErrorCode.UnsupportedSave, $"Same generation only: expected {entry.Pk.GetType().Name}, got {parsed.GetType().Name}.");

        parsed.RefreshChecksum();
        entry.Pk = parsed;
        entry.Dirty = true;
        _dirty = true;
        return new JsonObject
        {
            ["converted"] = false,
            ["conversion_result"] = "Success",
            ["detail"] = GetDetail(loc),
        };
    }

    private JsonObject ImportShowdown(Loc loc, string text)
    {
        var res = WithEntry(loc, (_, sav, edit) =>
        {
            var tools = new PokemonTools(sav, edit);
            return tools.ImportShowdown(new Loc(0, 0), text);
        }, writeBack: true);
        if (res["detail"] is JsonObject d)
        {
            d["box"] = loc.Box;
            d["slot"] = loc.Slot;
            if (EntryAt(loc) is { } e)
                d["file_name"] = e.Key;
        }
        return res;
    }

    private JsonObject BatchEdit(JsonObject req)
    {
        var action = req["action"]?.GetValue<string>()
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'action'.");
        var scope = req["scope"]?.GetValue<string>() ?? "box";
        var boxIndex = req["box"] is not null ? Json.Int(req, "box") : 0;

        if (action == "sort_box" || action == "set_ot_to_trainer")
            throw new EngineException(ErrorCode.NotAvailable, $"Action '{action}' is not available for Pokémon file bundles.");

        var filter = req["filter"] as JsonObject;
        int? filterSpecies = filter?["species"] is { } fs ? Json.Int(fs, "species") : null;
        bool shinyOnly = filter?["shiny_only"]?.GetValue<bool>() ?? false;
        bool illegalOnly = filter?["illegal_only"]?.GetValue<bool>() ?? false;
        bool excludeEggs = filter?["exclude_eggs"]?.GetValue<bool>() ?? true;
        int? minLevel = filter?["min_level"] is { } mn ? Json.Int(mn, "min_level") : null;
        int? maxLevel = filter?["max_level"] is { } mx ? Json.Int(mx, "max_level") : null;
        int? filterType = filter?["type"] is { } ft ? Json.Int(ft, "type") : null;

        var targets = CollectTargets(scope, boxIndex, req["locs"] as JsonArray);
        int matched = 0, modified = 0, skipped = 0;

        foreach (var loc in targets)
        {
            var entry = EntryAt(loc);
            if (entry is null)
                continue;
            var pk = entry.Pk;
            if (pk.Species == 0)
                continue;
            if (excludeEggs && pk.IsEgg)
                continue;
            if (filterSpecies is > 0 && pk.Species != filterSpecies.Value)
                continue;
            if (shinyOnly && !pk.IsShiny)
                continue;
            if (minLevel is not null && pk.CurrentLevel < minLevel.Value)
                continue;
            if (maxLevel is not null && pk.CurrentLevel > maxLevel.Value)
                continue;
            if (filterType is { } t && pk.PersonalInfo.Type1 != t && pk.PersonalInfo.Type2 != t)
                continue;
            var (sav, _) = ContextFor(pk);
            if (illegalOnly && PokemonLegality.IsValid(sav, pk, StorageSlotType.Box))
                continue;

            matched++;
            if (action == "delete")
            {
                if (_isSingle)
                {
                    skipped++;
                    continue;
                }
                entry.Deleted = true;
                entry.Dirty = true;
                _dirty = true;
                modified++;
                continue;
            }

            var clone = pk.Clone();
            bool changed = PokemonTools.ApplyBatchAction(sav, clone, action, req, new Loc(0, 0));
            if (changed)
            {
                clone.RefreshChecksum();
                entry.Pk = clone;
                entry.Dirty = true;
                _dirty = true;
                modified++;
            }
            else
            {
                skipped++;
            }
        }

        return new JsonObject
        {
            ["matched"] = matched,
            ["modified"] = modified,
            ["skipped"] = skipped,
        };
    }

    private List<Loc> CollectTargets(string scope, int boxIndex, JsonArray? locs)
    {
        var result = new List<Loc>();
        if (scope == "selection")
        {
            if (locs is null)
                throw new EngineException(ErrorCode.InvalidRequest, "Missing 'locs'.");
            var seen = new HashSet<Loc>();
            foreach (var n in locs)
            {
                var loc = Loc.Parse(n, "locs");
                if (seen.Add(loc))
                    result.Add(loc);
            }
            return result;
        }
        if (scope == "box")
        {
            if ((uint)boxIndex < (uint)_boxes.Count)
            {
                for (int s = 0; s < _boxes[boxIndex].Entries.Count; s++)
                    result.Add(new Loc(boxIndex, s));
            }
            return result;
        }
        if (scope is "all_boxes" or "all")
        {
            for (int b = 0; b < _boxes.Count; b++)
            {
                for (int s = 0; s < _boxes[b].Entries.Count; s++)
                    result.Add(new Loc(b, s));
            }
            return result;
        }
        throw new EngineException(ErrorCode.InvalidRequest, $"Unknown scope '{scope}'.");
    }

    private JsonObject ExportBoxes(int? onlyBox)
    {
        var files = new JsonArray();
        var from = onlyBox ?? 0;
        var to = onlyBox is { } b ? b + 1 : _boxes.Count;
        if (from < 0 || to > _boxes.Count)
            throw new EngineException(ErrorCode.InvalidRequest, "Box out of range.");
        for (int box = from; box < to; box++)
        {
            foreach (var entry in _boxes[box].Entries)
            {
                if (entry.Deleted)
                    continue;
                files.Add((JsonNode)new JsonObject
                {
                    ["name"] = entry.Key,
                    ["data"] = Convert.ToBase64String(SerializeEntry(entry)),
                });
            }
        }
        return new JsonObject { ["files"] = files, ["count"] = files.Count };
    }

    private JsonObject BundleEntries()
    {
        var files = new JsonArray();
        foreach (var entry in _entries)
        {
            if (entry.Deleted)
                continue;
            files.Add((JsonNode)new JsonObject
            {
                ["name"] = entry.Key,
                ["data"] = Convert.ToBase64String(SerializeEntry(entry)),
            });
        }
        return new JsonObject { ["files"] = files, ["count"] = files.Count };
    }

    private static byte[] SerializeEntry(Entry entry)
    {
        if (!entry.Dirty)
            return (byte[])entry.OriginalBytes.Clone();

        var copy = entry.Pk.Clone();
        copy.RefreshChecksum();
        if (entry.IsPartySize && copy.SIZE_STORED != copy.SIZE_PARTY)
            copy.ForcePartyData();
        var output = WriteData(copy, entry.IsPartySize, entry.IsEncrypted);

        // Self-check: output must reopen as the same PKM type and species.
        var check = SupportedGames.GetEntity((byte[])output.Clone(), copy.Context);
        if (check is null || check.GetType() != copy.GetType() || check.Species != copy.Species)
            throw new EngineException(ErrorCode.SerializeSelfCheckFailed, "Serialized Pokémon failed to reopen.");

        return output;
    }

    public byte[] Serialize()
    {
        if (!_dirty)
            return (byte[])_original.Clone();

        if (_isSingle)
            return SerializeEntry(_entries[0]);

        return SerializeZip();
    }

    private byte[] SerializeZip()
    {
        var byKey = _entries.ToDictionary(e => e.Key, StringComparer.Ordinal);
        using var inStream = new MemoryStream(_original, writable: false);
        using var inZip = new ZipArchive(inStream, ZipArchiveMode.Read, leaveOpen: false);
        using var outStream = new MemoryStream();
        using (var outZip = new ZipArchive(outStream, ZipArchiveMode.Create, leaveOpen: true))
        {
            foreach (var oldEntry in inZip.Entries)
            {
                var key = NormalizeKey(oldEntry.FullName);
                if (byKey.TryGetValue(key, out var pkmEntry))
                {
                    if (pkmEntry.Deleted)
                        continue;
                    var bytes = SerializeEntry(pkmEntry);
                    var ne = outZip.CreateEntry(oldEntry.FullName, CompressionLevel.Optimal);
                    ne.LastWriteTime = pkmEntry.Dirty ? DateTimeOffset.Now : oldEntry.LastWriteTime;
                    using var dst = ne.Open();
                    dst.Write(bytes, 0, bytes.Length);
                }
                else
                {
                    // Preserve non-PKM files and directory entries verbatim.
                    var ne = outZip.CreateEntry(oldEntry.FullName, CompressionLevel.Optimal);
                    ne.LastWriteTime = oldEntry.LastWriteTime;
                    if (!oldEntry.FullName.EndsWith('/'))
                    {
                        using var src = oldEntry.Open();
                        using var dst = ne.Open();
                        src.CopyTo(dst);
                    }
                }
            }
        }
        var output = outStream.ToArray();
        // Self-check: the archive must remain readable.
        using (var checkStream = new MemoryStream(output, writable: false))
        using (var checkZip = new ZipArchive(checkStream, ZipArchiveMode.Read, leaveOpen: false))
        {
            _ = checkZip.Entries.Count;
        }
        return output;
    }

    public void Dispose() { }
}
