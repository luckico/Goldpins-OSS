// SPDX-License-Identifier: GPL-3.0-or-later
using System.IO.Compression;
using System.Text.Json.Nodes;
using PKHeX.Core;
using PKHeX.Drawing.PokeSprite;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Single-entity file/Showdown import-export with cross-gen conversion (F-13),
/// AOT-safe batch editing and box sorting (F-15), encounter database search/generation (F-16),
/// and Mystery Gift viewing/import/receiving (F-25) (SP-09).
/// </summary>
internal sealed class PokemonTools(SaveFile sav, PokemonEdit edit)
{
    // ---- F-13: Single Pokémon File & Showdown Import / Export ----

    public JsonObject ExportPkmFile(Loc loc)
    {
        var pk = edit.Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");

        var copy = pk.Clone();
        copy.RefreshChecksum();
        var bytes = copy.Data.ToArray();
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

    public JsonObject ImportPkmFile(Loc loc, string base64)
    {
        byte[] raw;
        try { raw = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, "Invalid base64 data."); }

        var parsed = SupportedGames.GetEntity(raw, sav.Context);
        if (parsed is null || parsed.Species == 0)
            throw new EngineException(ErrorCode.UnsupportedSave, "Unrecognized Pokémon file.");

        bool converted = false;
        string convertResult = "Success";
        PKM target = parsed;
        if (parsed.GetType() != sav.PKMType)
        {
            var conv = EntityConverter.ConvertToType(parsed, sav.PKMType, out var res);
            if (conv is null)
                throw new EngineException(ErrorCode.UnsupportedSave, $"Cannot convert {parsed.GetType().Name} to {sav.PKMType.Name}: {res}.");
            target = conv;
            converted = true;
            convertResult = res.ToString();
        }

        if (target.Species == 0 || target.Species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.UnsupportedSave, $"Species {target.Species} not supported in this game.");

        target.RefreshChecksum();
        if (loc.IsParty)
            target.ResetPartyStats();
        edit.Put(loc, target);

        return new JsonObject
        {
            ["converted"] = converted,
            ["conversion_result"] = convertResult,
            ["detail"] = edit.Detail(loc),
        };
    }

    /// <summary>
    /// Batch-imports Pokémon files (and any ZIP archives containing Pokémon files) into free box slots,
    /// starting at (<paramref name="startBox"/>, <paramref name="startSlot"/>) and wrapping across boxes.
    /// </summary>
    public JsonObject ImportPkmBatch(JsonArray files, int startBox, int startSlot = 0, bool sameGenOnly = false)
    {
        if (!sav.HasBox || sav.BoxCount <= 0)
            throw new EngineException(ErrorCode.NotAvailable, "This save has no boxes.");
        var box = Math.Clamp(startBox, 0, sav.BoxCount - 1);
        var slot = Math.Clamp(startSlot, 0, Math.Max(0, sav.BoxSlotCount - 1));

        var free = CollectFreeBoxSlots(box, slot);
        int imported = 0, skipped = 0, converted = 0;
        bool boxFull = false;

        foreach (var node in files)
        {
            if (node is not JsonObject obj)
                continue;
            byte[] raw;
            try { raw = Convert.FromBase64String(obj["data"]?.GetValue<string>() ?? ""); }
            catch (FormatException) { skipped++; continue; }

            if (PkmCollectionSession.IsZip(raw))
            {
                try
                {
                    using var ms = new MemoryStream(raw, writable: false);
                    using var zip = new ZipArchive(ms, ZipArchiveMode.Read, leaveOpen: false);
                    foreach (var entry in zip.Entries)
                    {
                        if (string.IsNullOrEmpty(entry.Name) || entry.FullName.EndsWith('/'))
                            continue;
                        var norm = entry.FullName.Replace('\\', '/').TrimStart('/');
                        if (norm.StartsWith("__MACOSX/", StringComparison.OrdinalIgnoreCase))
                            continue;
                        var baseName = norm.Contains('/') ? norm[(norm.LastIndexOf('/') + 1)..] : norm;
                        if (baseName.StartsWith('.'))
                            continue;
                        if (entry.Length <= 0 || entry.Length > 16 * 1024 * 1024 || !EntityDetection.IsSizePlausible((int)entry.Length))
                        {
                            skipped++;
                            continue;
                        }
                        using var s = entry.Open();
                        using var ems = new MemoryStream((int)entry.Length);
                        s.CopyTo(ems);
                        TryImportOne(ems.ToArray(), free, sameGenOnly, ref imported, ref skipped, ref converted, ref boxFull);
                    }
                }
                catch (Exception)
                {
                    skipped++;
                }
            }
            else
            {
                TryImportOne(raw, free, sameGenOnly, ref imported, ref skipped, ref converted, ref boxFull);
            }
        }

        return new JsonObject
        {
            ["imported"] = imported,
            ["skipped"] = skipped,
            ["converted"] = converted,
            ["box_full"] = boxFull,
        };
    }

    private Queue<Loc> CollectFreeBoxSlots(int startBox, int startSlot)
    {
        var free = new Queue<Loc>();
        void ScanBox(int b, int from, int to)
        {
            for (int s = from; s < to; s++)
            {
                if (!sav.IsBoxSlotOverwriteProtected(b, s) && sav.GetBoxSlotAtIndex(b, s).Species == 0)
                    free.Enqueue(new Loc(b, s));
            }
        }
        ScanBox(startBox, startSlot, sav.BoxSlotCount);
        for (int b = startBox + 1; b < sav.BoxCount; b++)
            ScanBox(b, 0, sav.BoxSlotCount);
        for (int b = 0; b < startBox; b++)
            ScanBox(b, 0, sav.BoxSlotCount);
        ScanBox(startBox, 0, startSlot);
        return free;
    }

    private void TryImportOne(
        byte[] raw,
        Queue<Loc> free,
        bool sameGenOnly,
        ref int imported,
        ref int skipped,
        ref int converted,
        ref bool boxFull)
    {
        if (!EntityDetection.IsSizePlausible(raw.Length))
        {
            skipped++;
            return;
        }
        var parsed = SupportedGames.GetEntity(raw, sav.Context);
        if (parsed is null || parsed.Species == 0)
        {
            skipped++;
            return;
        }
        if (free.Count == 0)
        {
            boxFull = true;
            skipped++;
            return;
        }
        PKM target = parsed;
        bool wasConverted = false;
        if (parsed.GetType() != sav.PKMType)
        {
            if (sameGenOnly)
            {
                skipped++;
                return;
            }
            var conv = EntityConverter.ConvertToType(parsed, sav.PKMType, out _);
            if (conv is null)
            {
                skipped++;
                return;
            }
            target = conv;
            wasConverted = true;
        }
        if (target.Species == 0 || target.Species > sav.MaxSpeciesID)
        {
            skipped++;
            return;
        }
        target.RefreshChecksum();
        edit.Put(free.Dequeue(), target);
        imported++;
        if (wasConverted)
            converted++;
    }

    public JsonObject ExportShowdown(Loc loc)
    {
        var pk = edit.Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");
        return new JsonObject { ["text"] = ShowdownParsing.GetShowdownText(pk) };
    }

    public JsonObject ImportShowdown(Loc loc, string text)
    {
        if (string.IsNullOrWhiteSpace(text))
            throw new EngineException(ErrorCode.InvalidRequest, "Showdown text is empty.");

        var set = new ShowdownSet(text);
        if (set.Species == 0 || set.Species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, "Could not parse a valid species for this game.");

        // Try generating a legal encounter matching the set first; fall back to blank template.
        var template = sav.BlankPKM;
        template.Species = set.Species;
        template.Form = set.Form;
        template.CurrentLevel = set.Level;

        PKM pk;
        var enc = EncounterMovesetGenerator.GenerateEncounters(template, sav, ReadOnlyMemory<ushort>.Empty).FirstOrDefault();
        if (enc is not null)
        {
            var gen = enc.ConvertToPKM(sav);
            if (gen.GetType() != sav.PKMType)
                gen = EntityConverter.ConvertToType(gen, sav.PKMType, out _) ?? sav.BlankPKM;
            pk = gen;
        }
        else
        {
            pk = sav.BlankPKM;
            pk.Species = set.Species;
            pk.Form = set.Form;
            pk.OriginalTrainerName = sav.OT;
            pk.DisplayTID = sav.DisplayTID;
            pk.DisplaySID = sav.DisplaySID;
            pk.Version = sav.Version;
            pk.Language = sav.Language;
        }

        pk.ApplySetDetails(set);
        pk.HealPP();
        pk.RefreshChecksum();
        if (loc.IsParty)
            pk.ResetPartyStats();
        edit.Put(loc, pk);

        return new JsonObject
        {
            ["detail"] = edit.Detail(loc),
            ["legality"] = PokemonLegality.Analyze(sav, pk, loc),
        };
    }

    // ---- F-15: AOT-Safe Batch Editing & Box Sorting ----

    public JsonObject BatchEdit(JsonObject req)
    {
        var action = req["action"]?.GetValue<string>()
            ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'action'.");
        var scope = req["scope"]?.GetValue<string>() ?? "box";
        var boxIndex = req["box"] is not null ? Json.Int(req, "box") : 0;

        if (action == "sort_box")
            return SortBox(boxIndex, req["sort_by"]?.GetValue<string>() ?? "species");

        var filter = req["filter"] as JsonObject;
        int? filterSpecies = filter?["species"] is { } fs ? Json.Int(fs, "species") : null;
        bool shinyOnly = filter?["shiny_only"]?.GetValue<bool>() ?? false;
        bool illegalOnly = filter?["illegal_only"]?.GetValue<bool>() ?? false;
        bool excludeEggs = filter?["exclude_eggs"]?.GetValue<bool>() ?? true;
        int? minLevel = filter?["min_level"] is { } mn ? Json.Int(mn, "min_level") : null;
        int? maxLevel = filter?["max_level"] is { } mx ? Json.Int(mx, "max_level") : null;
        int? filterType = filter?["type"] is { } ft ? Json.Int(ft, "type") : null;

        var targets = scope == "selection"
            ? ParseLocs(req["locs"] as JsonArray ?? throw new EngineException(ErrorCode.InvalidRequest, "Missing 'locs'."))
            : CollectScope(scope, boxIndex);
        int matched = 0, modified = 0, skipped = 0;

        // For delete in party, iterate backwards so indices remain valid and never empty party.
        if (action == "delete")
            targets.Reverse();

        foreach (var loc in targets)
        {
            if (!loc.IsParty && sav.IsBoxSlotOverwriteProtected(loc.Box, loc.Slot))
            {
                skipped++;
                continue;
            }
            var pk = edit.Get(loc);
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
            if (illegalOnly && PokemonLegality.IsValid(sav, pk, PokemonLegality.OriginFor(loc)))
                continue;

            matched++;
            if (action == "delete")
            {
                if (loc.IsParty && sav.PartyCount <= 1)
                {
                    skipped++;
                    continue;
                }
                edit.Delete(loc);
                modified++;
                continue;
            }

            bool changed = ApplyBatchAction(sav, pk, action, req, loc);
            if (changed)
            {
                pk.RefreshChecksum();
                if (loc.IsParty)
                    pk.ResetPartyStats();
                edit.Put(loc, pk);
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

    /// <summary>Selected slots, validated and in storage order (party first, then boxes).</summary>
    private List<Loc> ParseLocs(JsonArray locs)
    {
        var list = new List<Loc>();
        var seen = new HashSet<Loc>();
        foreach (var n in locs)
        {
            var loc = Loc.Parse(n, "locs");
            edit.Validate(loc);
            if (seen.Add(loc))
                list.Add(loc);
        }
        list.Sort((a, b) => a.Box != b.Box ? a.Box.CompareTo(b.Box) : a.Slot.CompareTo(b.Slot));
        return list;
    }

    /// <summary>Moves the selected Pokémon into the free slots of <paramref name="box"/>, in order.</summary>
    public JsonObject MoveMany(JsonArray locs, int box)
    {
        if (!sav.HasBox || (uint)box >= (uint)sav.BoxCount)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {box} out of range.");
        var sources = ParseLocs(locs).Where(l => l.IsParty || l.Box != box).ToList();
        var free = new Queue<int>();
        for (int s = 0; s < sav.BoxSlotCount; s++)
        {
            if (!sav.IsBoxSlotOverwriteProtected(box, s) && sav.GetBoxSlotAtIndex(box, s).Species == 0)
                free.Enqueue(s);
        }
        int moved = 0, skipped = 0;
        // Party slots shift when one leaves, so take them from the back.
        var party = sources.Where(l => l.IsParty).OrderByDescending(l => l.Slot);
        foreach (var loc in sources.Where(l => !l.IsParty).Concat(party))
        {
            var pk = edit.Get(loc);
            if (pk.Species == 0)
                continue;
            bool locked = !loc.IsParty && sav.IsBoxSlotOverwriteProtected(loc.Box, loc.Slot);
            if (locked || free.Count == 0 || (loc.IsParty && sav.PartyCount <= 1))
            {
                skipped++;
                continue;
            }
            edit.Move(loc, new Loc(box, free.Dequeue()));
            moved++;
        }
        return new JsonObject { ["matched"] = moved + skipped, ["modified"] = moved, ["skipped"] = skipped };
    }

    private List<Loc> CollectScope(string scope, int boxIndex)
    {
        var list = new List<Loc>();
        void AddParty()
        {
            if (!sav.HasParty) return;
            for (int i = 0; i < sav.PartyCount; i++)
                list.Add(new Loc(Loc.Party, i));
        }
        void AddBox(int b)
        {
            if (!sav.HasBox || (uint)b >= (uint)sav.BoxCount) return;
            for (int s = 0; s < sav.BoxSlotCount; s++)
                list.Add(new Loc(b, s));
        }

        switch (scope)
        {
            case "party":
                AddParty();
                break;
            case "box":
                AddBox(boxIndex);
                break;
            case "all_boxes":
                for (int b = 0; b < sav.BoxCount; b++) AddBox(b);
                break;
            case "all":
                AddParty();
                for (int b = 0; b < sav.BoxCount; b++) AddBox(b);
                break;
            default:
                throw new EngineException(ErrorCode.InvalidRequest, $"Unknown scope '{scope}'.");
        }
        return list;
    }

    internal static bool ApplyBatchAction(SaveFile sav, PKM pk, string action, JsonObject req, Loc loc)
    {
        switch (action)
        {
            case "set_level":
                var lv = (byte)Math.Clamp(Json.Int(req, "level"), 1, 100);
                if (pk.CurrentLevel == lv) return false;
                pk.CurrentLevel = lv;
                return true;
            case "max_ivs":
                Span<int> ivs = [pk.MaxIV, pk.MaxIV, pk.MaxIV, pk.MaxIV, pk.MaxIV, pk.MaxIV];
                pk.SetIVs(ivs);
                return true;
            case "clear_evs":
                Span<int> evs = [0, 0, 0, 0, 0, 0];
                pk.SetEVs(evs);
                return true;
            case "set_shiny":
                var shiny = req["shiny"]?.GetValue<bool>() ?? true;
                if (pk.IsShiny == shiny) return false;
                pk.SetIsShiny(shiny);
                return true;
            case "set_friendship":
                if (pk.Format < 2) return false;
                var fr = (byte)Math.Clamp(Json.Int(req, "friendship"), 0, 255);
                pk.CurrentFriendship = fr;
                return true;
            case "set_ball":
                if (pk.Format < 3 || sav.MaxBallID <= 0) return false;
                var ball = Math.Clamp(Json.Int(req, "ball"), 1, sav.MaxBallID);
                pk.Ball = (byte)ball;
                return true;
            case "set_ot_to_trainer":
                pk.OriginalTrainerName = sav.OT;
                pk.DisplayTID = sav.DisplayTID;
                if (pk.Format >= 3)
                    pk.DisplaySID = sav.DisplaySID;
                pk.OriginalTrainerGender = sav.Gender;
                return true;
            case "heal_pp":
                pk.HealPP();
                return true;
            case "fix_legality":
                var la = new LegalityAnalysis(pk, sav.Personal, PokemonLegality.OriginFor(loc));
                if (la.Valid) return false;
                PokemonLegality.ApplyCommonFixes(pk, la, sav);
                return true;
            default:
                throw new EngineException(ErrorCode.InvalidRequest, $"Unknown batch action '{action}'.");
        }
    }

    private JsonObject SortBox(int boxIndex, string sortBy)
    {
        if (!sav.HasBox || (uint)boxIndex >= (uint)sav.BoxCount)
            throw new EngineException(ErrorCode.InvalidRequest, $"Box {boxIndex} out of range.");

        var unlockedIndices = new List<int>();
        var list = new List<PKM>();
        for (int s = 0; s < sav.BoxSlotCount; s++)
        {
            if (sav.IsBoxSlotOverwriteProtected(boxIndex, s))
                continue;
            unlockedIndices.Add(s);
            var pk = sav.GetBoxSlotAtIndex(boxIndex, s);
            if (pk.Species != 0)
                list.Add(pk);
        }

        var strings = GameInfo.Strings.Species;
        Comparison<PKM> cmp = sortBy switch
        {
            "level" => (a, b) =>
            {
                int c = b.CurrentLevel.CompareTo(a.CurrentLevel);
                return c != 0 ? c : a.Species.CompareTo(b.Species);
            },
            "shiny" => (a, b) =>
            {
                int c = b.IsShiny.CompareTo(a.IsShiny);
                return c != 0 ? c : a.Species.CompareTo(b.Species);
            },
            "name" => (a, b) =>
            {
                var na = a.Species < strings.Count ? strings[a.Species] : "";
                var nb = b.Species < strings.Count ? strings[b.Species] : "";
                return string.Compare(na, nb, StringComparison.OrdinalIgnoreCase);
            },
            _ => (a, b) =>
            {
                int c = a.Species.CompareTo(b.Species);
                if (c != 0) return c;
                c = a.Form.CompareTo(b.Form);
                return c != 0 ? c : b.CurrentLevel.CompareTo(a.CurrentLevel);
            },
        };
        list.Sort(cmp);

        for (int i = 0; i < unlockedIndices.Count; i++)
        {
            var pk = i < list.Count ? list[i] : sav.BlankPKM;
            sav.SetBoxSlotAtIndex(pk, boxIndex, unlockedIndices[i]);
        }

        return new JsonObject
        {
            ["matched"] = list.Count,
            ["modified"] = list.Count,
            ["skipped"] = 0,
        };
    }

    // ---- F-16: Encounter Database Search & Generation ----

    public JsonObject SearchEncounters(int species, int limit = 30)
    {
        if (species < 1 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} not in this game.");

        var encounters = FindEncounters(species, Math.Clamp(limit, 1, 80));
        var strings = GameInfo.Strings;
        var outArr = new JsonArray();

        for (int i = 0; i < encounters.Count; i++)
        {
            var enc = encounters[i];
            var spName = enc.Species < strings.Species.Count ? strings.Species[enc.Species] : enc.Species.ToString();
            var locName = GameInfo.GetLocationName(enc.IsEgg, enc.Location, sav.Generation, enc.Generation, enc.Version);
            var sprite = enc.IsEgg
                ? "b_egg"
                : 'b' + SpriteName.GetResourceStringSprite(enc.Species, enc.Form, 0, 0, enc.Context, enc.IsShiny);
            var fallback = enc.IsEgg
                ? "b_egg"
                : 'b' + SpriteName.GetResourceStringSprite(enc.Species, enc.Form, 0, 0, enc.Context);

            outArr.Add((JsonNode)new JsonObject
            {
                ["index"] = i,
                ["species"] = (int)enc.Species,
                ["species_name"] = spName,
                ["form"] = (int)enc.Form,
                ["level_min"] = (int)enc.LevelMin,
                ["level_max"] = (int)enc.LevelMax,
                ["version"] = (int)enc.Version,
                ["version_name"] = enc.Version == 0 ? null : GameInfo.GetVersionName(enc.Version),
                ["location_name"] = string.IsNullOrEmpty(locName) ? null : locName,
                ["type"] = enc.Name,
                ["is_egg"] = enc.IsEgg,
                ["is_shiny"] = enc.IsShiny,
                ["sprite"] = sprite,
                ["sprite_fallback"] = fallback,
            });
        }

        return new JsonObject { ["encounters"] = outArr };
    }

    public JsonObject GenerateEncounter(int species, int encounterIndex, Loc? targetLoc, bool shiny = false)
    {
        if (species < 1 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} not in this game.");

        var encounters = FindEncounters(species, Math.Max(encounterIndex + 1, 30));
        if ((uint)encounterIndex >= (uint)encounters.Count)
            throw new EngineException(ErrorCode.InvalidRequest, "Encounter index out of range.");

        var loc = targetLoc ?? FindFirstEmptySlot()
            ?? throw new EngineException(ErrorCode.InvalidRequest, "No empty slot available.");

        var enc = encounters[encounterIndex];
        var pk = enc.ConvertToPKM(sav);
        if (pk.GetType() != sav.PKMType)
        {
            pk = EntityConverter.ConvertToType(pk, sav.PKMType, out var res)
                ?? throw new EngineException(ErrorCode.UnsupportedSave, $"Encounter conversion failed: {res}.");
        }
        if (shiny && !pk.IsShiny)
            pk.SetIsShiny(true);

        pk.HealPP();
        pk.RefreshChecksum();
        if (loc.IsParty)
            pk.ResetPartyStats();
        edit.Put(loc, pk);

        return new JsonObject
        {
            ["at"] = new JsonObject { ["box"] = loc.Box, ["slot"] = loc.Slot },
            ["detail"] = edit.Detail(loc),
            ["legality"] = PokemonLegality.Analyze(sav, pk, loc),
        };
    }

    /// <summary>Creates a Pokémon directly in <paramref name="targetLoc"/>: prefers the first legal
    /// encounter for the species in this save, falling back to a blank template with the save's trainer
    /// info and suggested moves when no native encounter exists.</summary>
    public JsonObject CreatePokemon(int species, Loc targetLoc, bool shiny = false)
    {
        if (species < 1 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} not in this game.");

        PKM? pk = null;
        var fromEncounter = false;
        var encounters = FindEncounters(species, 20);
        foreach (var enc in encounters)
        {
            try
            {
                var candidate = enc.ConvertToPKM(sav);
                if (candidate.GetType() != sav.PKMType)
                {
                    candidate = EntityConverter.ConvertToType(candidate, sav.PKMType, out _);
                }
                if (candidate is not null && candidate.Species == species)
                {
                    pk = candidate;
                    fromEncounter = true;
                    break;
                }
            }
            catch
            {
                // Try the next matching encounter before falling back to blank template.
            }
        }

        if (pk is null)
        {
            pk = sav.BlankPKM;
            pk.Species = (ushort)species;
            pk.CurrentLevel = 5;
            pk.OriginalTrainerName = sav.OT;
            pk.DisplayTID = sav.DisplayTID;
            pk.DisplaySID = sav.DisplaySID;
            pk.OriginalTrainerGender = sav.Gender;
            pk.Language = sav.Language > 0 ? sav.Language : (int)LanguageID.English;
            pk.Version = sav.Version;
            pk.Ball = (byte)Ball.Poke;
            pk.Move1 = 33; // Tackle: safe fallback move when no native encounter exists.
        }

        if (shiny && !pk.IsShiny)
            pk.SetIsShiny(true);

        pk.HealPP();
        pk.RefreshChecksum();
        if (targetLoc.IsParty)
            pk.ResetPartyStats();
        edit.Put(targetLoc, pk);

        return new JsonObject
        {
            ["at"] = new JsonObject { ["box"] = targetLoc.Box, ["slot"] = targetLoc.Slot },
            ["from_encounter"] = fromEncounter,
            ["detail"] = edit.Detail(targetLoc),
            ["legality"] = PokemonLegality.Analyze(sav, pk, targetLoc),
        };
    }

    /// <summary>What one encounter gives (F-16): fixed traits, starting moves, possible abilities and base stats.
    /// Read-only; nothing is written to the save.</summary>
    public JsonObject EncounterDetail(int species, int encounterIndex)
    {
        if (species < 1 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} not in this game.");
        var encounters = FindEncounters(species, Math.Max(encounterIndex + 1, 30));
        if ((uint)encounterIndex >= (uint)encounters.Count)
            throw new EngineException(ErrorCode.InvalidRequest, "Encounter index out of range.");

        var enc = encounters[encounterIndex];
        var strings = GameInfo.Strings;
        var pk = enc.ConvertToPKM(sav);
        if (pk.GetType() != sav.PKMType)
            pk = EntityConverter.ConvertToType(pk, sav.PKMType, out _) ?? pk;

        var o = new JsonObject
        {
            ["index"] = encounterIndex,
            ["species"] = (int)enc.Species,
            ["species_name"] = Name(strings.Species, enc.Species),
            ["form"] = (int)enc.Form,
            ["type"] = enc.Name,
            ["level_min"] = (int)enc.LevelMin,
            ["level_max"] = (int)enc.LevelMax,
            ["generation"] = (int)enc.Generation,
            ["version_name"] = enc.Version == 0 ? null : GameInfo.GetVersionName(enc.Version),
            ["is_egg"] = enc.IsEgg,
            ["types"] = PokemonSession.Types(pk),
        };
        var locName = GameInfo.GetLocationName(enc.IsEgg, enc.Location, sav.Generation, enc.Generation, enc.Version);
        o["location_name"] = string.IsNullOrEmpty(locName) ? null : locName;
        var slot = PokemonSession.SlotJson(sav, 0, pk);
        o["sprite"] = enc.IsEgg ? "b_egg" : 'b' + SpriteName.GetResourceStringSprite(enc.Species, enc.Form, 0, 0, enc.Context, enc.IsShiny);
        o["sprite_fallback"] = slot["sprite_fallback"]!.DeepClone();

        // Shiny rule: "never", "always" or null when random.
        o["shiny"] = enc is IShinyPotential sp
            ? sp.Shiny switch
            {
                Shiny.Never => "never",
                Shiny.Always or Shiny.AlwaysStar or Shiny.AlwaysSquare => "always",
                _ => null,
            }
            : null;
        o["fixed_nature"] = enc is IFixedNature fn && fn.IsFixedNature && pk.Format >= 3 ? Name(strings.Natures, (int)fn.Nature) : null;
        o["fixed_gender"] = enc is IFixedGender fg && fg.IsFixedGender && pk.Format >= 2 ? fg.Gender : null;
        o["fixed_ball"] = enc is IFixedBall fb && fb.FixedBall != Ball.None && sav.MaxBallID > 0 ? Name(strings.balllist, (int)fb.FixedBall) : null;
        o["flawless_ivs"] = enc is IFlawlessIVCount fi ? fi.FlawlessIVCount : 0;
        o["held_item"] = pk.Format >= 2 && pk.HeldItem != 0 ? Name(strings.Item, pk.HeldItem) : null;
        o["fixed_moves"] = enc is IMoveset ms && ms.Moves.HasMoves;

        var moves = new JsonArray();
        foreach (var m in new[] { pk.Move1, pk.Move2, pk.Move3, pk.Move4 })
        {
            if (m != 0)
                moves.Add((JsonNode)new JsonObject { ["id"] = m, ["name"] = Name(strings.Move, m) });
        }
        o["moves"] = moves;

        // Abilities this encounter can have (gen 3+): slot 0/1 and the hidden one, marked.
        var pi = sav.Personal.GetFormEntry(enc.Species, enc.Form);
        var abilities = new JsonArray();
        if (pk.Format >= 3 && sav.MaxAbilityID > 0 && pi is IPersonalAbility pa)
        {
            var perm = enc is IFixedAbilityNumber fa ? fa.Ability : AbilityPermission.Any12;
            var seen = new HashSet<int>();
            for (int i = 0; i < pa.AbilityCount; i++)
            {
                var id = pa.GetAbilityAtIndex(i);
                var allowed = perm switch
                {
                    AbilityPermission.Any12H => true,
                    AbilityPermission.OnlyFirst => i == 0,
                    AbilityPermission.OnlySecond => i == 1,
                    AbilityPermission.OnlyHidden => i == 2,
                    _ => i < 2,
                };
                if (id == 0 || !allowed || !seen.Add(id))
                    continue;
                abilities.Add((JsonNode)new JsonObject { ["id"] = id, ["name"] = Name(strings.Ability, id), ["hidden"] = i == 2 });
            }
        }
        o["abilities"] = abilities;
        o["base_stats"] = new JsonArray(pi.HP, pi.ATK, pi.DEF, pi.SPA, pi.SPD, pi.SPE);
        return o;
    }

    private static string Name(IReadOnlyList<string> list, int index)
        => (uint)index < (uint)list.Count ? list[index] : index.ToString();

    private List<IEncounterable> FindEncounters(int species, int limit)
    {
        var template = sav.BlankPKM;
        template.Species = (ushort)species;
        template.CurrentLevel = 100;

        var direct = new List<IEncounterable>();
        var preEvo = new List<IEncounterable>();
        var seen = new HashSet<string>();

        foreach (var enc in EncounterMovesetGenerator.GenerateEncounters(template, sav, ReadOnlyMemory<ushort>.Empty))
        {
            var key = $"{enc.Name}|{enc.Species}|{enc.Form}|{enc.Version}|{enc.Location}|{enc.LevelMin}";
            if (!seen.Add(key))
                continue;
            if (enc.Species == (ushort)species)
                direct.Add(enc);
            else
                preEvo.Add(enc);
            if (direct.Count >= limit)
                break;
        }
        direct.AddRange(preEvo);
        if (direct.Count > limit)
            direct.RemoveRange(limit, direct.Count - limit);
        return direct;
    }

    internal Loc? FindFirstEmptySlot()
    {
        if (sav.HasBox)
        {
            for (int b = 0; b < sav.BoxCount; b++)
            {
                for (int s = 0; s < sav.BoxSlotCount; s++)
                {
                    if (sav.IsBoxSlotOverwriteProtected(b, s))
                        continue;
                    if (sav.GetBoxSlotAtIndex(b, s).Species == 0)
                        return new Loc(b, s);
                }
            }
        }
        if (sav.HasParty && sav.PartyCount < 6)
            return new Loc(Loc.Party, sav.PartyCount);
        return null;
    }

    // ---- F-25: Mystery Gifts ----

    public JsonObject GetMysteryGifts()
    {
        if (sav is not IMysteryGiftStorageProvider provider)
            return new JsonObject { ["supported"] = false, ["max_count"] = 0, ["gifts"] = new JsonArray() };

        var storage = provider.MysteryGiftStorage;
        var strings = GameInfo.Strings;
        var arr = new JsonArray();

        for (int i = 0; i < storage.GiftCountMax; i++)
        {
            var g = storage.GetMysteryGift(i);
            if (g.IsEmpty)
            {
                arr.Add((JsonNode)new JsonObject { ["index"] = i, ["empty"] = true });
                continue;
            }

            var spName = g.IsEntity && g.Species < strings.Species.Count ? strings.Species[g.Species] : null;
            var itemName = g.IsItem && g.ItemID < strings.Item.Count ? strings.Item[g.ItemID] : null;
            string? sprite = null;
            string? fallback = null;
            if (g.IsEntity && g.Species > 0)
            {
                sprite = g.IsEgg
                    ? "b_egg"
                    : 'b' + SpriteName.GetResourceStringSprite(g.Species, g.Form, 0, 0, g.Context, g.IsShiny);
                fallback = g.IsEgg
                    ? "b_egg"
                    : 'b' + SpriteName.GetResourceStringSprite(g.Species, g.Form, 0, 0, g.Context);
            }

            arr.Add((JsonNode)new JsonObject
            {
                ["index"] = i,
                ["empty"] = false,
                ["card_id"] = g.CardID,
                ["title"] = g.CardTitle,
                ["gift_type"] = g.Type,
                ["is_pokemon"] = g.IsEntity,
                ["is_item"] = g.IsItem,
                ["is_used"] = g.GiftUsed,
                ["species"] = g.IsEntity ? (int)g.Species : 0,
                ["species_name"] = spName,
                ["form"] = g.IsEntity ? (int)g.Form : 0,
                ["level"] = g.IsEntity ? (int)g.Level : 0,
                ["is_shiny"] = g.IsEntity && g.IsShiny,
                ["item"] = g.IsItem ? g.ItemID : 0,
                ["item_name"] = itemName,
                ["sprite"] = sprite,
                ["sprite_fallback"] = fallback,
            });
        }

        return new JsonObject
        {
            ["supported"] = true,
            ["max_count"] = storage.GiftCountMax,
            ["gifts"] = arr,
        };
    }

    public JsonObject ImportMysteryGift(int index, string base64, string? extension)
    {
        if (sav is not IMysteryGiftStorageProvider provider)
            throw new EngineException(ErrorCode.NotAvailable, "Save does not support Mystery Gifts.");
        var storage = provider.MysteryGiftStorage;
        if ((uint)index >= (uint)storage.GiftCountMax)
            throw new EngineException(ErrorCode.InvalidRequest, $"Gift slot {index} out of range.");

        byte[] raw;
        try { raw = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, "Invalid base64 data."); }

        var ext = string.IsNullOrWhiteSpace(extension) ? "" : (extension.StartsWith('.') ? extension : "." + extension);
        var gift = string.IsNullOrEmpty(ext)
            ? MysteryGift.GetMysteryGift(raw)
            : MysteryGift.GetMysteryGift(raw, ext);
        if (gift is null || !SupportedGames.Contains(gift.Context))
            throw new EngineException(ErrorCode.UnsupportedSave, "Unrecognized Mystery Gift file.");

        storage.SetMysteryGift(index, gift);
        return GetMysteryGifts();
    }

    public JsonObject DeleteMysteryGift(int index)
    {
        if (sav is not IMysteryGiftStorageProvider provider)
            throw new EngineException(ErrorCode.NotAvailable, "Save does not support Mystery Gifts.");
        var storage = provider.MysteryGiftStorage;
        if ((uint)index >= (uint)storage.GiftCountMax)
            throw new EngineException(ErrorCode.InvalidRequest, $"Gift slot {index} out of range.");

        var current = storage.GetMysteryGift(index);
        current.Clear();
        storage.SetMysteryGift(index, current);
        return GetMysteryGifts();
    }

    public JsonObject ReceiveMysteryGift(int index, Loc? targetLoc)
    {
        if (sav is not IMysteryGiftStorageProvider provider)
            throw new EngineException(ErrorCode.NotAvailable, "Save does not support Mystery Gifts.");
        var storage = provider.MysteryGiftStorage;
        if ((uint)index >= (uint)storage.GiftCountMax)
            throw new EngineException(ErrorCode.InvalidRequest, $"Gift slot {index} out of range.");

        var gift = storage.GetMysteryGift(index);
        if (gift.IsEmpty || !gift.IsEntity)
            throw new EngineException(ErrorCode.InvalidRequest, "Gift does not contain a Pokémon.");

        var loc = targetLoc ?? FindFirstEmptySlot()
            ?? throw new EngineException(ErrorCode.InvalidRequest, "No empty slot available.");

        var pk = gift.ConvertToPKM(sav);
        if (pk.GetType() != sav.PKMType)
        {
            pk = EntityConverter.ConvertToType(pk, sav.PKMType, out var res)
                ?? throw new EngineException(ErrorCode.UnsupportedSave, $"Cannot convert gift Pokémon: {res}.");
        }
        pk.HealPP();
        pk.RefreshChecksum();
        if (loc.IsParty)
            pk.ResetPartyStats();
        edit.Put(loc, pk);

        return new JsonObject
        {
            ["at"] = new JsonObject { ["box"] = loc.Box, ["slot"] = loc.Slot },
            ["detail"] = edit.Detail(loc),
            ["legality"] = PokemonLegality.Analyze(sav, pk, loc),
        };
    }
}
