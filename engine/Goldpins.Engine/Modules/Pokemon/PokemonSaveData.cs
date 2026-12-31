// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>Trainer info, bag/inventory, Pokédex, daycare, and box naming (SP-08 / F-20..F-23).</summary>
internal sealed class PokemonSaveData(SaveFile sav)
{
    // ---- F-20: Trainer Info ----

    public JsonObject GetTrainer()
    {
        var (hasBadges, badges, badgeCount) = ReadBadges();
        return new JsonObject
        {
            ["name"] = Gen3ChineseText.GetTrainerName(sav),
            ["max_name_length"] = sav.MaxStringLengthTrainer,
            ["gender"] = (int)sav.Gender,
            ["tid"] = (int)sav.DisplayTID,
            ["sid"] = (int)sav.DisplaySID,
            ["has_sid"] = sav.Generation >= 3,
            ["money"] = (long)sav.Money,
            ["max_money"] = sav.MaxMoney,
            ["played_hours"] = sav.PlayedHours,
            ["played_minutes"] = sav.PlayedMinutes,
            ["played_seconds"] = sav.PlayedSeconds,
            ["language"] = sav.Language,
            ["has_badges"] = hasBadges,
            ["badges"] = badges,
            ["badge_count"] = badgeCount,
            ["badge_images"] = new JsonArray([.. BadgeImages().Select(i => (JsonNode)i)]),
            ["game_name"] = GameNames.Of(sav.Version),
            ["generation"] = sav.Generation,
            ["seen_count"] = sav.HasPokeDex ? sav.SeenCount : 0,
            ["caught_count"] = sav.HasPokeDex ? sav.CaughtCount : 0,
            ["max_species"] = (int)sav.MaxSpeciesID,
            ["has_pokedex"] = sav.HasPokeDex,
        };
    }

    public JsonObject SetTrainer(JsonObject changes)
    {
        if (changes["name"] is { } nameNode)
        {
            var s = nameNode.GetValue<string>().Trim();
            if (s.Length == 0 || s.Length > sav.MaxStringLengthTrainer)
                throw new EngineException(ErrorCode.InvalidRequest, "Invalid trainer name.");
            Gen3ChineseText.SetTrainerName(sav, s);
        }
        if (changes["gender"] is { } gNode)
        {
            var g = Json.Int(gNode, "gender");
            sav.Gender = (byte)(g == 1 ? 1 : 0);
        }
        if (changes["tid"] is { } tidNode)
        {
            var tid = (uint)Math.Max(0, Json.Int(tidNode, "tid"));
            sav.DisplayTID = tid;
        }
        if (changes["sid"] is { } sidNode && sav.Generation >= 3)
        {
            var sid = (uint)Math.Max(0, Json.Int(sidNode, "sid"));
            sav.DisplaySID = sid;
        }
        if (changes["money"] is { } mNode)
        {
            var m = Math.Clamp(mNode.GetValue<long>(), 0, sav.MaxMoney);
            sav.Money = (uint)m;
        }
        if (changes["played_hours"] is { } hNode)
            sav.PlayedHours = Math.Clamp(Json.Int(hNode, "played_hours"), 0, 9999);
        if (changes["played_minutes"] is { } minNode)
            sav.PlayedMinutes = Math.Clamp(Json.Int(minNode, "played_minutes"), 0, 59);
        if (changes["played_seconds"] is { } secNode)
            sav.PlayedSeconds = Math.Clamp(Json.Int(secNode, "played_seconds"), 0, 59);
        if (changes["badges"] is { } bNode)
            WriteBadges(Json.Int(bNode, "badges"));

        return GetTrainer();
    }

    /// <summary>Badge image id (assets/badges/badge_N.png) for each badge bit, in bit order; empty when unknown.</summary>
    private int[] BadgeImages() => sav switch
    {
        SAV1 => [1, 2, 3, 4, 5, 6, 7, 8],
        SAV2 or SAV4HGSS => [9, 10, 11, 12, 13, 14, 15, 16, 1, 2, 3, 4, 5, 6, 7, 8],
        SAV3FRLG => [1, 2, 3, 4, 5, 6, 7, 8],
        SAV3 => [17, 18, 19, 20, 21, 22, 23, 24],
        SAV4Sinnoh => [25, 26, 27, 28, 29, 30, 31, 32],
        SAV5B2W2 => [34, 35, 36, 37, 38, 39, 41, 42],
        SAV5 => [33, 34, 36, 37, 38, 39, 40, 41],
        SAV6XY => [43, 44, 45, 46, 47, 48, 49, 50],
        SAV6AO => [17, 18, 19, 20, 21, 22, 23, 24],
#if GOLDPINS_SWITCH
        SAV8SWSH s when s.Version == GameVersion.SH => [51, 52, 53, 55, 56, 58, 59, 60],
        SAV8SWSH => [51, 52, 53, 54, 56, 57, 59, 60],
#endif
        _ => [],
    };

    private (bool hasBadges, int value, int count) ReadBadges() => sav switch
    {
        SAV1 s1 => (true, s1.Badges, 8),
        SAV2 s2 => (true, s2.Badges, 16),
        SAV3 s3 => (true, s3.Badges, 8),
        SAV4HGSS s4h => (true, s4h.Badges16, 16),
        SAV4Sinnoh s4s => (true, s4s.Badges, 8),
        SAV5 s5 => (true, s5.Misc.Badges, 8),
        SAV6XY s6x => (true, s6x.Misc.Badges, 8),
        SAV6AO s6a => (true, s6a.Misc.Badges, 8),
#if GOLDPINS_SWITCH
        SAV8SWSH s8 => (true, s8.Badges, 8),
#endif
        _ => (false, 0, 0),
    };

    private void WriteBadges(int value)
    {
        switch (sav)
        {
            case SAV1 s1: s1.Badges = value & 0xFF; break;
            case SAV2 s2: s2.Badges = value & 0xFFFF; break;
            case SAV3 s3: s3.Badges = value & 0xFF; break;
            case SAV4HGSS s4h: s4h.Badges16 = value & 0xFFFF; break;
            case SAV4Sinnoh s4s: s4s.Badges = (byte)(value & 0xFF); break;
            case SAV5 s5: s5.Misc.Badges = value & 0xFF; break;
            case SAV6XY s6x: s6x.Misc.Badges = value & 0xFF; break;
            case SAV6AO s6a: s6a.Misc.Badges = value & 0xFF; break;
#if GOLDPINS_SWITCH
            case SAV8SWSH s8: s8.Badges = value & 0xFF; break;
#endif
        }
    }

    // ---- F-21: Bag / Inventory ----

    public JsonObject GetBag()
    {
        PlayerBag bag;
        try { bag = sav.Inventory; }
        catch (Exception)
        {
            return new JsonObject { ["has_bag"] = false, ["pouches"] = new JsonArray() };
        }
        var strings = GameInfo.Strings.GetItemStrings(sav.Context, sav.Version);
        var pouchesJson = new JsonArray();

        for (int p = 0; p < bag.Pouches.Count; p++)
        {
            var pouch = bag.Pouches[p];
            var itemsJson = new JsonArray();
            for (int i = 0; i < pouch.Items.Length; i++)
            {
                var item = pouch.Items[i];
                if (item.Index == 0 && item.Count == 0)
                    continue;
                itemsJson.Add((JsonNode)new JsonObject
                {
                    ["slot"] = i,
                    ["id"] = item.Index,
                    ["name"] = ItemName(strings, item.Index),
                    ["count"] = item.Count,
                });
            }

            var validIds = bag.Info.GetItems(pouch.Type);
            var validJson = new JsonArray();
            foreach (var id in validIds)
            {
                if (id == 0) continue;
                var name = ItemName(strings, id);
                if (string.IsNullOrWhiteSpace(name)) continue;
                validJson.Add((JsonNode)new JsonArray((int)id, name));
            }

            pouchesJson.Add((JsonNode)new JsonObject
            {
                ["index"] = p,
                ["type"] = pouch.Type.ToString(),
                ["max_count"] = pouch.MaxCount,
                ["capacity"] = pouch.Items.Length,
                ["items"] = itemsJson,
                ["valid_items"] = validJson,
            });
        }

        return new JsonObject
        {
            ["has_bag"] = bag.Pouches.Count > 0,
            ["pouches"] = pouchesJson,
        };
    }

    public JsonObject SetBagPouch(int pouchIndex, JsonArray items)
    {
        var bag = sav.Inventory;
        if ((uint)pouchIndex >= (uint)bag.Pouches.Count)
            throw new EngineException(ErrorCode.InvalidRequest, $"Pouch {pouchIndex} out of range.");

        var pouch = bag.Pouches[pouchIndex];
        var list = new List<(int id, int count)>();
        foreach (var node in items)
        {
            if (node is not JsonObject obj) continue;
            var id = Json.Int(obj, "id");
            var count = Json.Int(obj, "count");
            if (id <= 0 || count <= 0) continue;
            count = bag.Clamp(pouch.Type, id, count);
            list.Add((id, count));
        }

        for (int i = 0; i < pouch.Items.Length; i++)
        {
            if (i < list.Count)
            {
                pouch.Items[i].Index = list[i].id;
                pouch.Items[i].Count = list[i].count;
            }
            else
            {
                pouch.Items[i].Clear();
            }
        }

        bag.CopyTo(sav);
        return GetBag();
    }

    public JsonObject GiveAllPouchItems(int pouchIndex, int count)
    {
        var bag = sav.Inventory;
        if ((uint)pouchIndex >= (uint)bag.Pouches.Count)
            throw new EngineException(ErrorCode.InvalidRequest, $"Pouch {pouchIndex} out of range.");

        var pouch = bag.Pouches[pouchIndex];
        var validIds = bag.Info.GetItems(pouch.Type);
        int slot = 0;
        foreach (var id in validIds)
        {
            if (id == 0 || slot >= pouch.Items.Length)
                continue;
            var clamped = bag.Clamp(pouch.Type, id, count <= 0 ? pouch.MaxCount : count);
            if (clamped <= 0)
                continue;
            pouch.Items[slot].Index = id;
            pouch.Items[slot].Count = clamped;
            slot++;
        }
        for (int i = slot; i < pouch.Items.Length; i++)
            pouch.Items[i].Clear();

        bag.CopyTo(sav);
        return GetBag();
    }

    private static string ItemName(ReadOnlySpan<string> strings, int id) =>
        (uint)id < (uint)strings.Length ? strings[id] : $"#{id}";

    // ---- F-22: Pokédex ----

    public JsonObject GetPokedex()
    {
        if (!sav.HasPokeDex)
        {
            return new JsonObject
            {
                ["has_pokedex"] = false,
                ["max_species"] = 0,
                ["seen_count"] = 0,
                ["caught_count"] = 0,
                ["entries"] = new JsonArray(),
            };
        }

        var strings = GameInfo.Strings.Species;
        var entries = new JsonArray();
        int max = sav.MaxSpeciesID;
        for (ushort s = 1; s <= max; s++)
        {
#if GOLDPINS_SWITCH
            if (!IsInPokedex(s))
                continue;
#endif
            var seen = sav.GetSeen(s);
            var caught = sav.GetCaught(s);
            var name = s < strings.Count ? strings[s] : $"#{s}";
            entries.Add((JsonNode)new JsonObject
            {
                ["species"] = (int)s,
                ["name"] = name,
                ["seen"] = seen,
                ["caught"] = caught,
            });
        }

        return new JsonObject
        {
            ["has_pokedex"] = true,
            ["max_species"] = entries.Count,
            ["seen_count"] = sav.SeenCount,
            ["caught_count"] = sav.CaughtCount,
            ["entries"] = entries,
        };
    }

#if GOLDPINS_SWITCH
    private bool IsInPokedex(ushort s) => sav switch
    {
        SAV8SWSH s8 => s8.Zukan.DexLookup.ContainsKey(s),
        SAV8LA => PokedexSave8a.GetDexIndex(PokedexType8a.Hisui, s) != 0,
        SAV9SV s9 => s9.Personal.IsSpeciesInGame(s) && s9.Zukan.GetDexIndex(s).Index != 0,
        SAV9ZA s9a => s9a.Personal.IsSpeciesInGame(s),
        _ => true,
    };

#endif
    public JsonObject SetPokedexEntry(int species, bool seen, bool caught)
    {
        if (!sav.HasPokeDex)
            throw new EngineException(ErrorCode.NotAvailable, "Save has no Pokédex.");
        if (species < 1 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} out of range.");

        var s = (ushort)species;
        if (caught)
            seen = true;
        ApplyPokedexEntry(s, seen, caught);
        return new JsonObject
        {
            ["species"] = species,
            ["seen"] = sav.GetSeen(s),
            ["caught"] = sav.GetCaught(s),
            ["seen_count"] = sav.SeenCount,
            ["caught_count"] = sav.CaughtCount,
        };
    }

    private void ApplyPokedexEntry(ushort s, bool seen, bool caught)
    {
        switch (sav)
        {
            case SAV4 s4:
                if (!seen)
                {
                    s4.Dex.SetCaught(s, false);
                    s4.Dex.SetSeen(s, false);
                }
                else
                {
                    s4.Dex.SetSeen(s, true);
                    s4.Dex.SetCaught(s, caught);
                }
                return;
            case SAV5 s5:
                if (!seen)
                {
                    s5.Zukan.SetCaught(s, false);
                    s5.Zukan.ClearSeen(s);
                }
                else
                {
                    if (!s5.Zukan.GetSeen(s))
                    {
                        byte g = (byte)(s5.Personal[s].RandomGender() & 1);
                        s5.Zukan.SetSeen(s, g, false, true);
                        if (!s5.Zukan.GetDisplayedAny(s))
                            s5.Zukan.SetDisplayed(s, g, false, true);
                    }
                    s5.Zukan.SetCaught(s, caught);
                }
                return;
            case SAV6XY s6xy:
                ApplyZukan6(s6xy.Blocks.Zukan, s, seen, caught, () => s6xy.SetSeen(s, true));
                return;
            case SAV6AO s6ao:
                ApplyZukan6(s6ao.Blocks.Zukan, s, seen, caught, () => s6ao.SetSeen(s, true));
                return;
            case SAV7 s7:
                s7.Zukan.SetSeen(s, seen);
                s7.Zukan.SetCaught(s, caught);
                return;
#if GOLDPINS_SWITCH
            case SAV7b s7b:
                s7b.Zukan.SetSeen(s, seen);
                s7b.Zukan.SetCaught(s, caught);
                return;
            case SAV8SWSH s8:
                if (!seen)
                {
                    s8.Zukan.ClearDexEntryAll(s);
                }
                else if (caught)
                {
                    s8.Zukan.SetDexEntryAll(s);
                }
                else
                {
                    s8.Zukan.SetCaught(s, false);
                    if (!s8.Zukan.GetSeen(s))
                        s8.Zukan.SetSeenRegion(s, 0, 0, true);
                }
                return;
            case SAV8BS s8b:
                s8b.Zukan.SetState(s, caught ? ZukanState8b.Caught : (seen ? ZukanState8b.Seen : ZukanState8b.None));
                return;
            case SAV8LA s8a:
                ApplyPokedex8a(s8a, s, seen, caught);
                return;
            case SAV9SV s9:
                if (!seen)
                    s9.Zukan.ClearDexEntryAll(s);
                else if (caught)
                    s9.Zukan.SetDexEntryAll(s);
                else
                {
                    if (s9.Zukan.GetCaught(s))
                        s9.Zukan.ClearDexEntryAll(s);
                    var formCount = s9.Personal[s].FormCount;
                    if (s9.Zukan.GetRevision() == (int)DexBlockMode9.Paldea)
                        s9.Zukan.DexPaldea.SeenAll(s, formCount, true, false);
                    else
                        s9.Zukan.DexKitakami.SeenAll(s, formCount, true, false);
                }
                return;
            case SAV9ZA s9a:
                if (!seen)
                    s9a.Zukan.ClearDexEntryAll(s);
                else if (caught)
                    s9a.Zukan.SetDexEntryAll(s);
                else
                {
                    if (s9a.Zukan.GetCaught(s))
                        s9a.Zukan.ClearDexEntryAll(s);
                    s9a.Zukan.GetEntry(s).SetIsFormSeen(0, true);
                }
                return;
#endif
            default:
                sav.SetSeen(s, seen);
                sav.SetCaught(s, caught);
                return;
        }
    }

    public JsonObject PokedexBatch(string action)
    {
        if (!sav.HasPokeDex)
            throw new EngineException(ErrorCode.NotAvailable, "Save has no Pokédex.");

        int max = sav.MaxSpeciesID;
        switch (action)
        {
            case "seen_all":
                switch (sav)
                {
                    case SAV4 s4: s4.Dex.SeenAll(); break;
                    case SAV5 s5: s5.Zukan.SeenAll(false); break;
                    case SAV6XY s6xy: s6xy.Blocks.Zukan.SeenAll(false); break;
                    case SAV6AO s6ao: s6ao.Blocks.Zukan.SeenAll(false); break;
                    case SAV7 s7: s7.Zukan.SeenAll(); break;
#if GOLDPINS_SWITCH
                    case SAV7b s7b: s7b.Zukan.SeenAll(); break;
                    case SAV8SWSH s8: s8.Zukan.SeenAll(); break;
                    case SAV8BS s8b: s8b.Zukan.SeenAll(); break;
                    case SAV9SV s9:
                        s9.Zukan.SeenAll();
                        if (IsInPokedex((ushort)max) && !s9.GetSeen((ushort)max))
                            ApplyPokedexEntry((ushort)max, true, s9.GetCaught((ushort)max));
                        break;
                    case SAV9ZA s9a: s9a.Zukan.SeenAll(); break;
#endif
                    default:
                        for (ushort s = 1; s <= max; s++)
#if GOLDPINS_SWITCH
                            if (IsInPokedex(s)) ApplyPokedexEntry(s, true, sav.GetCaught(s));
#else
                            ApplyPokedexEntry(s, true, sav.GetCaught(s));
#endif
                        break;
                }
                break;
            case "caught_all":
                switch (sav)
                {
                    case SAV4 s4: s4.Dex.CaughtAll(); break;
                    case SAV5 s5:
                        s5.Zukan.SeenAll(false);
                        s5.Zukan.CaughtAll((LanguageID)s5.Language, false);
                        break;
                    case SAV6XY s6xy:
                        s6xy.Blocks.Zukan.SeenAll(false);
                        s6xy.Blocks.Zukan.CaughtAll((LanguageID)s6xy.Language, false);
                        break;
                    case SAV6AO s6ao:
                        s6ao.Blocks.Zukan.SeenAll(false);
                        s6ao.Blocks.Zukan.CaughtAll((LanguageID)s6ao.Language, false);
                        break;
                    case SAV7 s7: s7.Zukan.CaughtAll(); break;
#if GOLDPINS_SWITCH
                    case SAV7b s7b: s7b.Zukan.CaughtAll(); break;
                    case SAV8SWSH s8: s8.Zukan.CaughtAll(); break;
                    case SAV8BS s8b: s8b.Zukan.CaughtAll(); break;
                    case SAV9SV s9: s9.Zukan.CaughtAll(); break;
                    case SAV9ZA s9a: s9a.Zukan.CaughtAll(); break;
#endif
                    default:
                        for (ushort s = 1; s <= max; s++)
#if GOLDPINS_SWITCH
                            if (IsInPokedex(s)) ApplyPokedexEntry(s, true, true);
#else
                            ApplyPokedexEntry(s, true, true);
#endif
                        break;
                }
                break;
            case "clear_all":
                switch (sav)
                {
                    case SAV4 s4: s4.Dex.SeenNone(); break;
                    case SAV5 s5:
                        s5.Zukan.CaughtNone();
                        s5.Zukan.SeenNone();
                        break;
                    case SAV6XY s6xy:
                        s6xy.Blocks.Zukan.CaughtNone();
                        s6xy.Blocks.Zukan.SeenNone();
                        break;
                    case SAV6AO s6ao:
                        s6ao.Blocks.Zukan.CaughtNone();
                        s6ao.Blocks.Zukan.SeenNone();
                        break;
                    case SAV7 s7: s7.Zukan.SeenNone(); break;
#if GOLDPINS_SWITCH
                    case SAV7b s7b: s7b.Zukan.SeenNone(); break;
                    case SAV8SWSH s8: s8.Zukan.SeenNone(); break;
                    case SAV8BS s8b: s8b.Zukan.SeenNone(); break;
                    case SAV9SV s9: s9.Zukan.SeenNone(); break;
                    case SAV9ZA s9a: s9a.Zukan.SeenNone(); break;
#endif
                    default:
                        for (ushort s = 1; s <= max; s++)
#if GOLDPINS_SWITCH
                            if (IsInPokedex(s)) ApplyPokedexEntry(s, false, false);
#else
                            ApplyPokedexEntry(s, false, false);
#endif
                        break;
                }
                break;
            default:
                throw new EngineException(ErrorCode.InvalidRequest, $"Unknown Pokédex action '{action}'.");
        }

        return new JsonObject
        {
            ["seen_count"] = sav.SeenCount,
            ["caught_count"] = sav.CaughtCount,
        };
    }

    private static void ApplyZukan6(Zukan6 zukan, ushort s, bool seen, bool caught, Action setDefaultSeen)
    {
        if (!seen)
        {
            zukan.SetCaught(s, false);
            zukan.ClearSeen(s);
        }
        else
        {
            if (!zukan.GetSeen(s))
                setDefaultSeen();
            zukan.SetCaught(s, caught);
        }
    }

#if GOLDPINS_SWITCH
    private static void ApplyPokedex8a(SAV8LA s8a, ushort s, bool seen, bool caught)
    {
        if (PokedexSave8a.GetDexIndex(PokedexType8a.Hisui, s) == 0)
            return;

        var dex = s8a.PokedexSave;
        var formCount = s8a.Personal[s].FormCount;
        byte firstForm = 0;
        for (byte f = 0; f < formCount; f++)
        {
            if (s8a.Personal[s, f].IsPresentInGame)
            {
                firstForm = f;
                break;
            }
        }

        if (!seen)
        {
            const uint kZukan8a = 0x02168706;
            new PokedexSaveData(s8a.Blocks.GetBlock(kZukan8a).Raw).GetResearchEntry(s).HasEverBeenUpdated = false;
            for (byte f = 0; f < formCount; f++)
            {
                dex.SetPokeSeenInWildFlags(s, f, 0);
                dex.SetPokeObtainFlags(s, f, 0);
                dex.SetPokeCaughtInWildFlags(s, f, 0);
            }
            return;
        }

        dex.SetPokeHasBeenUpdated(s);
        if (!dex.HasAnyPokeSeenInWildFlags(s, firstForm))
            dex.SetPokeSeenInWildFlags(s, firstForm, 1);

        if (caught)
        {
            if (!dex.HasAnyPokeObtainFlags(s, firstForm))
                dex.SetPokeObtainFlags(s, firstForm, 1);
        }
        else
        {
            for (byte f = 0; f < formCount; f++)
            {
                dex.SetPokeObtainFlags(s, f, 0);
                dex.SetPokeCaughtInWildFlags(s, f, 0);
            }
        }
    }

#endif
    // ---- F-23: Misc Save Data (Box Names, Daycare) ----

    public JsonObject GetMisc()
    {
        var canRenameBoxes = sav is IBoxDetailName;
        var boxNames = new JsonArray();
        for (int i = 0; i < sav.BoxCount; i++)
            boxNames.Add((JsonNode?)Gen3ChineseText.GetBoxName(sav, i));

        var daycare = new JsonArray();
        if (sav is IDaycareStorage dc)
        {
            for (int i = 0; i < dc.DaycareSlotCount; i++)
            {
                var occupied = dc.IsDaycareOccupied(i);
                var entry = new JsonObject { ["slot"] = i, ["occupied"] = occupied };
                if (occupied)
                {
                    try
                    {
                        var raw = dc.GetDaycareSlot(i);
                        var pk = sav.GetDecryptedPKM(raw.ToArray());
                        if (pk.Species != 0)
                        {
                            var slotInfo = PokemonSession.SlotJson(sav, i, pk, StorageSlotType.Daycare);
                            entry["species"] = slotInfo["species"]?.DeepClone();
                            entry["species_name"] = slotInfo["species_name"]?.DeepClone();
                            entry["level"] = slotInfo["level"]?.DeepClone();
                            entry["nickname"] = slotInfo["nickname"]?.DeepClone();
                            entry["is_shiny"] = slotInfo["is_shiny"]?.DeepClone();
                            entry["sprite"] = slotInfo["sprite"]?.DeepClone();
                            entry["sprite_fallback"] = slotInfo["sprite_fallback"]?.DeepClone();
                        }
                    }
                    catch (Exception)
                    {
                        // Daycare slot unreadable in this save variant; keep occupied flag only.
                    }
                }
                daycare.Add((JsonNode)entry);
            }
        }

        return new JsonObject
        {
            ["can_rename_boxes"] = canRenameBoxes,
            ["box_names"] = boxNames,
            ["has_daycare"] = sav is IDaycareStorage,
            ["daycare"] = daycare,
        };
    }

    public JsonObject SetBoxName(int box, string name)
    {
        if (sav is not IBoxDetailName writer)
            throw new EngineException(ErrorCode.NotAvailable, "Box renaming is not supported for this save.");
        if ((uint)box >= (uint)sav.BoxCount)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {box} out of range.");
        Gen3ChineseText.SetBoxName(sav, box, name.Trim());
        return new JsonObject
        {
            ["box"] = box,
            ["name"] = Gen3ChineseText.GetBoxName(sav, box) ?? name.Trim(),
        };
    }
}
