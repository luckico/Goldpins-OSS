// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;

namespace Goldpins.Engine.Tests;

/// <summary>
/// The full edition takes Nintendo Switch games; the store edition refuses them at every way in
/// (run with <c>-p:GoldpinsEdition=store</c>). See SupportedGames.
/// </summary>
[Collection(EngineLanguage.Name)]
public class EditionTests
{
#if GOLDPINS_SWITCH
    private static readonly bool Switch = true;
#else
    private static readonly bool Switch = false;
#endif

    public static TheoryData<GameVersion> SwitchGames =>
        [GameVersion.GP, GameVersion.GE, GameVersion.SW, GameVersion.SH, GameVersion.BD, GameVersion.SP, GameVersion.PLA, GameVersion.SL, GameVersion.VL, GameVersion.ZA];

    public static TheoryData<string> SwitchSaves =>
        ["gen7b/letsgo-pikachu.bin", "gen7b/letsgo-eevee.bin", "gen8/openhome-sword.main", "gen8/shield.main", "gen8/bdsp.bin",
            "gen8/legends-arceus.main", "gen9/scarlet.main", "gen9/violet.main", "gen9/legends-za.main"];

    private static PKM Entity(GameVersion v)
    {
        var pk = BlankSaveFile.Get(v).BlankPKM;
        pk.Species = 25;
        pk.Version = v; // Upstream tells Let's Go files from the 3DS ones by their origin game.
        pk.CurrentLevel = 5;
        pk.RefreshChecksum();
        return pk;
    }

    [Fact]
    public void SystemsAndMarkerNameTheEdition()
    {
        var systems = Fixtures.Ok(EngineApi.ListModules()).AsArray().Single(m => m!["id"]!.GetValue<string>() == "pokemon")!["systems"]!.AsArray();
        Assert.Equal(Switch, systems.Any(s => s!.GetValue<string>() == "switch"));
        Assert.Contains(systems, s => s!.GetValue<string>() == "3ds");
        Assert.Equal(Switch ? "full" : "store", Fixtures.Ok(EngineApi.Version())["edition"]!.GetValue<string>());
    }

    [Theory]
    [MemberData(nameof(SwitchSaves))]
    public void SwitchSavesOpenOnlyInTheFullEdition(string path)
    {
        if (Fixtures.External(path) is not { } data)
            return; // Optional local fixtures.
        var named = Fixtures.Ok(EngineApi.Identify(data, null)).AsArray().Any(c => c!["module"]!.GetValue<string>() == "pokemon");
        Assert.Equal(Switch, named);
        var opened = EngineApi.Open(data, "pokemon", null);
        if (Switch)
            EngineApi.Close(Fixtures.Ok(opened)["handle"]!.GetValue<long>());
        else
            Assert.Equal(ErrorCode.UnsupportedSave, Fixtures.ErrorCodeOf(opened));
    }

    [Theory]
    [MemberData(nameof(SwitchGames))]
    public void SwitchPokemonFilesAreTakenOnlyByTheFullEdition(GameVersion version)
    {
        var data = Entity(version).Data.ToArray();
        Assert.Equal(Switch, SupportedGames.GetEntity(data) is not null);

        // The library skips them, or lists them.
        var sav = BlankSaveFile.Get(GameVersion.US);
        using var session = new PokemonSession(sav, sav.Data.ToArray());
        var file = new JsonObject { ["name"] = $"test.{Entity(version).Extension}", ["data"] = Convert.ToBase64String(data) };
        var read = session.Call(new JsonObject { ["op"] = "library_read", ["files"] = new JsonArray(file) });
        Assert.Equal(Switch ? 0 : 1, read!["skipped"]!.GetValue<int>());
    }

    [Theory]
    [InlineData(GameVersion.RD)]
    [InlineData(GameVersion.C)]
    [InlineData(GameVersion.E)]
    [InlineData(GameVersion.CXD)]
    [InlineData(GameVersion.Pt)]
    [InlineData(GameVersion.B2)]
    [InlineData(GameVersion.OR)]
    [InlineData(GameVersion.US)]
    public void RetroGamesAreInBothEditions(GameVersion version)
    {
        Assert.True(SupportedGames.Contains(BlankSaveFile.Get(version).Context));
        if (version is not (GameVersion.RD or GameVersion.C or GameVersion.CXD))
            Assert.NotNull(SupportedGames.GetEntity(Entity(version).Data.ToArray(), BlankSaveFile.Get(version).Context));
    }

    [Fact]
    public void SwitchGiftIsTakenOnlyByTheFullEdition()
    {
        Assert.Equal(Switch, SupportedGames.Contains(new WC8().Context));
        Assert.Equal(Switch, SupportedGames.Contains(new WC9().Context));
        Assert.True(SupportedGames.Contains(new WC7().Context));
    }

    /// <summary>The origin-game list of a Pokémon ends with the 3DS games in the store edition.</summary>
    [Fact]
    public void OriginGamesFollowTheEdition()
    {
        Assert.Equal(Switch, SupportedGames.Contains(GameVersion.SW));
        Assert.Equal(Switch, SupportedGames.Contains(GameVersion.GP));
        Assert.True(SupportedGames.Contains(GameVersion.UM));
        Assert.True(SupportedGames.Contains(GameVersion.C));
    }
}
