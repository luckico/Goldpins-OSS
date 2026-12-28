// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using PKHeX.Drawing.PokeSprite;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>A storage location: a box slot, or the party when <see cref="Box"/> is -1.</summary>
internal readonly record struct Loc(int Box, int Slot)
{
    public const int Party = -1;
    public bool IsParty => Box == Party;

    public static Loc Parse(JsonNode? node, string name)
    {
        if (node is not JsonObject o)
            throw new EngineException(ErrorCode.InvalidRequest, $"Missing '{name}'.");
        return new Loc(Json.Int(o, "box"), Json.Int(o, "slot"));
    }
}

/// <summary>Detail, edit and organize operations for one save (SP-05). Formats and rules stay upstream.</summary>
internal sealed class PokemonEdit(SaveFile sav)
{
    // Display order HP, Atk, Def, SpA, SpD, Spe; PKHeX's SetIV/SetEV index order is HP, Atk, Def, Spe, SpA, SpD.
    private static readonly int[] StatIndex = [0, 1, 2, 4, 5, 3];

    public void Validate(Loc loc)
    {
        if (loc.IsParty)
        {
            if (!sav.HasParty || (uint)loc.Slot >= 6)
                throw new EngineException(ErrorCode.InvalidRequest, $"Party slot {loc.Slot} out of range.");
        }
        else if ((uint)loc.Box >= (uint)sav.BoxCount || (uint)loc.Slot >= (uint)sav.BoxSlotCount)
        {
            throw new EngineException(ErrorCode.InvalidRequest, $"Slot {loc.Box}/{loc.Slot} out of range.");
        }
    }

    public PKM Get(Loc loc)
    {
        Validate(loc);
        if (loc.IsParty)
            return loc.Slot < sav.PartyCount ? sav.GetPartySlotAtIndex(loc.Slot) : sav.BlankPKM;
        return sav.GetBoxSlotAtIndex(loc.Box, loc.Slot);
    }

    /// <summary>Writes <paramref name="pk"/> (or clears the slot when species is 0). Party stays packed.
    /// <paramref name="adapt"/> false keeps the creature's handler as edited instead of handing it to the save's
    /// trainer (used for in-place edits; moves and imports still adapt).</summary>
    public void Put(Loc loc, PKM pk, bool adapt = true)
    {
        var settings = adapt ? default : SaveFile.SetUpdateSettings.Without(EntityImportFlags.Adapt);
        Validate(loc);
        if (!loc.IsParty)
        {
            if (sav.IsBoxSlotOverwriteProtected(loc.Box, loc.Slot))
                throw new EngineException(ErrorCode.InvalidRequest, "Slot is locked.");
            sav.SetBoxSlotAtIndex(pk.Species == 0 ? sav.BlankPKM : pk, loc.Box, loc.Slot, settings);
            return;
        }
        if (pk.Species == 0)
        {
            if (loc.Slot < sav.PartyCount)
                sav.DeletePartySlot(loc.Slot);
            return;
        }
        sav.SetPartySlotAtIndex(pk, Math.Min(loc.Slot, sav.PartyCount), settings);
    }

    public JsonObject Detail(Loc loc)
    {
        var pk = Get(loc);
        var o = new JsonObject { ["box"] = loc.Box, ["slot"] = loc.Slot, ["empty"] = pk.Species == 0 };
        if (pk.Species == 0)
            return o;

        var strings = GameInfo.Strings;
        var stats = pk.Clone();
        stats.ResetPartyStats();
        var ivs = new int[6];
        var evs = new int[6];
        pk.GetIVs(ivs);
        pk.GetEVs(evs);

        var hasNature = pk.Format >= 3;
        var hasAbility = pk.Format >= 3 && sav.MaxAbilityID > 0;
        var hasHeldItem = pk.Format >= 2 && PokemonSession.HasHeldItems(sav);
        var hasFriendship = pk.Format >= 2;
        var hasBall = pk.Format >= 3 && sav.MaxBallID > 0;
        var hasMet = pk.Format >= 2;
        var evTotalMax = pk.Format >= 3 && pk is not PB7 ? EffortValues.Max510 : 0;

        o["species"] = pk.Species;
        o["species_name"] = Name(strings.Species, pk.Species);
        o["form"] = pk.Form;
        o["nickname"] = Gen3ChineseText.GetNickname(pk);
        o["is_nicknamed"] = pk.IsNicknamed;
        o["max_nickname_length"] = pk.MaxStringLengthNickname;
        o["is_egg"] = pk.IsEgg;
        o["is_shiny"] = pk.IsShiny;
        o["gender"] = pk.Gender;
        // Genders this species can have (0 male, 1 female, 2 genderless); empty when the game has no genders.
        var genders = new JsonArray();
        foreach (var g in GenderOptions(pk))
            genders.Add((JsonNode)g);
        o["genders"] = genders;
        o["level"] = pk.CurrentLevel;
        o["format"] = pk.Format;
        o["has_nature"] = hasNature;
        o["has_ability"] = hasAbility;
        o["has_held_item"] = hasHeldItem;
        o["has_friendship"] = hasFriendship;
        o["has_ball"] = hasBall;
        o["has_met_location"] = hasMet;
        o["has_sid"] = pk.Format >= 3;
        o["has_pid"] = pk.Format >= 3;
        o["nature"] = hasNature ? (int)pk.Nature : 0;
        o["nature_name"] = hasNature ? Name(strings.Natures, (int)pk.Nature) : null;
        o["held_item"] = hasHeldItem ? pk.HeldItem : 0;
        o["held_item_name"] = hasHeldItem && pk.HeldItem != 0 ? Name(strings.Item, pk.HeldItem) : null;
        o["ability"] = hasAbility ? pk.Ability : 0;
        o["ability_name"] = hasAbility ? Name(strings.Ability, pk.Ability) : null;
        o["friendship"] = hasFriendship ? pk.CurrentFriendship : 0;
        o["ball"] = hasBall ? pk.Ball : 0;
        o["ball_name"] = hasBall ? Name(strings.balllist, pk.Ball) : null;
        o["ot_name"] = Gen3ChineseText.GetOriginalTrainerName(pk);
        o["max_ot_length"] = pk.MaxStringLengthTrainer;
        // Current handler (gen 6+): the trainer holding a traded creature; empty while it is with its OT.
        o["has_handler"] = pk.Format >= 6;
        if (pk.Format >= 6)
        {
            o["ht_name"] = pk.CurrentHandler == 1 ? pk.HandlingTrainerName : "";
        }
        o["tid"] = (int)pk.DisplayTID;
        o["sid"] = (int)pk.DisplaySID;
        o["origin_game"] = (int)pk.Version;
        o["origin_game_name"] = pk.Version == 0 ? null : GameInfo.GetVersionName(pk.Version);
        o["origin_generation"] = pk.Version == 0 ? 0 : pk.Generation;
        o["met_level"] = hasMet ? pk.MetLevel : 0;
        o["met_location"] = hasMet ? (int)pk.MetLocation : 0;
        var metName = hasMet ? GameInfo.GetLocationName(false, pk.MetLocation, pk.Format, pk.Generation, pk.Version) : "";
        o["met_location_name"] = string.IsNullOrEmpty(metName) ? null : metName;
        o["exp"] = (long)pk.EXP;
        o["pid"] = pk.Format >= 3 ? pk.PID.ToString("X8") : null;
        o["ec"] = pk.Format >= 6 ? pk.EncryptionConstant.ToString("X8") : null;
        o["moves"] = new JsonArray([.. new[] { pk.Move1, pk.Move2, pk.Move3, pk.Move4 }
            .Select(m => (JsonNode)new JsonObject { ["id"] = m, ["name"] = m == 0 ? null : Name(strings.Move, m) })]);
        o["ivs"] = Stats(StatIndex.Select(i => ivs[i]));
        o["evs"] = Stats(StatIndex.Select(i => evs[i]));
        o["stats"] = Stats([stats.Stat_HPMax, stats.Stat_ATK, stats.Stat_DEF, stats.Stat_SPA, stats.Stat_SPD, stats.Stat_SPE]);
        o["max_iv"] = pk.MaxIV;
        o["max_ev"] = pk.MaxEV;
        o["ev_total_max"] = evTotalMax;
        o["is_stat_exp"] = pk.Format <= 2;
        o["max_level"] = 100;
        var slot = PokemonSession.SlotJson(sav, loc.Slot, pk, PokemonLegality.OriginFor(loc));
        o["sprite"] = slot["sprite"]!.DeepClone();
        o["sprite_fallback"] = slot["sprite_fallback"]!.DeepClone();
        // Shiny variant, so the overview can preview the shiny switch before it is applied.
        o["sprite_shiny"] = pk.IsEgg ? "b_egg" : 'b' + SpriteName.GetResourceStringSprite(pk.Species, pk.Form, pk.Gender,
            pk is IFormArgument fa ? fa.FormArgument : 0u, pk.Context, true);
        o["types"] = slot["types"]!.DeepClone();
        o["legality"] = PokemonLegality.Analyze(sav, pk, loc);
        return o;
    }

    /// <summary>Applies the simple-mode fields present in <paramref name="changes"/>; absent fields are untouched.</summary>
    public JsonObject Set(Loc loc, JsonObject changes)
    {
        var pk = Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");

        if (changes["species"] is { } sp)
        {
            var species = (ushort)Json.Int(sp, "species");
            if (species == 0 || species > sav.MaxSpeciesID)
                throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} not in this game.");
            if (species != pk.Species)
            {
                pk.Species = species;
                pk.Form = 0;
                pk.RefreshAbility(Math.Max(0, System.Numerics.BitOperations.Log2((uint)Math.Max(1, pk.AbilityNumber))));
                if (!pk.IsNicknamed)
                    pk.ClearNickname();
            }
        }
        if (changes["species"] is not null && pk.Format >= 2 && !pk.IsGenderValid())
            SetGenderKeepShiny(pk, pk.GetSaneGender());
        if (changes["gender"] is { } gen && pk.Format >= 2)
        {
            var g = (byte)Json.Int(gen, "gender");
            if (Array.IndexOf(GenderOptions(pk), g) < 0)
                throw new EngineException(ErrorCode.InvalidRequest, "Gender not possible for this species.");
            SetGenderKeepShiny(pk, g);
        }
        if (changes["level"] is { } lv)
            pk.CurrentLevel = (byte)Math.Clamp(Json.Int(lv, "level"), 1, 100);
        if (changes["nickname"] is { } nick)
        {
            var s = nick.GetValue<string>().Trim();
            Gen3ChineseText.SetNickname(pk, s);
        }
        if (changes["nature"] is { } nat && pk.Format >= 3)
        {
            var n = Json.Int(nat, "nature");
            if ((uint)n >= 25)
                throw new EngineException(ErrorCode.InvalidRequest, "Invalid nature.");
            pk.SetNature((Nature)n);
        }
        if (changes["held_item"] is { } item && pk.Format >= 2 && PokemonSession.HasHeldItems(sav))
        {
            var id = Json.Int(item, "held_item");
            if (id < 0 || id > sav.MaxItemID)
                throw new EngineException(ErrorCode.InvalidRequest, "Invalid item.");
            pk.HeldItem = id;
        }
        if (changes["ability"] is { } ab && pk.Format >= 3 && sav.MaxAbilityID > 0)
        {
            var id = Json.Int(ab, "ability");
            if (id < 0 || id > sav.MaxAbilityID)
                throw new EngineException(ErrorCode.InvalidRequest, "Invalid ability.");
            pk.Ability = id;
        }
        if (changes["ball"] is { } ball && pk.Format >= 3 && sav.MaxBallID > 0)
        {
            var id = Json.Int(ball, "ball");
            if (id <= 0 || id > sav.MaxBallID)
                throw new EngineException(ErrorCode.InvalidRequest, "Invalid ball.");
            pk.Ball = (byte)id;
        }
        if (changes["ot_name"] is { } ot)
        {
            var s = ot.GetValue<string>().Trim();
            if (s.Length > 0)
                Gen3ChineseText.SetOriginalTrainerName(pk, s);
        }
        if (changes["ht_name"] is { } ht && pk.Format >= 6)
        {
            var s = ht.GetValue<string>().Trim();
            if (s.Length > pk.MaxStringLengthTrainer)
                s = s[..pk.MaxStringLengthTrainer];
            pk.HandlingTrainerName = s;
            pk.CurrentHandler = (byte)(s.Length > 0 ? 1 : 0);
        }
        if (changes["met_level"] is { } ml && pk.Format >= 2)
            pk.MetLevel = (byte)Math.Clamp(Json.Int(ml, "met_level"), 0, 100);
        if (changes["friendship"] is { } fr && pk.Format >= 2)
            pk.CurrentFriendship = (byte)Math.Clamp(Json.Int(fr, "friendship"), 0, 255);
        if (changes["moves"] is JsonArray moves)
        {
            if (moves.Count != 4)
                throw new EngineException(ErrorCode.InvalidRequest, "Expected 4 moves.");
            Span<ushort> ids = stackalloc ushort[4];
            for (int i = 0; i < 4; i++)
            {
                var m = Json.Int(moves[i], "moves");
                if (m < 0 || m > sav.MaxMoveID)
                    throw new EngineException(ErrorCode.InvalidRequest, "Invalid move.");
                ids[i] = (ushort)m;
            }
            pk.SetMoves(ids);
            pk.HealPP();
        }
        if (changes["ivs"] is JsonArray ivs)
            SetStats(ivs, pk.MaxIV, (i, v) => pk.SetIV(i, v));
        if (changes["evs"] is JsonArray evs)
        {
            SetStats(evs, pk.MaxEV, (i, v) => pk.SetEV(i, v));
            if (pk.Format >= 3 && pk is not PB7 && evs.Sum(e => Json.Int(e, "evs")) > EffortValues.Max510)
                throw new EngineException(ErrorCode.InvalidRequest, "EV total too high.");
        }
        if (changes["is_shiny"] is { } shiny)
            pk.SetIsShiny(shiny.GetValue<bool>());

        pk.RefreshChecksum();
        if (loc.IsParty)
            pk.ResetPartyStats();
        Put(loc, pk, adapt: false);
        return Detail(loc);
    }

    /// <summary>Advanced fields of one creature (F-11), as a form the app renders generically.</summary>
    public JsonObject Fields(Loc loc)
    {
        var pk = Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        return PokemonFields.Build(sav, pk, () => { }).ToJson();
    }

    public JsonObject SetFields(Loc loc, JsonObject changes)
    {
        var pk = Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        PokemonFields.Build(sav, pk, () =>
        {
            pk.RefreshChecksum();
            if (loc.IsParty)
                pk.ResetPartyStats();
            Put(loc, pk, adapt: false);
        }).Apply(changes);
        return Fields(loc);
    }

    /// <summary>Genders the species allows: one for fixed-gender and genderless species, else male and female.</summary>
    internal static byte[] GenderOptions(PKM pk)
    {
        if (pk.Format < 2)
            return [];
        return pk.PersonalInfo.Gender switch
        {
            PersonalInfo.RatioMagicGenderless => [2],
            PersonalInfo.RatioMagicFemale => [1],
            PersonalInfo.RatioMagicMale => [0],
            _ => [0, 1],
        };
    }

    /// <summary>Sets the gender (re-rolling the PID or Attack IV where the gender derives from them) and keeps a
    /// shiny creature shiny.</summary>
    internal static void SetGenderKeepShiny(PKM pk, byte gender)
    {
        var shiny = pk.IsShiny;
        // Re-rolling for shininess can land on the other gender where both come from the PID; retry a few times.
        for (var i = 0; i < 64; i++)
        {
            pk.SetGender(gender);
            if (shiny && !pk.IsShiny)
                pk.SetIsShiny(true);
            if (pk.Gender == gender)
                return;
        }
    }

    /// <summary>Swaps two slots (or moves into an empty one). The party never ends up empty.</summary>
    public void Move(Loc from, Loc to)
    {
        if (from == to)
            return;
        var a = Get(from);
        var b = Get(to);
        if (a.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Source slot is empty.");
        if (from.IsParty && b.Species == 0 && !to.IsParty && sav.PartyCount <= 1)
            throw new EngineException(ErrorCode.InvalidRequest, "party_last");

        if (from.IsParty && to.IsParty)
        {
            // Reorder within the party: both slots are inside the packed range.
            int ti = Math.Min(to.Slot, sav.PartyCount - 1);
            var other = sav.GetPartySlotAtIndex(ti);
            sav.SetPartySlotAtIndex(a, ti);
            sav.SetPartySlotAtIndex(other, from.Slot);
            return;
        }
        // Write the destination first so deleting a party source slot cannot shift the destination.
        if (from.IsParty && b.Species == 0)
        {
            Put(to, a);
            Put(from, b);
            return;
        }
        Put(from, b);
        Put(to, a);
    }

    public void Delete(Loc loc)
    {
        var pk = Get(loc);
        if (pk.Species == 0)
            return;
        if (loc.IsParty && sav.PartyCount <= 1)
            throw new EngineException(ErrorCode.InvalidRequest, "party_last");
        Put(loc, sav.BlankPKM);
    }

    /// <summary>Stored-format entity bytes for the clipboard; import accepts them into the same save type.</summary>
    public JsonObject Export(Loc loc)
    {
        var pk = Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        var buf = new byte[sav.SIZE_STORED];
        pk.WriteEncryptedDataStored(buf);
        return new JsonObject { ["format"] = sav.PKMType.Name, ["data"] = Convert.ToBase64String(buf) };
    }

    public void Import(Loc loc, string base64)
    {
        byte[] data;
        try { data = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, "Invalid data."); }
        if (data.Length != sav.SIZE_STORED)
            throw new EngineException(ErrorCode.UnsupportedSave, "Entity does not fit this save.");
        var pk = sav.GetDecryptedPKM(data);
        if (pk.GetType() != sav.PKMType || pk.Species == 0 || !pk.ChecksumValid)
            throw new EngineException(ErrorCode.UnsupportedSave, "Entity does not fit this save.");
        if (loc.IsParty)
            pk.ResetPartyStats();
        Put(loc, pk);
    }

    /// <summary>Picker contents valid for this game, in the current game-text language.</summary>
    public JsonObject Choices()
    {
        var src = new FilteredGameDataSource(sav, GameInfo.Sources);
        var strings = GameInfo.Strings;
        // English names as search aliases, so a name typed in English matches in any app language.
        var en = GameInfo.CurrentLanguage == "en" ? null : GameInfo.GetStrings("en");
        var types = new JsonArray();
        for (int i = 0; i < strings.Types.Count && i <= (int)MoveType.Fairy; i++)
        {
            if (HasType(sav, i))
                types.Add((JsonNode)new JsonArray(i, strings.Types[i]));
        }
        return new JsonObject
        {
            ["species"] = Combo(src.Species, en?.Species),
            ["moves"] = Combo(src.Moves, en?.Move),
            ["items"] = Combo(src.Items, en?.Item),
            ["natures"] = Combo(src.Natures, en?.Natures),
            ["balls"] = Combo(src.Balls, en?.balllist),
            ["abilities"] = Combo(src.Abilities, en?.Ability),
            ["types"] = types,
            ["move_types"] = MoveTypes(sav),
            ["species_info"] = SpeciesInfo(sav),
            ["item_pouches"] = ItemPouches(sav),
        };
    }

    /// <summary>
    /// The game's bag pockets as <c>[type name, [item ids]]</c>, in bag order, for filtering the item
    /// picker by category. Storage-only pockets (PC, free space) are left out; empty when the save has no bag.
    /// </summary>
    internal static JsonArray ItemPouches(SaveFile sav)
    {
        var arr = new JsonArray();
        PlayerBag bag;
        try { bag = sav.Inventory; }
        catch (Exception) { return arr; }
        var seen = new HashSet<InventoryType>();
        foreach (var pouch in bag.Pouches)
        {
            var type = pouch.Type;
            if (type is InventoryType.None or InventoryType.PCItems or InventoryType.FreeSpace || !seen.Add(type))
                continue;
            var ids = new JsonArray();
            foreach (var id in bag.Info.GetItems(type))
            {
                if (id != 0)
                    ids.Add((JsonNode)(int)id);
            }
            if (ids.Count > 0)
                arr.Add((JsonNode)new JsonArray(type.ToString(), ids));
        }
        return arr;
    }

    /// <summary>Per species id: [type1, type2, generation introduced]; empty for ids the game lacks.</summary>
    internal static JsonArray SpeciesInfo(SaveFile sav)
    {
        var arr = new JsonArray();
        for (ushort s = 0; s <= sav.MaxSpeciesID; s++)
        {
            if (s == 0 || !sav.Personal.IsSpeciesInGame(s))
            {
                arr.Add((JsonNode)new JsonArray());
                continue;
            }
            var pi = sav.Personal[s];
            arr.Add((JsonNode)new JsonArray((int)pi.Type1, (int)pi.Type2, SpeciesGeneration(s)));
        }
        return arr;
    }

    /// <summary>Generation that introduced a national dex number (upstream keeps these limits internal).</summary>
    internal static int SpeciesGeneration(ushort species) => species switch
    {
        <= 151 => 1,
        <= 251 => 2,
        <= 386 => 3,
        <= 493 => 4,
        <= 649 => 5,
        <= 721 => 6,
        <= 809 => 7,
        <= 905 => 8,
        _ => 9,
    };

    /// <summary>Type of every move id in the save's game (index = move id), for colour coding.</summary>
    internal static JsonArray MoveTypes(SaveFile sav)
    {
        var arr = new JsonArray();
        for (ushort m = 0; m <= sav.MaxMoveID; m++)
            arr.Add((JsonNode)(m == 0 ? -1 : (int)MoveInfo.GetType(m, sav.Context)));
        return arr;
    }

    /// <summary>Whether the game has the type (Steel and Dark from gen 2, Fairy from gen 6).</summary>
    internal static bool HasType(SaveFile sav, int type) => (MoveType)type switch
    {
        MoveType.Steel or MoveType.Dark => sav.Generation >= 2,
        MoveType.Fairy => sav.Generation >= 6,
        _ => true,
    };

    private static JsonArray Combo(IEnumerable<ComboItem> items, IReadOnlyList<string>? alias)
        => new([.. items.Select(i => (JsonNode)(alias is not null && (uint)i.Value < (uint)alias.Count && alias[i.Value] != i.Text
            ? new JsonArray(i.Value, i.Text, alias[i.Value])
            : new JsonArray(i.Value, i.Text)))]);

    private static JsonArray Stats(IEnumerable<int> values) => new([.. values.Select(v => (JsonNode)v)]);

    private static void SetStats(JsonArray values, int max, Action<int, int> set)
    {
        if (values.Count != 6)
            throw new EngineException(ErrorCode.InvalidRequest, "Expected 6 values.");
        for (int i = 0; i < 6; i++)
            set(StatIndex[i], Math.Clamp(Json.Int(values[i], "stat"), 0, max));
    }

    private static string Name(IReadOnlyList<string> list, int index)
        => (uint)index < (uint)list.Count ? list[index] : index.ToString();
}

internal static class Json
{
    public static int Int(JsonObject o, string key) => Int(o[key], key);

    public static int Int(JsonNode? node, string key)
    {
        try { return node?.GetValue<int>() ?? throw new EngineException(ErrorCode.InvalidRequest, $"Missing '{key}'."); }
        catch (InvalidOperationException) { throw new EngineException(ErrorCode.InvalidRequest, $"'{key}' must be an integer."); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, $"'{key}' must be an integer."); }
    }
}
