// SPDX-License-Identifier: GPL-3.0-or-later
using System.Runtime.InteropServices;
using PKHeX.Core;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Whole GameCube memory card images (<c>.raw</c>, <c>.gcp</c>) holding Colosseum, XD or Box saves (K-24).
/// Reading uses upstream <see cref="SAV3GCMemoryCard"/>. Writing does not: upstream stamps a new modification
/// time into the directory without updating the directory checksum, so here the save blocks are replaced in a
/// copy of the card and every other byte (directory, block map, other games) stays as it was.
/// </summary>
internal static class GcMemoryCard
{
    /// <summary>Location of the selected save inside the card.</summary>
    internal sealed record Slot(SaveFileType Entry, int Offset, int Length);

    public static bool IsCard(ReadOnlySpan<byte> data) => SAV3GCMemoryCard.IsMemoryCardSize(data);

    /// <summary>Pokémon saves present on the card, in directory order. Empty when the card is invalid.</summary>
    public static IReadOnlyList<SaveFileType> Entries(byte[] data)
    {
        var card = new SAV3GCMemoryCard((byte[])data.Clone());
        var state = card.GetMemoryCardState();
        if (state is MemoryCardSaveStatus.Invalid or MemoryCardSaveStatus.NoPkmSaveGame
            or MemoryCardSaveStatus.DuplicateCOLO or MemoryCardSaveStatus.DuplicateXD or MemoryCardSaveStatus.DuplicateRSBOX)
            return [];
        var list = new List<SaveFileType>();
        if (card.HasCOLO) list.Add(SaveFileType.Colosseum);
        if (card.HasXD) list.Add(SaveFileType.XD);
        if (card.HasRSBOX) list.Add(SaveFileType.RSBox);
        return list;
    }

    public static string EntryKey(SaveFileType t) => t switch
    {
        SaveFileType.Colosseum => "colosseum",
        SaveFileType.XD => "xd",
        SaveFileType.RSBox => "rsbox",
        _ => throw new ArgumentOutOfRangeException(nameof(t)),
    };

    public static string GameId(SaveFileType t) => t switch
    {
        SaveFileType.Colosseum => nameof(GameVersion.COLO),
        SaveFileType.XD => nameof(GameVersion.XD),
        _ => nameof(GameVersion.RSBOX),
    };

    public static string Title(SaveFileType t) => GameNames.Of(t switch
    {
        SaveFileType.Colosseum => GameVersion.COLO,
        SaveFileType.XD => GameVersion.XD,
        _ => GameVersion.RSBOX,
    });

    private static SaveFileType? ParseEntry(string? key) => key switch
    {
        "colosseum" => SaveFileType.Colosseum,
        "xd" => SaveFileType.XD,
        "rsbox" => SaveFileType.RSBox,
        _ => null,
    };

    /// <summary>Opens one save on the card. Throws <see cref="EngineException"/> with a stable code.</summary>
    public static (SaveFile Save, Slot Slot) Open(byte[] data, string? entry)
    {
        var card = new SAV3GCMemoryCard((byte[])data.Clone());
        var state = card.GetMemoryCardState();
        switch (state)
        {
            case MemoryCardSaveStatus.Invalid:
                throw new EngineException(ErrorCode.CorruptSave, "Memory card header or directory is damaged.");
            case MemoryCardSaveStatus.NoPkmSaveGame:
                throw new EngineException(ErrorCode.UnsupportedSave, "No Pokémon save on this memory card.");
            case MemoryCardSaveStatus.DuplicateCOLO or MemoryCardSaveStatus.DuplicateXD or MemoryCardSaveStatus.DuplicateRSBOX:
                throw new EngineException(ErrorCode.UnsupportedSave, "Memory card holds two saves of the same game.");
        }

        var wanted = ParseEntry(entry);
        if (entry is not null && wanted is null)
            throw new EngineException(ErrorCode.InvalidRequest, $"Unknown entry '{entry}'.");
        if (wanted is { } w)
        {
            card.SelectSaveGame(w);
            if (card.SelectedGameVersion != w)
                throw new EngineException(ErrorCode.InvalidRequest, $"Entry '{entry}' is not on this memory card.");
        }
        else if (state == MemoryCardSaveStatus.MultipleSaveGame)
        {
            throw new EngineException(ErrorCode.MultipleSaves, "Memory card holds several Pokémon saves.");
        }

        var region = card.ReadSaveGameData();
        if (!MemoryMarshal.TryGetArray(region, out var segment))
            throw new EngineException(ErrorCode.Internal, "Memory card region is not array-backed.");
        var bytes = region.ToArray();
        SaveFile sav = card.SelectedGameVersion switch
        {
            SaveFileType.Colosseum => new SAV3Colosseum(bytes),
            SaveFileType.XD => new SAV3XD(bytes),
            SaveFileType.RSBox => new SAV3RSBox(bytes),
            _ => throw new EngineException(ErrorCode.UnsupportedSave, "Unsupported memory card save."),
        };
        return (sav, new Slot(card.SelectedGameVersion, segment.Offset, segment.Count));
    }

    /// <summary>Copy of <paramref name="card"/> with the slot's blocks replaced by <paramref name="inner"/>.</summary>
    public static byte[] Splice(byte[] card, Slot slot, ReadOnlySpan<byte> inner)
    {
        if (inner.Length != slot.Length)
            throw new EngineException(ErrorCode.SerializeSelfCheckFailed, "Save size changed.");
        var output = (byte[])card.Clone();
        inner.CopyTo(output.AsSpan(slot.Offset, slot.Length));
        return output;
    }

    /// <summary>The card must still parse, and the slot must reopen as the same save type with valid checksums.</summary>
    public static bool Verify(byte[] output, Slot slot, Type saveType)
    {
        try
        {
            var (check, again) = Open(output, EntryKey(slot.Entry));
            return again == slot && check.GetType() == saveType && check.ChecksumsValid;
        }
        catch (EngineException)
        {
            return false;
        }
    }
}
