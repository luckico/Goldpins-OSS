// SPDX-License-Identifier: GPL-3.0-or-later
using PKHeX.Core;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>Pokémon saves, backed by upstream PKHeX.Core.</summary>
public sealed class PokemonModule : IModule
{
    public const string ModuleId = "pokemon";
    public string Id => ModuleId;
    public string DisplayName => "Pokémon";
#if GOLDPINS_SWITCH
    public IReadOnlyList<string> Systems => ["gb", "gbc", "gba", "nds", "3ds", "gc", "switch"];
#else
    public IReadOnlyList<string> Systems => ["gb", "gbc", "gba", "nds", "3ds", "gc"];
#endif
    public Capabilities Capabilities => Capabilities.Read | Capabilities.Edit | Capabilities.Legality;

    public IReadOnlyList<Candidate> Identify(ReadOnlyMemory<byte> data, Hints hints)
    {
        if (data.Length == 0)
            return [];
        try
        {
            if (GcMemoryCard.IsCard(data.Span))
            {
                // One candidate per game on the card; the caller passes the chosen entry back when opening.
                return [.. GcMemoryCard.Entries(data.ToArray()).Select(e =>
                    new Candidate(Id, GcMemoryCard.GameId(e), 0.95, "memory_card", GcMemoryCard.EntryKey(e), GcMemoryCard.Title(e)))];
            }
            if (SupportedGames.TryGetSaveFile(data.ToArray(), out var sav, hints.FileName))
            {
                var confidence = sav.ChecksumsValid ? 0.95 : 0.6;
                var reason = sav.ChecksumsValid ? "recognized" : "recognized_bad_checksum";
                return [new Candidate(Id, PokemonSession.GameId(sav), confidence, reason)];
            }
            if (PkmCollectionSession.TryParseSingle(data.Span) is { } pk)
                return [new Candidate(Id, pk.Version.ToString(), 0.92, "pkm")];
            if (PkmCollectionSession.CountZipEntities(data) > 0)
                return [new Candidate(Id, "PKM_BUNDLE", 0.90, "pkm_bundle")];
            return [];
        }
        catch (Exception)
        {
            // Upstream may throw on malformed input; identification must not.
            return [];
        }
    }

    public ISession Open(byte[] data, Hints hints)
    {
        if (data.Length == 0)
            throw new EngineException(ErrorCode.CorruptSave, "Empty file.");
        if (GcMemoryCard.IsCard(data))
        {
            try
            {
                var (card, slot) = GcMemoryCard.Open(data, hints.Entry);
                return new PokemonSession(card, data, slot);
            }
            catch (EngineException) { throw; }
            catch (Exception e)
            {
                throw new EngineException(ErrorCode.CorruptSave, $"{e.GetType().Name}: {e.Message}");
            }
        }
        SaveFile? sav;
        try
        {
            if (SupportedGames.TryGetSaveFile((byte[])data.Clone(), out sav, hints.FileName))
            {
                // Gen 1-3 saves do not store version and language; upstream infers them from the file name.
                if (sav.Generation <= 3 && !string.IsNullOrEmpty(hints.FileName))
                {
                    sav.Metadata.SetExtraInfo(hints.FileName);
                    SaveLanguage.TryRevise(sav);
                }
                return new PokemonSession(sav, data);
            }
        }
        catch (EngineException) { throw; }
        catch (Exception e)
        {
            throw new EngineException(ErrorCode.CorruptSave, $"{e.GetType().Name}: {e.Message}");
        }

        if (PkmCollectionSession.TryParseSingle(data) is { } pk)
            return PkmCollectionSession.FromSingle(pk, data, hints.FileName);
        if (PkmCollectionSession.IsZip(data))
            return PkmCollectionSession.FromZip(data);

        throw new EngineException(ErrorCode.UnsupportedSave, "Not a recognized Pokémon save or file.");
    }
}
