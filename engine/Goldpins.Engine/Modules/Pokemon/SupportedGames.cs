// SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics.CodeAnalysis;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Which games this build of the engine accepts. Chosen at compile time (MSBuild property GoldpinsEdition):
/// <c>full</c> takes everything upstream reads; <c>store</c>, for the App Store and Google Play, is a retro save
/// editor and refuses Nintendo Switch saves, Pokémon and gifts. There is no runtime switch between the two.
/// </summary>
internal static class SupportedGames
{
#if GOLDPINS_SWITCH
    public const string Edition = "full";

    public static bool Contains(EntityContext context) => true;

    public static bool Contains(GameVersion version) => true;
#else
    public const string Edition = "store";

    // An allow-list, so formats upstream adds later stay out until someone decides otherwise. Let's Go is Gen7b.
    public static bool Contains(EntityContext context) => context is EntityContext.Gen1 or EntityContext.Gen2
        or EntityContext.Gen3 or EntityContext.Gen4 or EntityContext.Gen5 or EntityContext.Gen6 or EntityContext.Gen7;

    /// <summary>Origin games a Pokémon can name: the stored ids before Let's Go, without GO.</summary>
    public static bool Contains(GameVersion version) => version is < GameVersion.GP and not GameVersion.GO;
#endif

    public static bool TryGetSaveFile(Memory<byte> data, [NotNullWhen(true)] out SaveFile? sav, string? name = null)
    {
        if (SaveUtil.TryGetSaveFile(data, out sav, name) && Contains(sav.Context))
            return true;
        sav = null;
        return false;
    }

    /// <summary>A single-Pokémon file of a supported game, or null.</summary>
    public static PKM? GetEntity(byte[] data, EntityContext prefer = EntityContext.None)
        => EntityFormat.GetFromBytes(data, prefer) is { } pk && Contains(pk.Context) ? pk : null;
}
