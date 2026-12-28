// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using PKHeX.Core;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>Legality analysis, localized reports, and common auto-fixes (SP-07 / F-14).</summary>
internal static class PokemonLegality
{
    public static StorageSlotType OriginFor(Loc loc) =>
        loc.IsParty ? StorageSlotType.Party : StorageSlotType.Box;

    public static bool IsValid(SaveFile sav, PKM pk, StorageSlotType origin)
    {
        if (pk.Species == 0)
            return true;
        try
        {
            return new LegalityAnalysis(pk, sav.Personal, origin).Valid;
        }
        catch (Exception)
        {
            return false;
        }
    }

    public static JsonObject Analyze(SaveFile sav, PKM pk, Loc loc)
    {
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");

        var origin = OriginFor(loc);
        var la = new LegalityAnalysis(pk, sav.Personal, origin);
        var lang = GameInfo.CurrentLanguage;
        var ctx = LegalityLocalizationContext.Create(la, lang);

        var items = new JsonArray();
        foreach (var chk in la.Results)
        {
            if (chk.Valid && chk.Judgement == Severity.Valid)
                continue;
            items.Add((JsonNode)new JsonObject
            {
                ["valid"] = chk.Valid,
                ["severity"] = chk.Judgement.ToString().ToLowerInvariant(),
                ["identifier"] = chk.Identifier.ToString(),
                ["message"] = ctx.Humanize(chk, verbose: false),
            });
        }

        // Also surface invalid moves and relearn moves explicitly.
        var moves = la.Info.Moves;
        for (int i = 0; i < moves.Length; i++)
        {
            if (!moves[i].Valid)
            {
                items.Add((JsonNode)new JsonObject
                {
                    ["valid"] = false,
                    ["severity"] = moves[i].Judgement.ToString().ToLowerInvariant(),
                    ["identifier"] = "Move",
                    ["message"] = ctx.FormatMove(moves[i], i + 1, pk.Context),
                });
            }
        }
        var relearn = la.Info.Relearn;
        for (int i = 0; i < relearn.Length; i++)
        {
            if (!relearn[i].Valid)
            {
                items.Add((JsonNode)new JsonObject
                {
                    ["valid"] = false,
                    ["severity"] = relearn[i].Judgement.ToString().ToLowerInvariant(),
                    ["identifier"] = "RelearnMove",
                    ["message"] = ctx.FormatRelearn(relearn[i], i + 1),
                });
            }
        }

        var report = ctx.Report(verbose: false);
        var verboseReport = ctx.Report(verbose: true);
        var enc = la.EncounterMatch;
        var encName = enc is EncounterInvalid ? null : enc.Name;

        return new JsonObject
        {
            ["valid"] = la.Valid,
            ["parsed"] = la.Parsed,
            ["encounter"] = encName,
            ["report"] = report,
            ["verbose_report"] = verboseReport,
            ["items"] = items,
        };
    }

    /// <summary>
    /// Applies safe common legality fixes in place (moves, relearn moves, PP, EVs, ball, friendship,
    /// met data, hyper training, ribbons, checksum). If <paramref name="regenerate"/> is true and the
    /// entity is still invalid, regenerates from a matching legal encounter while preserving species/level/shiny.
    /// </summary>
    public static JsonObject Fix(SaveFile sav, PokemonEdit edit, Loc loc, bool regenerate = false)
    {
        var pk = edit.Get(loc);
        if (pk.Species == 0)
            throw new EngineException(ErrorCode.InvalidRequest, "Slot is empty.");

        var origin = OriginFor(loc);
        var la = new LegalityAnalysis(pk, sav.Personal, origin);
        if (la.Valid)
        {
            var already = Analyze(sav, pk, loc);
            already["fixed"] = false;
            return already;
        }

        ApplyCommonFixes(pk, la, sav);

        la = new LegalityAnalysis(pk, sav.Personal, origin);
        if (!la.Valid && regenerate)
        {
            var regen = TryRegenerateLegal(sav, pk);
            if (regen is not null)
                pk = regen;
        }

        pk.RefreshChecksum();
        if (loc.IsParty)
            pk.ResetPartyStats();
        edit.Put(loc, pk);

        var result = Analyze(sav, pk, loc);
        result["fixed"] = true;
        return result;
    }

    internal static void ApplyCommonFixes(PKM pk, LegalityAnalysis la, SaveFile sav)
    {
        // 1. Clamp EV total to 510 for Gen 3+ (except LGPE).
        if (pk.Format >= 3 && pk is not PB7 && pk.EVTotal > EffortValues.Max510)
        {
            Span<int> evs = stackalloc int[6];
            pk.GetEVs(evs);
            int remaining = EffortValues.Max510;
            for (int i = 0; i < 6; i++)
            {
                evs[i] = Math.Clamp(evs[i], 0, Math.Min(pk.MaxEV, remaining));
                remaining -= evs[i];
            }
            pk.SetEVs(evs);
        }

        // 2. Fix invalid relearn moves first, then current moves and PP.
        bool badRelearn = false;
        foreach (var r in la.Info.Relearn)
        {
            if (!r.Valid) { badRelearn = true; break; }
        }
        if (badRelearn)
            pk.SetRelearnMoves(la);

        bool badMove = false;
        foreach (var m in la.Info.Moves)
        {
            if (!m.Valid) { badMove = true; break; }
        }
        if (badMove)
        {
            Span<ushort> suggested = stackalloc ushort[4];
            la.GetMoveSet(suggested, false);
            if (suggested[0] != 0)
                pk.SetMoves(suggested);
        }
        pk.HealPP();

        // 3. Fix ball if invalid.
        if (la.Results.Any(r => !r.Valid && r.Identifier == CheckIdentifier.Ball))
        {
            if (pk.Format >= 3)
                pk.Ball = (byte)Ball.Poke;
        }

        // 4. Fix friendship if invalid.
        if (la.Results.Any(r => !r.Valid && r.Identifier == CheckIdentifier.Misc) && pk.Format >= 2 && pk.CurrentFriendship < pk.PersonalInfo.BaseFriendship)
        {
            pk.CurrentFriendship = pk.PersonalInfo.BaseFriendship;
        }

        // 5. Fix met location / level if invalid and a suggestion exists.
        if (la.Results.Any(r => !r.Valid && (r.Identifier == CheckIdentifier.Encounter || r.Identifier == CheckIdentifier.Level)))
        {
            var sug = EncounterSuggestion.GetSuggestedMetInfo(pk);
            if (sug is not null)
            {
                pk.MetLocation = sug.Location;
                pk.MetLevel = sug.LevelMin;
                var minLv = EncounterSuggestion.GetLowestLevel(pk, sug.LevelMin);
                if (pk.CurrentLevel < minLv)
                    pk.CurrentLevel = minLv;
            }
        }

        // 6. Fix ribbons / hyper training / memories when flagged.
        if (la.Results.Any(r => !r.Valid && r.Identifier == CheckIdentifier.Ribbon))
            RibbonApplicator.RemoveAllValidRibbons(la);

        if (pk is IHyperTrain && la.Results.Any(r => !r.Valid && r.Identifier == CheckIdentifier.IVs))
            pk.SetSuggestedHyperTrainingData();

        if (pk is ITrainerMemories && la.Results.Any(r => !r.Valid && r.Identifier == CheckIdentifier.Memory))
            pk.ClearMemories();

        if (pk.Species != 0 && pk.CurrentLevel < 1)
            pk.CurrentLevel = 1;

        pk.RefreshChecksum();
    }

    internal static PKM? TryRegenerateLegal(SaveFile sav, PKM pk)
    {
        var template = sav.BlankPKM;
        template.Species = pk.Species;
        template.Form = pk.Form;
        template.CurrentLevel = pk.CurrentLevel;

        var enc = EncounterMovesetGenerator.GenerateEncounters(template, sav, ReadOnlyMemory<ushort>.Empty).FirstOrDefault();
        if (enc is null)
            return null;

        var generated = enc.ConvertToPKM(sav);
        if (generated.GetType() != sav.PKMType)
        {
            var conv = EntityConverter.ConvertToType(generated, sav.PKMType, out _);
            if (conv is null)
                return null;
            generated = conv;
        }

        if (pk.CurrentLevel > generated.CurrentLevel)
            generated.CurrentLevel = pk.CurrentLevel;
        if (pk.IsShiny && !generated.IsShiny)
            generated.SetIsShiny(true);
        if (pk.IsNicknamed && !string.IsNullOrWhiteSpace(pk.Nickname))
            generated.SetNickname(pk.Nickname);

        generated.HealPP();
        generated.RefreshChecksum();
        return generated;
    }
}
