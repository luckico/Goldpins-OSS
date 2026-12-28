// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using PKHeX.Drawing.PokeSprite;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

internal sealed class PokemonSession : ISession
{
    static PokemonSession() => SpriteName.AllowShinySprite = true;

    private readonly SaveFile _sav;
    private readonly byte[] _original;
    private readonly bool _roundTrips;
    private readonly PokemonEdit _edit;
    private readonly PokemonSaveData _saveData;
    private readonly PokemonTools _tools;
    private readonly PokemonRecords _records;
    private readonly SaveEditors _editors;
    private readonly PokedexDetail _dex;
    private readonly PokemonLibrary _library;
    private readonly GcMemoryCard.Slot? _card;
    private bool _dirty;

    /// <param name="card">Set when <paramref name="original"/> is a whole memory card and <paramref name="sav"/> one save on it.</param>
    public PokemonSession(SaveFile sav, byte[] original, GcMemoryCard.Slot? card = null)
    {
        _sav = sav;
        _card = card;
        _original = (byte[])original.Clone();
        _edit = new PokemonEdit(sav);
        _saveData = new PokemonSaveData(sav);
        _tools = new PokemonTools(sav, _edit);
        _records = new PokemonRecords(sav);
        _editors = new SaveEditors(sav);
        _dex = new PokedexDetail(sav);
        _library = new PokemonLibrary(sav, _edit, _tools);
        // A save type is writable only if an unmodified save serializes byte-identically,
        // apart from documented upstream normalizations (write safety rule 4).
        _roundTrips = sav.State.Exportable && sav.ChecksumsValid
            && RoundTrip.Matches(sav, card is null ? original : original.AsSpan(card.Offset, card.Length), sav.Clone().Write().Span);
    }

    public string ModuleId => PokemonModule.ModuleId;

    public Capabilities Capabilities => _roundTrips
        ? Capabilities.Read | Capabilities.Edit | Capabilities.Legality
        : Capabilities.Read | Capabilities.Legality;

    internal static string GameId(SaveFile sav) => sav.Version.ToString();

    public JsonObject Summary()
    {
        var checksumsValid = _sav.State.Exportable && _sav.ChecksumsValid;
        var issues = new JsonArray();
        if (!checksumsValid)
            issues.Add((JsonNode)ErrorCode.BadChecksum);
        else if (!_roundTrips)
            issues.Add((JsonNode)"roundtrip_mismatch");

        return new JsonObject
        {
            ["module"] = ModuleId,
            ["game"] = GameId(_sav),
            ["game_name"] = GameNames.Of(_sav.Version),
            ["save_type"] = _sav.GetType().Name,
            ["generation"] = _sav.Generation,
            ["context"] = _sav.Context.ToString(),
            ["trainer_name"] = _sav.OT,
            ["trainer_id"] = _sav.DisplayTID,
            ["play_time"] = SafePlayTime(_sav),
            ["box_count"] = _sav.BoxCount,
            ["box_slot_count"] = _sav.BoxSlotCount,
            ["has_box"] = _sav.HasBox && _sav.BoxCount > 0,
            ["has_party"] = _sav.HasParty,
            ["party_count"] = _sav.HasParty ? _sav.PartyCount : 0,
            ["max_iv"] = _sav.MaxIV,
            ["max_ev"] = _sav.MaxEV,
            ["has_nature"] = _sav.Generation >= 3,
            ["has_ability"] = _sav.Generation >= 3 && _sav.MaxAbilityID > 0,
            ["has_held_item"] = HasHeldItems(_sav),
            ["has_friendship"] = _sav.Generation >= 2,
            ["has_ball"] = _sav.Generation >= 3 && _sav.MaxBallID > 0,
            ["has_pokedex"] = _sav.HasPokeDex,
            ["has_bag"] = SafeHasBag(_sav),
            ["has_mystery_gifts"] = _sav is IMysteryGiftStorageProvider,
            ["can_rename_boxes"] = _sav is IBoxDetailName,
            ["has_daycare"] = _sav is IDaycareStorage,
            ["has_event_flags"] = _records.HasEventFlags,
            ["has_hall_of_fame"] = _records.HasHallOfFame,
            ["has_battle_facilities"] = _records.HasBattleFacilities,
            ["container"] = _card is null ? null : "memory_card",
            ["entry"] = _card is null ? null : GcMemoryCard.EntryKey(_card.Entry),
            ["checksums_valid"] = checksumsValid,
            ["issues"] = issues,
            ["capabilities"] = Capabilities.ToJson(),
        };
    }

    internal static bool HasHeldItems(SaveFile sav) => sav.Generation >= 2 && sav.HeldItems.Length > 1;

    private static string? SafePlayTime(SaveFile sav)
    {
        try { return sav.PlayTimeString; }
        catch (Exception) { return null; }
    }

    private static bool SafeHasBag(SaveFile sav)
    {
        try { return sav.Inventory.Pouches.Count > 0; }
        catch (Exception) { return false; }
    }

    public JsonNode Call(JsonObject request)
    {
        var op = request["op"]!.GetValue<string>();
        return op switch
        {
            "box_names" => BoxNames(),
            "box" => Box(Json.Int(request, "box")),
            "party" => Party(),
            "choices" => _edit.Choices(),
            "get_pkm" => _edit.Detail(Loc.Parse(request["at"], "at")),
            "export_pkm" => _edit.Export(Loc.Parse(request["at"], "at")),
            "set_pkm" => Mutate(() => _edit.Set(Loc.Parse(request["at"], "at"),
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "move" => Mutate(() => { _edit.Move(Loc.Parse(request["from"], "from"), Loc.Parse(request["to"], "to")); return Done(); }),
            "delete" => Mutate(() => { _edit.Delete(Loc.Parse(request["at"], "at")); return Done(); }),
            "import_pkm" => Mutate(() =>
            {
                _edit.Import(Loc.Parse(request["at"], "at"), request["data"]?.GetValue<string>() ?? "");
                return Done();
            }),
            // SP-07: Legality
            "check_legality" => PokemonLegality.Analyze(_sav, _edit.Get(Loc.Parse(request["at"], "at")), Loc.Parse(request["at"], "at")),
            "fix_legality" => Mutate(() => PokemonLegality.Fix(
                _sav, _edit, Loc.Parse(request["at"], "at"),
                request["regenerate"]?.GetValue<bool>() ?? false)),
            // SP-08: Trainer & Save Data
            "get_trainer" => _saveData.GetTrainer(),
            "set_trainer" => Mutate(() => _saveData.SetTrainer(
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "get_bag" => _saveData.GetBag(),
            "set_bag_pouch" => Mutate(() => _saveData.SetBagPouch(
                Json.Int(request, "pouch"),
                request["items"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'items'."))),
            "give_all_pouch_items" => Mutate(() => _saveData.GiveAllPouchItems(
                Json.Int(request, "pouch"),
                request["count"] is not null ? Json.Int(request, "count") : 0)),
            "get_pokedex" => _saveData.GetPokedex(),
            "set_pokedex_entry" => Mutate(() => _saveData.SetPokedexEntry(
                Json.Int(request, "species"),
                request["seen"]?.GetValue<bool>() ?? false,
                request["caught"]?.GetValue<bool>() ?? false)),
            "pokedex_batch" => Mutate(() => _saveData.PokedexBatch(
                request["action"]?.GetValue<string>() ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'action'."))),
            "get_misc" => _saveData.GetMisc(),
            "set_box_name" => Mutate(() => _saveData.SetBoxName(
                Json.Int(request, "box"),
                request["name"]?.GetValue<string>() ?? "")),
            // SP-09: Database, Batch Edit, Import/Export, Showdown, Mystery Gifts
            "export_pkm_file" => _tools.ExportPkmFile(Loc.Parse(request["at"], "at")),
            "import_pkm_file" => Mutate(() => _tools.ImportPkmFile(
                Loc.Parse(request["at"], "at"),
                request["data"]?.GetValue<string>() ?? "")),
            "import_pkm_batch" => Mutate(() => _tools.ImportPkmBatch(
                request["files"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'files'."),
                request["box"] is not null ? Json.Int(request, "box") : 0,
                request["start_slot"] is not null ? Json.Int(request, "start_slot") : 0,
                request["same_gen_only"]?.GetValue<bool>() ?? false)),
            "export_showdown" => _tools.ExportShowdown(Loc.Parse(request["at"], "at")),
            "import_showdown" => Mutate(() => _tools.ImportShowdown(
                Loc.Parse(request["at"], "at"),
                request["text"]?.GetValue<string>() ?? "")),
            "batch_edit" => Mutate(() => _tools.BatchEdit(request)),
            "search_encounters" => _tools.SearchEncounters(
                Json.Int(request, "species"),
                request["limit"] is not null ? Json.Int(request, "limit") : 30),
            "encounter_detail" => _tools.EncounterDetail(
                Json.Int(request, "species"),
                Json.Int(request, "encounter_index")),
            "generate_encounter" => Mutate(() => _tools.GenerateEncounter(
                Json.Int(request, "species"),
                Json.Int(request, "encounter_index"),
                request["at"] is not null ? Loc.Parse(request["at"], "at") : null,
                request["shiny"]?.GetValue<bool>() ?? false)),
            "create_pokemon" => Mutate(() => _tools.CreatePokemon(
                Json.Int(request, "species"),
                Loc.Parse(request["at"], "at"),
                request["shiny"]?.GetValue<bool>() ?? false)),
            "get_mystery_gifts" => _tools.GetMysteryGifts(),
            "import_mystery_gift" => Mutate(() => _tools.ImportMysteryGift(
                Json.Int(request, "index"),
                request["data"]?.GetValue<string>() ?? "",
                request["extension"]?.GetValue<string>())),
            "delete_mystery_gift" => Mutate(() => _tools.DeleteMysteryGift(Json.Int(request, "index"))),
            "receive_mystery_gift" => Mutate(() => _tools.ReceiveMysteryGift(
                Json.Int(request, "index"),
                request["at"] is not null ? Loc.Parse(request["at"], "at") : null)),
            "move_many" => Mutate(() => _tools.MoveMany(
                request["locs"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'locs'."),
                Json.Int(request, "box"))),
            // F-23: event flags and Hall of Fame
            "get_event_flags" => _records.GetEventFlags(),
            "set_event_flags" => Mutate(() => _records.SetEventFlags(
                request["changes"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "get_hall_of_fame" => _records.GetHallOfFame(),
            "get_battle_facilities" => _records.GetBattleFacilities(),
            "get_pkm_fields" => _edit.Fields(Loc.Parse(request["at"], "at")),
            "set_pkm_fields" => Mutate(() => _edit.SetFields(Loc.Parse(request["at"], "at"),
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "list_editors" => _editors.List(),
            "get_editor" => _editors.Get(request["id"]?.GetValue<string>() ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'id'.")),
            "set_editor" => Mutate(() => _editors.Set(request["id"]?.GetValue<string>() ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'id'."),
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "editor_action" => Mutate(() => _editors.Act(Str(request, "id"), Str(request, "action"))),
            "editor_export" => _editors.ExportFile(Str(request, "id"), Str(request, "file")),
            "editor_import" => Mutate(() => _editors.ImportFile(Str(request, "id"), Str(request, "file"), Bytes(request, "data"))),
            "editor_import_image" => Mutate(() => _editors.ImportImage(Str(request, "id"), Str(request, "file"), Bytes(request, "rgba"),
                Json.Int(request, "width"), Json.Int(request, "height"))),
            "has_dex_detail" => new JsonObject { ["supported"] = _dex.Supported },
            "get_dex_detail" => _dex.Get(Json.Int(request, "species")),
            "set_dex_detail" => Mutate(() => _dex.Set(Json.Int(request, "species"),
                request["changes"] as JsonObject ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            "dex_detail_action" => Mutate(() => _dex.Act(Json.Int(request, "species"), Str(request, "action"))),
            "library_read" => _library.Read(request["files"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'files'.")),
            "library_take" => Mutate(() => _library.Take(Bytes(request, "data"))),
            "export_boxes" => _library.ExportBoxes(request["box"] is null ? null : Json.Int(request, "box")),
            "set_battle_records" => Mutate(() => _records.SetBattleRecords(
                request["changes"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'changes'."))),
            _ => throw new EngineException(ErrorCode.InvalidRequest, $"Unknown operation '{op}'."),
        };
    }

    private static string Str(JsonObject request, string name)
        => request[name]?.GetValue<string>() ?? throw new EngineException(ErrorCode.InvalidRequest, $"Missing '{name}'.");

    private static byte[] Bytes(JsonObject request, string name)
    {
        try { return Convert.FromBase64String(Str(request, name)); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, $"'{name}' is not base64."); }
    }

    private JsonNode Mutate(Func<JsonNode> body)
    {
        if (!Capabilities.HasFlag(Capabilities.Edit))
            throw new EngineException(ErrorCode.NotAvailable, "Save is read-only.");
        _dirty = true;
        return body();
    }

    private static JsonObject Done() => new() { ["done"] = true };

    public byte[] Serialize()
    {
        // Unmodified: hand back the original bytes, so a save without edits never changes.
        if (!_dirty)
            return (byte[])_original.Clone();
        if (_card is not null)
        {
            var card = GcMemoryCard.Splice(_original, _card, _sav.Write().Span);
            if (!GcMemoryCard.Verify(card, _card, _sav.GetType()))
                throw new EngineException(ErrorCode.SerializeSelfCheckFailed, "Memory card failed to reopen.");
            return card;
        }
        var output = _sav.Write().ToArray();
        // Self-check: the output must reopen as the same save type with valid checksums.
        if (!SupportedGames.TryGetSaveFile((byte[])output.Clone(), out var check)
            || check.GetType() != _sav.GetType()
            || !check.ChecksumsValid)
        {
            throw new EngineException(ErrorCode.SerializeSelfCheckFailed, "Serialized save failed to reopen.");
        }
        return output;
    }

    public void Dispose() { }

    private JsonArray BoxNames()
    {
        var names = new JsonArray();
        for (int i = 0; i < _sav.BoxCount; i++)
            names.Add((JsonNode?)Gen3ChineseText.GetBoxName(_sav, i));
        return names;
    }

    private JsonObject Box(int box)
    {
        if (!_sav.HasBox || _sav.BoxCount == 0)
            return new JsonObject { ["box"] = 0, ["name"] = null, ["slots"] = new JsonArray() };
        if ((uint)box >= (uint)_sav.BoxCount)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {box} out of range.");
        var slots = new JsonArray();
        var data = _sav.GetBoxData(box);
        for (int i = 0; i < data.Length; i++)
        {
            var slot = SlotJson(_sav, i, data[i], StorageSlotType.Box);
            if (_sav.IsBoxSlotOverwriteProtected(box, i))
                slot["locked"] = true;
            slots.Add((JsonNode)slot);
        }
        return new JsonObject
        {
            ["box"] = box,
            ["name"] = Gen3ChineseText.GetBoxName(_sav, box),
            ["slots"] = slots,
        };
    }

    private JsonObject Party()
    {
        var slots = new JsonArray();
        if (_sav.HasParty)
        {
            var party = _sav.PartyData;
            for (int i = 0; i < party.Count; i++)
                slots.Add((JsonNode)SlotJson(_sav, i, party[i], StorageSlotType.Party));
        }
        return new JsonObject { ["slots"] = slots };
    }

    internal static JsonArray Types(PKM pk)
    {
        var pi = pk.PersonalInfo;
        return pi.Type1 == pi.Type2
            ? new JsonArray((int)pi.Type1)
            : new JsonArray((int)pi.Type1, (int)pi.Type2);
    }

    internal static JsonObject SlotJson(SaveFile sav, int index, PKM pk, StorageSlotType origin = StorageSlotType.Box)
    {
        if (pk.Species == 0)
            return new JsonObject { ["slot"] = index, ["empty"] = true };
        var strings = GameInfo.Strings;
        var formArg = pk is IFormArgument fa ? fa.FormArgument : 0u;
        var name = pk.Species < strings.Species.Count ? strings.Species[pk.Species] : pk.Species.ToString();
        var o = new JsonObject
        {
            ["slot"] = index,
            ["empty"] = false,
            ["species"] = pk.Species,
            ["species_name"] = name,
            ["form"] = pk.Form,
            ["level"] = pk.CurrentLevel,
            ["nickname"] = Gen3ChineseText.GetNickname(pk),
            ["is_nicknamed"] = pk.IsNicknamed,
            ["is_egg"] = pk.IsEgg,
            ["is_shiny"] = pk.IsShiny,
            ["is_legal"] = PokemonLegality.IsValid(sav, pk, origin),
            ["gender"] = pk.Gender,
            ["types"] = Types(pk),
            // Upstream resource names; the app falls back to sprite_fallback when a shiny sprite is missing.
            ["sprite"] = pk.IsEgg ? "b_egg" : 'b' + SpriteName.GetResourceStringSprite(pk.Species, pk.Form, pk.Gender, formArg, pk.Context, pk.IsShiny),
            ["sprite_fallback"] = pk.IsEgg ? "b_egg" : 'b' + SpriteName.GetResourceStringSprite(pk.Species, pk.Form, pk.Gender, formArg, pk.Context),
        };
        // Party members carry current HP; boxed ones are always at full health.
        if (origin == StorageSlotType.Party && !pk.IsEgg && pk.Stat_HPMax > 0)
        {
            o["hp"] = pk.Stat_HPCurrent;
            o["hp_max"] = pk.Stat_HPMax;
        }
        return o;
    }
}
