// SPDX-License-Identifier: GPL-3.0-or-later
using Goldpins.Engine.Modules.Pokemon;
using PKHeX.Core;
using PKHeX.Drawing.PokeSprite;

namespace Goldpins.SpriteExport;

/// <summary>Tells which exported images only Nintendo Switch games use, so the store edition can leave them out.</summary>
internal static class StoreSprites
{
    private const int LastSpecies = 807, LastItem = 959, LastBall = 26; // Ultra Sun/Ultra Moon.

    public static Func<string, bool> SwitchOnly()
    {
        SpriteName.AllowShinySprite = true;
        // The empty slot, XD's Shadow Lugia and the Manaphy egg have names of their own.
        HashSet<string> pokemon = ["b_0", "b_249x", "b_249xs", "b_490_e"], ribbons = [];
        AddPokemon(pokemon, EntityContext.Gen1, PersonalTable.Y, PersonalTable.RB);
        AddPokemon(pokemon, EntityContext.Gen2, PersonalTable.C);
        AddPokemon(pokemon, EntityContext.Gen3, PersonalTable.E, PersonalTable.RS, PersonalTable.FR, PersonalTable.LG);
        AddPokemon(pokemon, EntityContext.Gen4, PersonalTable.HGSS, PersonalTable.Pt, PersonalTable.DP);
        AddPokemon(pokemon, EntityContext.Gen5, PersonalTable.B2W2, PersonalTable.BW);
        AddPokemon(pokemon, EntityContext.Gen6, PersonalTable.AO, PersonalTable.XY);
        AddPokemon(pokemon, EntityContext.Gen7, PersonalTable.USUM, PersonalTable.SM);
        foreach (PKM pk in new PKM[] { new PK3(), new CK3(), new XK3(), new PK4(), new PK5(), new PK6(), new PK7() })
            AddRibbons(ribbons, pk);

        return name =>
        {
            if (name.StartsWith("ribbon", StringComparison.Ordinal))
                return !ribbons.Contains(name);
            if (name.StartsWith("b_", StringComparison.Ordinal) && char.IsAsciiDigit(name[2]))
                return !pokemon.Contains(name);
            if (name.StartsWith("bitem_", StringComparison.Ordinal) && name != "bitem_tr")
                return int.TryParse(name.AsSpan(6), out var item) && item > LastItem;
            if (name.StartsWith("_ball", StringComparison.Ordinal))
                return int.TryParse(name.AsSpan(5), out var ball) && ball > LastBall;
            return name.StartsWith("alpha", StringComparison.Ordinal) || name is "bitem_tr" or "dyna" or "starter" or "sickfrostbite";
        };
    }

    private static void AddPokemon(HashSet<string> names, EntityContext context, params IPersonalTable[] tables)
    {
        var strings = GameInfo.GetStrings("en");
        for (ushort s = 1; s <= LastSpecies; s++)
        {
            // Both sources: the tables hold battle forms, the name list holds cosmetic ones.
            var forms = tables.Where(t => s <= t.MaxSpeciesID).Select(t => (int)t.GetFormEntry(s, 0).FormCount).DefaultIfEmpty(0).Max();
            if (forms == 0)
                continue;
            forms = Math.Max(forms, FormConverter.GetFormList(s, strings.Types, strings.forms, GameInfo.GenderSymbolASCII, context).Length);
            for (var f = 0; f < forms; f++)
            {
                foreach (var gender in (byte[])[0, 1])
                {
                    names.Add('b' + SpriteName.GetResourceStringSprite(s, (byte)f, gender, 0, context));
                    names.Add('b' + SpriteName.GetResourceStringSprite(s, (byte)f, gender, 0, context, shiny: true));
                }
            }
        }
    }

    private static void AddRibbons(HashSet<string> names, PKM pk)
    {
        foreach (var r in RibbonInfo.GetRibbonInfo(pk))
        {
            if (r.Type == RibbonValueType.Boolean)
                names.Add(PokemonFields.RibbonSprite(r.Name, null));
            else
                for (var v = 0; v <= r.MaxCount; v++)
                    names.Add(PokemonFields.RibbonSprite(r.Name, (r.MaxCount, v)));
        }
    }
}
