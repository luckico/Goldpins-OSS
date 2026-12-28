// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// K-31: Pokémon gathered from other files (single Pokémon files and other saves the user picks, a folder at a
/// time), searchable and copyable into the open save; and every box exported as single-Pokémon files.
/// The app reads the files; the engine only parses bytes, so this works the same with folder or file access.
/// </summary>
internal sealed class PokemonLibrary(SaveFile sav, PokemonEdit edit, PokemonTools tools)
{
    /// <summary>
    /// Reads Pokémon from <c>[{name, data}]</c> (single Pokémon files or whole saves). Returns each with its stored
    /// bytes and a content key, so the app can keep the list, drop repeats and send one back with <see cref="Take"/>.
    /// Stateless: undo and reopening the save do not lose what the app gathered.
    /// </summary>
    public JsonObject Read(JsonArray files)
    {
        var items = new JsonArray();
        int skipped = 0;
        var keys = new HashSet<string>();
        foreach (var node in files)
        {
            if (node is not JsonObject o)
                continue;
            var name = o["name"]?.GetValue<string>() ?? "";
            byte[] data;
            try { data = Convert.FromBase64String(o["data"]?.GetValue<string>() ?? ""); }
            catch (FormatException) { skipped++; continue; }

            if (EntityDetection.IsSizePlausible(data.Length) && SupportedGames.GetEntity(data) is { } pk && pk.Species != 0 && pk.Valid)
            {
                Add(items, keys, pk, name, "");
            }
            else if (SupportedGames.TryGetSaveFile(data, out var other, name))
            {
                if (other.HasParty)
                {
                    var party = other.PartyData;
                    for (var i = 0; i < party.Count; i++)
                        Add(items, keys, party[i], name, $"P{i + 1}");
                }
                if (other.HasBox)
                {
                    for (var b = 0; b < other.BoxCount; b++)
                    {
                        for (var s = 0; s < other.BoxSlotCount; s++)
                            Add(items, keys, other.GetBoxSlotAtIndex(b, s), name, $"{b + 1}-{s + 1}");
                    }
                }
            }
            else
            {
                skipped++;
            }
        }
        return new JsonObject { ["items"] = items, ["skipped"] = skipped };
    }

    private void Add(JsonArray items, HashSet<string> keys, PKM pk, string source, string where)
    {
        if (pk.Species == 0 || !pk.Valid)
            return;
        var raw = new byte[pk.SIZE_STORED];
        pk.WriteDecryptedDataStored(raw);
        // The same Pokémon found twice (a backup next to its save) is listed once.
        var key = Convert.ToHexString(System.Security.Cryptography.SHA1.HashData(raw));
        if (!keys.Add(key))
            return;
        var strings = GameInfo.Strings;
        items.Add((JsonNode)new JsonObject
        {
            ["key"] = key,
            ["data"] = Convert.ToBase64String(raw),
            ["species"] = pk.Species,
            ["form"] = pk.Form,
            ["species_name"] = pk.Species < strings.Species.Count ? strings.Species[pk.Species] : $"#{pk.Species}",
            ["nickname"] = pk.IsNicknamed ? pk.Nickname : "",
            ["level"] = pk.CurrentLevel,
            ["shiny"] = pk.IsShiny,
            ["gender"] = pk.Gender,
            ["egg"] = pk.IsEgg,
            ["ot"] = pk.OriginalTrainerName,
            ["generation"] = pk.Format,
            ["source"] = source,
            ["where"] = where,
            ["sprite"] = Fields.SpeciesSprite(pk.Species, pk.Form, pk.Context),
            ["compatible"] = CanConvert(pk),
        });
    }

    private bool CanConvert(PKM pk)
    {
        if (pk.Species > sav.MaxSpeciesID)
            return false;
        if (pk.GetType() == sav.PKMType)
            return true;
        return EntityConverter.IsConvertibleToFormat(pk, sav.Generation);
    }

    /// <summary>Copies a Pokémon (bytes from <see cref="Read"/>) into the first empty box slot, converting it to this game.</summary>
    public JsonObject Take(byte[] data)
    {
        var pk = SupportedGames.GetEntity(data)
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Not a Pokémon.");
        var loc = tools.FindFirstEmptySlot()
            ?? throw new EngineException(ErrorCode.InvalidRequest, "No empty slot available.");
        if (pk.GetType() != sav.PKMType)
        {
            pk = EntityConverter.ConvertToType(pk, sav.PKMType, out var res)
                ?? throw new EngineException(ErrorCode.UnsupportedSave, $"Cannot convert: {res}.");
        }
        if (pk.Species == 0 || pk.Species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.UnsupportedSave, $"Species {pk.Species} not supported in this game.");
        pk.RefreshChecksum();
        edit.Put(loc, pk);
        return new JsonObject { ["at"] = new JsonObject { ["box"] = loc.Box, ["slot"] = loc.Slot } };
    }

    /// <summary>Single-Pokémon files of every box (or one box): <c>[{name, data}]</c>, one folder per box.</summary>
    public JsonObject ExportBoxes(int? onlyBox)
    {
        var files = new JsonArray();
        var from = onlyBox ?? 0;
        var to = onlyBox is { } b ? b + 1 : sav.BoxCount;
        if (from < 0 || to > sav.BoxCount)
            throw new EngineException(ErrorCode.InvalidRequest, "Box out of range.");
        var namer = EntityFileNamer.Namer;
        for (var box = from; box < to; box++)
        {
            var boxName = sav is IBoxDetailNameRead r ? r.GetBoxName(box) : BoxDetailNameExtensions.GetDefaultBoxName(box);
            var folder = $"{box + 1:00} {PathUtil.CleanFileName(boxName)}".Trim();
            for (var slot = 0; slot < sav.BoxSlotCount; slot++)
            {
                var pk = sav.GetBoxSlotAtIndex(box, slot);
                if (pk.Species == 0 || !pk.Valid)
                    continue;
                string inner;
                try { inner = PathUtil.CleanFileName(namer.GetName(pk)); }
                catch (Exception) { inner = $"{pk.Species:0000}"; }
                var copy = pk.Clone();
                if (sav.SIZE_BOXSLOT != sav.SIZE_PARTY)
                    copy.ForcePartyData(); // Like upstream: give box Pokémon their party stats.
                var data = new byte[sav.SIZE_PARTY];
                copy.WriteDecryptedDataParty(data);
                files.Add((JsonNode)new JsonObject
                {
                    ["name"] = $"{folder}/{slot + 1:00} - {inner}.{pk.Extension}",
                    ["data"] = Convert.ToBase64String(data),
                });
            }
        }
        return new JsonObject { ["files"] = files, ["count"] = files.Count };
    }
}
