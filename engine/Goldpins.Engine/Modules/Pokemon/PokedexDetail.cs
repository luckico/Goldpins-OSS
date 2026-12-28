// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Per-species Pokédex detail (K-31): what each generation records beyond seen and caught — genders and shiny
/// variants seen, forms, languages, display choices and, in Legends: Arceus, research tasks and size records.
/// Mirrors upstream's Pokédex editors; every flag is read and written through upstream.
/// </summary>
internal sealed class PokedexDetail(SaveFile sav)
{
    /// <summary>Whether this save has more than the plain seen/caught pair.</summary>
#if GOLDPINS_SWITCH
    public bool Supported => sav is SAV4 or SAV5 or SAV6XY or SAV6AO or SAV7 or SAV7b or SAV8SWSH or SAV8BS or SAV8LA or SAV9SV or SAV9ZA;
#else
    public bool Supported => sav is SAV4 or SAV5 or SAV6XY or SAV6AO or SAV7;
#endif

    public JsonObject Get(int species) => Build(Check(species)).ToJson();

    public JsonObject Set(int species, JsonObject changes)
    {
        var sp = Check(species);
        Build(sp).Apply(changes);
        return Build(sp).ToJson();
    }

    public JsonObject Act(int species, string action)
    {
        var sp = Check(species);
        Build(sp).Run(action);
        return Build(sp).ToJson();
    }

    private ushort Check(int species)
    {
        if (!Supported)
            throw new EngineException(ErrorCode.NotAvailable, "This game keeps no Pokédex details.");
        if (species <= 0 || species > sav.MaxSpeciesID)
            throw new EngineException(ErrorCode.InvalidRequest, $"Species {species} out of range.");
        return (ushort)species;
    }

    private Form Build(ushort species)
    {
        Fields.Context = sav.Context;
        var f = new Form();
        switch (sav)
        {
            case SAV4 s4: Gen4(f, s4, species); break;
            case SAV5 s5: Gen56(f, species, s5.Zukan.GetCaught, s5.Zukan.SetCaught, s5.Zukan.GetSeen, s5.Zukan.SetSeen,
                s5.Zukan.GetDisplayed, s5.Zukan.SetDisplayed, s5.Zukan.GetFormIndex(species), s5.Zukan.GetFormFlag, s5.Zukan.SetFormFlag,
                species <= 493 ? 7 : 0, s5.Zukan.GetLanguageFlag, s5.Zukan.SetLanguageFlag);
                break;
            case SAV6XY xy:
            {
                var z = xy.Zukan;
                Gen56(f, species, z.GetCaught, z.SetCaught, z.GetSeen, z.SetSeen, z.GetDisplayed, z.SetDisplayed,
                    z.GetFormIndex(species), z.GetFormFlag, z.SetFormFlag, 7, z.GetLanguageFlag, z.SetLanguageFlag);
                if (species <= (int)Species.Genesect)
                    f.Sections[0].Fields.Add(Fields.Bool("foreign", () => z.GetForeignFlag(species), v => z.SetForeignFlag(species, v), "DexForeign"));
                break;
            }
            case SAV6AO ao:
            {
                var z = ao.Zukan;
                Gen56(f, species, z.GetCaught, z.SetCaught, z.GetSeen, z.SetSeen, z.GetDisplayed, z.SetDisplayed,
                    z.GetFormIndex(species), z.GetFormFlag, z.SetFormFlag, 7, z.GetLanguageFlag, z.SetLanguageFlag);
                f.Sections[0].Fields.Add(Fields.Int("count_seen", () => z.GetCountSeen(species), v => z.SetCountSeen(species, (ushort)v), 0, ushort.MaxValue, "DexCountSeen"));
                f.Sections[0].Fields.Add(Fields.Int("count_obtained", () => z.GetCountObtained(species), v => z.SetCountObtained(species, (ushort)v), 0, ushort.MaxValue, "DexCountObtained"));
                break;
            }
#if GOLDPINS_SWITCH
            case SAV7b gg: Gen7(f, gg.Zukan, species); break;
#endif
            case SAV7 s7: Gen7(f, s7.Zukan, species); break;
#if GOLDPINS_SWITCH
            case SAV8SWSH swsh: Gen8(f, swsh.Zukan, species); break;
            case SAV8BS bs: Gen8b(f, bs.Zukan, species); break;
            case SAV8LA la: Gen8a(f, la, species); break;
            case SAV9SV sv: Gen9(f, sv, species); break;
            case SAV9ZA za: Gen9a(f, za, species); break;
#endif
        }
#if GOLDPINS_SWITCH
        if (sav is not SAV8LA)
            AddEntryActions(f, species);
#else
        AddEntryActions(f, species);
#endif
        return f;
    }

    private void AddEntryActions(Form f, ushort species)
    {
        if (f.Sections.Count == 0)
            return;
        var lang = (LanguageID)sav.Language;
        (Action Complete, Action Clear)? ops = sav switch
        {
            SAV4 s => (() => s.Dex.SetDexEntryAll(species), () => s.Dex.ClearDexEntryAll(species)),
            SAV5 s => (() => s.Zukan.GiveAll(species, true, true, lang, true), () => { s.Zukan.GiveAll(species, false, true, lang, true); s.Zukan.SetCaught(species, false); }),
            SAV6XY s => (() => s.Zukan.GiveAll(species, true, true, lang, true), () => { s.Zukan.GiveAll(species, false, true, lang, true); s.Zukan.SetCaught(species, false); }),
            SAV6AO s => (() => s.Zukan.GiveAll(species, true, true, lang, true), () => { s.Zukan.GiveAll(species, false, true, lang, true); s.Zukan.SetCaught(species, false); }),
#if GOLDPINS_SWITCH
            SAV7b s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
#endif
            SAV7 s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
#if GOLDPINS_SWITCH
            SAV8SWSH s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
            SAV8BS s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
            SAV9SV s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
            SAV9ZA s => (() => s.Zukan.SetDexEntryAll(species, true), () => s.Zukan.ClearDexEntryAll(species)),
#endif
            _ => null,
        };
        if (ops is not { } o)
            return;
        var sec = f.Sections[0];
        sec.Actions.Add(new FormAction { Id = "complete", Label = "DexCompleteEntry", Run = o.Complete });
        sec.Actions.Add(new FormAction { Id = "clear", Label = "DexClearEntry", Confirm = true, Run = o.Clear });
    }

    // ---- Shared pieces ----

    private static readonly string[] Regions4 = ["DexMale", "DexFemale", "DexShinyMale", "DexShinyFemale"];

    /// <summary>Language names as each language writes itself.</summary>
    private static string LanguageName(LanguageID id) => id switch
    {
        LanguageID.Japanese => "日本語",
        LanguageID.English => "English",
        LanguageID.French => "Français",
        LanguageID.Italian => "Italiano",
        LanguageID.German => "Deutsch",
        LanguageID.Spanish => "Español",
        LanguageID.SpanishL => "Español (Latinoamérica)",
        LanguageID.Korean => "한국어",
        LanguageID.ChineseS => "简体中文",
        LanguageID.ChineseT => "繁體中文",
        _ => id.ToString(),
    };

    /// <summary>Order of the language bits in gen 5 to 7 (and the indexes gen 8 uses).</summary>
    private static readonly LanguageID[] DexLanguages =
    [
        LanguageID.Japanese, LanguageID.English, LanguageID.French, LanguageID.Italian, LanguageID.German,
        LanguageID.Spanish, LanguageID.Korean, LanguageID.ChineseS, LanguageID.ChineseT,
    ];

    private string[] FormNames(ushort species)
    {
        var forms = FormConverter.GetFormList(species, GameInfo.Strings.types, GameInfo.Strings.forms, GameInfo.GenderSymbolUnicode, sav.Context);
        if (forms.Length == 0)
            return [""];
        if (forms[0].Length == 0)
            forms[0] = GameInfo.Strings.types[0]; // Upstream's "Normal" for the base form.
        return forms;
    }

    private (bool Male, bool Female) Genders(ushort species)
    {
        var pi = sav.Personal[species];
        return (!pi.OnlyFemale, !(pi.OnlyMale || pi.Genderless));
    }

    private static List<(int, string)> FormOptions(string[] forms) => [.. forms.Select((n, i) => (i, n))];

    // ---- Gen 4 ----

    private void Gen4(Form f, SAV4 s4, ushort species)
    {
        var dex = s4.Dex;
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("seen", () => dex.GetSeen(species), v =>
        {
            if (v) dex.SetSeen(species);
            else dex.ClearSeen(species);
        }, "DexSeen"));
        main.Fields.Add(Fields.Bool("caught", () => dex.GetCaught(species), v => dex.SetCaught(species, v), "DexCaught"));

        // Gen 4 remembers which gender was seen first and whether the other one was seen too.
        var (male, female) = Genders(species);
        if (male && female)
        {
            var g = f.Add("dex_gender");
            g.Fields.Add(Fields.Options("gender_first", () => dex.GetSeenGenderFirst(species), v =>
            {
                var both = !dex.GetSeenSingleGender(species);
                dex.SetSeenGenderFirst(species, v);
                dex.SetSeenGenderSecond(species, both ? v ^ 1 : v);
            }, [(0, "♂"), (1, "♀")], "DexGenderFirst"));
            g.Fields.Add(Fields.Bool("gender_both", () => !dex.GetSeenSingleGender(species), v =>
            {
                var first = dex.GetSeenGenderFirst(species);
                dex.SetSeenGenderSecond(species, v ? first ^ 1 : first);
            }, "DexGenderBoth"));
        }

        var forms = dex.GetForms(species);
        if (forms.Length > 0)
        {
            var names = Zukan4.GetFormNames4Dex(species);
            var sec = f.Add("dex_forms_seen");
            for (var i = 0; i < names.Length; i++)
            {
                var form = (byte)i;
                sec.Fields.Add(Fields.Bool($"form{i}", () => dex.GetForms(species).AsSpan().Contains(form), v =>
                {
                    // The game lists forms in the order they were seen; new ones go to the end.
                    var list = dex.GetForms(species).Where(x => x != Zukan4.FORM_NONE && x != form).ToList();
                    if (v) list.Add(form);
                    var arr = Enumerable.Repeat(Zukan4.FORM_NONE, dex.GetForms(species).Length).ToArray();
                    for (var k = 0; k < list.Count && k < arr.Length; k++) arr[k] = list[k];
                    dex.SetForms(species, arr);
                }, "DexForm", names[i]));
            }
        }

        if (dex.HasLanguage(species))
        {
            // Bit order of gen 4: Japanese, English, French, German, Italian, Spanish.
            LanguageID[] order = [LanguageID.Japanese, LanguageID.English, LanguageID.French, LanguageID.German, LanguageID.Italian, LanguageID.Spanish];
            var sec = f.Add("dex_languages");
            for (var i = 0; i < order.Length; i++)
            {
                var bit = i;
                sec.Fields.Add(Fields.Bool($"lang{i}", () => dex.GetLanguageBitIndex(species, bit), v => dex.SetLanguageBitIndex(species, bit, v), "DexLanguage", LanguageName(order[i])));
            }
        }
    }

    // ---- Gen 5, 6 ----

    private void Gen56(Form f, ushort species,
        Func<ushort, bool> getCaught, Action<ushort, bool> setCaught,
        Func<ushort, int, bool> getSeen, Action<ushort, int, bool> setSeen,
        Func<ushort, int, bool> getShown, Action<ushort, int, bool> setShown,
        (ushort Index, byte Count) formIndex, Func<int, int, bool> getForm, Action<int, int, bool> setForm,
        int languages, Func<ushort, int, bool> getLang, Action<ushort, int, bool> setLang)
        => Gen56Core(f, species, getCaught, setCaught, getSeen, setSeen, getShown, setShown, formIndex, getForm, setForm, languages, getLang, setLang);

    private void Gen56(Form f, ushort species,
        Func<ushort, bool> getCaught, Action<ushort, bool> setCaught,
        Func<ushort, int, bool> getSeen, Action<ushort, int, bool> setSeen,
        Func<ushort, int, bool> getShown, Action<ushort, int, bool> setShown,
        (byte Index, byte Count) formIndex, Func<int, int, bool> getForm, Action<int, int, bool> setForm,
        int languages, Func<ushort, int, bool> getLang, Action<ushort, int, bool> setLang)
        => Gen56Core(f, species, getCaught, setCaught, getSeen, setSeen, getShown, setShown, (formIndex.Index, formIndex.Count), getForm, setForm, languages, getLang, setLang);

    private void Gen56Core(Form f, ushort species,
        Func<ushort, bool> getCaught, Action<ushort, bool> setCaught,
        Func<ushort, int, bool> getSeen, Action<ushort, int, bool> setSeen,
        Func<ushort, int, bool> getShown, Action<ushort, int, bool> setShown,
        (ushort Index, byte Count) formIndex, Func<int, int, bool> getForm, Action<int, int, bool> setForm,
        int languages, Func<ushort, int, bool> getLang, Action<ushort, int, bool> setLang)
    {
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("caught", () => getCaught(species), v => setCaught(species, v), "DexCaught"));
        var (male, female) = Genders(species);
        bool Allowed(int r) => r % 2 == 0 ? male : female;

        var seen = f.Add("dex_seen");
        var shown = f.Add("dex_shown");
        for (var r = 0; r < 4; r++)
        {
            if (!Allowed(r))
                continue;
            var region = r;
            seen.Fields.Add(Fields.Bool($"seen{r}", () => getSeen(species, region), v => setSeen(species, region, v), Regions4[r]));
            shown.Fields.Add(Fields.Bool($"shown{r}", () => getShown(species, region), v => setShown(species, region, v), Regions4[r]));
        }

        if (formIndex.Count > 0)
        {
            var names = FormNames(species);
            var fs = f.Add("dex_forms_seen");
            var fd = f.Add("dex_forms_shown");
            for (var i = 0; i < formIndex.Count && i < names.Length; i++)
            {
                var bit = formIndex.Index + i;
                fs.Fields.Add(Fields.Bool($"form{i}.seen", () => getForm(bit, 0), v => setForm(bit, 0, v), "DexForm", names[i]));
                fs.Fields.Add(Fields.Bool($"form{i}.seen_shiny", () => getForm(bit, 1), v => setForm(bit, 1, v), "DexFormShiny", names[i]));
                fd.Fields.Add(Fields.Bool($"form{i}.shown", () => getForm(bit, 2), v => setForm(bit, 2, v), "DexForm", names[i]));
                fd.Fields.Add(Fields.Bool($"form{i}.shown_shiny", () => getForm(bit, 3), v => setForm(bit, 3, v), "DexFormShiny", names[i]));
            }
        }

        if (languages > 0)
        {
            var sec = f.Add("dex_languages");
            for (var i = 0; i < languages; i++)
            {
                var li = i;
                sec.Fields.Add(Fields.Bool($"lang{i}", () => getLang(species, li), v => setLang(species, li, v), "DexLanguage", LanguageName(DexLanguages[i])));
            }
        }
    }

    // ---- Gen 7 (Sun/Moon, Ultra, Let's Go) ----

    private void Gen7(Form f, Zukan7 z, ushort species)
    {
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("caught", () => z.GetCaught(species), v => z.SetCaught(species, v), "DexCaught"));
        var (male, female) = Genders(species);
        bool Allowed(int r) => r % 2 == 0 ? male : female;
        var names = FormNames(species);

        void Entry(int index, string? formName, string prefix)
        {
            var bitSpecies = (ushort)(index + 1);
            var seen = f.Add("dex_seen", formName);
            var shown = f.Add("dex_shown", formName);
            for (var r = 0; r < 4; r++)
            {
                if (!Allowed(r))
                    continue;
                var region = r;
                seen.Fields.Add(Fields.Bool($"{prefix}seen{r}", () => z.GetSeen(bitSpecies, region), v => z.SetSeen(bitSpecies, region, v), Regions4[r]));
                shown.Fields.Add(Fields.Bool($"{prefix}shown{r}", () => z.GetDisplayed(index, region), v => z.SetDisplayed(index, region, v), Regions4[r]));
            }
        }

        Entry(species - 1, names.Length > 1 ? names[0] : null, "");
        var fc = sav.Personal[species].FormCount;
        for (byte form = 1; form < fc && form < names.Length; form++)
        {
            var idx = z.GetEntryIndex(species, form);
            if (idx == species - 1)
                continue;
            Entry(idx, names[form], $"f{form}.");
        }

        var langs = f.Add("dex_languages");
        for (var i = 0; i < DexLanguages.Length; i++)
        {
            var li = i;
            langs.Fields.Add(Fields.Bool($"lang{i}", () => z.GetLanguageFlag(species - 1, li), v => z.SetLanguageFlag(species - 1, li, v), "DexLanguage", LanguageName(DexLanguages[i])));
        }

        if (z is Zukan7b gg)
        {
            // Let's Go keeps the smallest and largest one caught.
            var sizes = f.Add("dex_sizes");
            foreach (var group in Enum.GetValues<DexSizeType>())
            {
                var g = group;
                if (!gg.GetSizeData(g, species, 0, out _, out _, out _))
                    continue;
                var label = $"@Dex{g}"; // Translated by the app, like the "Dex*" labels.
                sizes.Fields.Add(Fields.Int($"size.{g}.h", () => { gg.GetSizeData(g, species, 0, out var h, out _, out _); return h; },
                    v => { gg.GetSizeData(g, species, 0, out _, out var w, out var fl); gg.SetSizeData(g, species, 0, (byte)v, w, fl); }, 0, 255, "DexHeight", label));
                sizes.Fields.Add(Fields.Int($"size.{g}.w", () => { gg.GetSizeData(g, species, 0, out _, out var w, out _); return w; },
                    v => { gg.GetSizeData(g, species, 0, out var h, out _, out var fl); gg.SetSizeData(g, species, 0, h, (byte)v, fl); }, 0, 255, "DexWeight", label));
                sizes.Fields.Add(Fields.Bool($"size.{g}.f", () => { gg.GetSizeData(g, species, 0, out _, out _, out var fl); return fl; },
                    v => { gg.GetSizeData(g, species, 0, out var h, out var w, out _); gg.SetSizeData(g, species, 0, h, w, v); }, "DexSizeRecorded", label));
            }
        }
    }

#if GOLDPINS_SWITCH
    // ---- Gen 8 (Sword/Shield) ----

    private void Gen8(Form f, Zukan8 z, ushort species)
    {
        if (!z.GetEntry(species, out var entry) || entry.DexType == Zukan8Type.None)
        {
            f.Add("dex_status").Fields.Add(Fields.Bool("caught", () => false, null, "DexNotInGame"));
            return;
        }
        var names = FormNames(species);
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("caught", () => z.GetCaught(entry), v => z.SetCaught(entry, v), "DexCaught"));
        main.Fields.Add(Fields.Bool("gmax", () => z.GetCaughtGigantamaxed(entry), v => z.SetCaughtGigantamax(entry, v), "DexGigantamaxCaught"));
        if (species == (int)Species.Urshifu)
            main.Fields.Add(Fields.Bool("gmax1", () => z.GetCaughtGigantamax1(entry), v => z.SetCaughtGigantamax1(entry, v), "DexGigantamaxCaught", names.Length > 1 ? names[1] : null));
        main.Fields.Add(Fields.Int("battled", () => z.GetBattledCount(entry), v => z.SetBattledCount(entry, (uint)v), 0, uint.MaxValue, "DexBattled"));

        var disp = f.Add("dex_display");
        disp.Fields.Add(Fields.Options("disp_form", () => (int)z.GetFormDisplayed(entry), v => z.SetFormDisplayed(entry, (uint)v), FormOptions(names), "DexDisplayForm"));
        disp.Fields.Add(Fields.Options("disp_gender", () => (int)z.GetGenderDisplayed(entry), v => z.SetGenderDisplayed(entry, (uint)v),
            [(0, "♂"), (1, "♀"), (2, "-")], "DexDisplayGender"));
        disp.Fields.Add(Fields.Bool("disp_shiny", () => z.GetDisplayShiny(entry), v => z.SetDisplayShiny(entry, v), "DexDisplayShiny"));
        disp.Fields.Add(Fields.Bool("disp_dmax", () => z.GetDisplayDynamaxInstead(entry), v => z.SetDisplayDynamaxInstead(entry, v), "DexDisplayDynamax"));

        // Seen flags per form and look; bit 63 is the Gigantamax look.
        var gmax = Zukan8.IsGigantamaxFormStored(species) || species == (int)Species.Urshifu;
        var looks = Enumerable.Range(0, Math.Min(names.Length, 63)).Select(i => ((byte)i, names.Length > 1 ? names[i] : null))
            .Concat(gmax ? [((byte)63, "@DexGigantamax")] : []);
        foreach (var (form, name) in looks)
        {
            var fm = form;
            var sec = f.Add("dex_seen", name);
            for (var r = 0; r < 4; r++)
            {
                var region = r;
                sec.Fields.Add(Fields.Bool($"seen{r}.{form}", () => z.GetSeenRegion(entry, fm, region), v => z.SetSeenRegion(entry, fm, region, v), Regions4[r]));
            }
        }

        var langs = f.Add("dex_languages");
        for (var i = 0; i < DexLanguages.Length; i++)
        {
            var li = i;
            langs.Fields.Add(Fields.Bool($"lang{i}", () => z.GetIsLanguageIndexObtained(entry, li), v => z.SetIsLanguageIndexObtained(entry, li, v), "DexLanguage", LanguageName(DexLanguages[i])));
        }
    }

    // ---- Gen 8 (Brilliant Diamond / Shining Pearl) ----

    private void Gen8b(Form f, Zukan8b z, ushort species)
    {
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Options("state", () => (int)z.GetState(species), v => z.SetState(species, (ZukanState8b)v),
            [((int)ZukanState8b.None, "@DexStateUnknown"), ((int)ZukanState8b.HeardOf, "@DexStateHeard"), ((int)ZukanState8b.Seen, "@DexStateSeen"), ((int)ZukanState8b.Caught, "@DexStateCaught")], "DexState"));
        var seen = f.Add("dex_seen");
        void Gender(int which, string label)
        {
            seen.Fields.Add(Fields.Bool($"g{which}", () =>
            {
                z.GetGenderFlags(species, out var m, out var fe, out var ms, out var fs);
                return which switch { 0 => m, 1 => fe, 2 => ms, _ => fs };
            }, v =>
            {
                z.GetGenderFlags(species, out var m, out var fe, out var ms, out var fs);
                switch (which) { case 0: m = v; break; case 1: fe = v; break; case 2: ms = v; break; default: fs = v; break; }
                z.SetGenderFlags(species, m, fe, ms, fs);
            }, label));
        }
        for (var r = 0; r < 4; r++)
            Gender(r, Regions4[r]);

        var fc = Zukan8b.GetFormCount(species);
        if (fc > 0)
        {
            var names = FormNames(species);
            var fs = f.Add("dex_forms_seen");
            for (byte i = 0; i < fc && i < names.Length; i++)
            {
                var form = i;
                fs.Fields.Add(Fields.Bool($"form{i}", () => z.GetHasFormFlag(species, form, false), v => z.SetHasFormFlag(species, form, false, v), "DexForm", names[i]));
                fs.Fields.Add(Fields.Bool($"form{i}.shiny", () => z.GetHasFormFlag(species, form, true), v => z.SetHasFormFlag(species, form, true, v), "DexFormShiny", names[i]));
            }
        }
        var langs = f.Add("dex_languages");
        foreach (var id in DexLanguages)
        {
            var lid = (int)id;
            langs.Fields.Add(Fields.Bool($"lang{lid}", () => z.GetLanguageFlag(species, lid), v => z.SetLanguageFlag(species, lid, v), "DexLanguage", LanguageName(id)));
        }
    }

    // ---- Legends: Arceus ----

    private static readonly string[] Variants8a =
        ["DexMale", "DexFemale", "DexAlphaMale", "DexAlphaFemale", "DexShinyMale", "DexShinyFemale", "DexShinyAlphaMale", "DexShinyAlphaFemale"];

    private void Gen8a(Form f, SAV8LA la, ushort species)
    {
        var dex = la.PokedexSave;
        var hisui = PokedexSave8a.GetDexIndex(PokedexType8a.Hisui, species);
        if (hisui == 0)
        {
            f.Add("dex_status").Fields.Add(Fields.Bool("none", () => false, null, "DexNotInGame"));
            return;
        }
        var names = FormNames(species);
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("updated", () => dex.HasPokeEverBeenUpdated(species), v => { if (v) dex.SetPokeHasBeenUpdated(species); }, "DexSeen"));
        main.Fields.Add(Fields.Int("rate", () => dex.GetPokeResearchRate(species), null, 0, 100, "DexResearchLevel"));
        main.Fields.Add(Fields.Bool("complete", () => dex.IsComplete(species), null, "DexResearchComplete"));
        main.Fields.Add(Fields.Bool("perfect", () => dex.IsPerfect(species), null, "DexResearchPerfect"));
        main.Fields.Add(Fields.Bool("solitude", () => dex.GetSolitudeComplete(species), v => dex.SetSolitudeComplete(species, v), "DexSolitude"));
        main.Actions.Add(new FormAction { Id = "report", Label = "DexReport", Run = () => dex.UpdateSpecificReportPoke(species) });

        // Display choice.
        var disp = f.Add("dex_display");
        var stored = Enumerable.Range(0, sav.Personal[species].FormCount).Select(x => (byte)x)
            .Where(x => dex.HasFormStorage(species, x) && !dex.IsBlacklisted(species, x)).ToList();
        void SetSel(byte? form = null, bool? g1 = null, bool? sh = null, bool? al = null)
            => dex.SetSelectedGenderForm(species, form ?? (byte)dex.GetSelectedForm(species), g1 ?? dex.GetSelectedGender1(species),
                sh ?? dex.GetSelectedShiny(species), al ?? dex.GetSelectedAlpha(species));
        if (stored.Count > 1)
            disp.Fields.Add(Fields.Options("disp_form", () => dex.GetSelectedForm(species), v => SetSel(form: (byte)v),
                [.. stored.Select(x => ((int)x, x < names.Length ? names[x] : $"#{x}"))], "DexDisplayForm"));
        if (PokedexSave8a.HasMultipleGenders(species))
            disp.Fields.Add(Fields.Bool("disp_female", () => dex.GetSelectedGender1(species), v => SetSel(g1: v), "DexDisplayFemale"));
        disp.Fields.Add(Fields.Bool("disp_shiny", () => dex.GetSelectedShiny(species), v => SetSel(sh: v), "DexDisplayShiny"));
        disp.Fields.Add(Fields.Bool("disp_alpha", () => dex.GetSelectedAlpha(species), v => SetSel(al: v), "DexDisplayAlpha"));

        // Per stored form: seen, obtained and caught flags for each variant, and size records.
        foreach (var form in stored)
        {
            var fm = form;
            var fname = stored.Count > 1 && form < names.Length ? names[form] : null;
            void Flags(string title, Func<byte> get, Action<byte> set, string key)
            {
                var sec = f.Add(title, fname);
                for (var b = 0; b < 8; b++)
                {
                    var bit = b;
                    sec.Fields.Add(Fields.Bool($"{key}{fm}.{b}", () => (get() & (1 << bit)) != 0,
                        v => set((byte)(v ? get() | (1 << bit) : get() & ~(1 << bit))), Variants8a[b]));
                }
            }
            Flags("dex_seen_wild", () => dex.GetPokeSeenInWildFlags(species, fm), v => { dex.SetPokeHasBeenUpdated(species); dex.SetPokeSeenInWildFlags(species, fm, v); }, "wild");
            Flags("dex_obtained", () => dex.GetPokeObtainFlags(species, fm), v => { dex.SetPokeHasBeenUpdated(species); dex.SetPokeObtainFlags(species, fm, v); }, "obtain");
            Flags("dex_caught_wild", () => dex.GetPokeCaughtInWildFlags(species, fm), v => { dex.SetPokeHasBeenUpdated(species); dex.SetPokeCaughtInWildFlags(species, fm, v); }, "caught");

            var size = f.Add("dex_sizes", fname);
            (bool Max, float MinH, float MaxH, float MinW, float MaxW) Get()
            {
                dex.GetSizeStatistics(species, fm, out var hm, out var a, out var b, out var c, out var d);
                return (hm, a, b, c, d);
            }
            void Put(Func<(bool Max, float MinH, float MaxH, float MinW, float MaxW), (bool, float, float, float, float)> change)
            {
                var (hm, a, b, c, d) = change(Get());
                dex.SetSizeStatistics(species, fm, hm, a, b, c, d);
            }
            size.Fields.Add(Fields.Bool($"size{fm}.has", () => Get().Max, v => Put(s => (v, s.MinH, s.MaxH, s.MinW, s.MaxW)), "DexSizeRecorded"));
            size.Fields.Add(Float($"size{fm}.minh", () => Get().MinH, v => Put(s => (s.Max, v, s.MaxH, s.MinW, s.MaxW)), "DexMinHeight"));
            size.Fields.Add(Float($"size{fm}.maxh", () => Get().MaxH, v => Put(s => (s.Max, s.MinH, v, s.MinW, s.MaxW)), "DexMaxHeight"));
            size.Fields.Add(Float($"size{fm}.minw", () => Get().MinW, v => Put(s => (s.Max, s.MinH, s.MaxH, v, s.MaxW)), "DexMinWeight"));
            size.Fields.Add(Float($"size{fm}.maxw", () => Get().MaxW, v => Put(s => (s.Max, s.MinH, s.MaxH, s.MinW, v)), "DexMaxWeight"));
        }

        // Research tasks with their localized descriptions.
        var tasks = PokedexConstants8a.ResearchTasks[hisui - 1];
        if (tasks.Length > 0)
        {
            var lang = GameInfo.CurrentLanguage;
            var desc = Util.GetStringList("tasks8a", lang);
            var quests = Util.GetStringList("species_tasks8a", lang);
            var times = Util.GetStringList("time_tasks8a", lang);
            var sec = f.Add("dex_research");
            for (var i = 0; i < tasks.Length; i++)
            {
                var ti = i;
                var task = tasks[i];
                string label;
                try { label = task.GetTaskLabelString(desc, times, quests); }
                catch (Exception) { label = Fields.Humanize(task.Task.ToString()); }
                var max = task.TaskThresholds.Length > 0 ? task.TaskThresholds[^1] : 100;
                var set = task.Task.CanSetCurrentValue() ? (Action<long>)(v =>
                {
                    dex.SetPokeHasBeenUpdated(species);
                    dex.SetResearchTaskProgressByForce(species, task, (int)v);
                }) : null;
                sec.Fields.Add(Fields.Int($"task{i}", () => { dex.GetResearchTaskLevel(species, ti, out _, out var cur, out _); return cur; },
                    set, 0, Math.Max(max, (byte)100) * 10, "DexResearchTask", label));
            }
        }
    }

    private static Field Float(string key, Func<float> get, Action<float> set, string label) => new()
    {
        Key = key, Label = label, Kind = "float",
        Get = () => (double)get(),
        Set = v => set((float)(v?.GetValue<double>() ?? 0)),
    };

    // ---- Gen 9 (Scarlet/Violet) ----

    private void Gen9(Form f, SAV9SV sv, ushort species)
    {
        var names = FormNames(species);
        if (sv.Zukan.GetRevision() == 0)
        {
            var pal = sv.Zukan.DexPaldea;
            var main = f.Add("dex_status");
            main.Fields.Add(Fields.Options("state", () => (int)pal.Get(species).GetState(), v => pal.Get(species).SetState((uint)v),
                [(0, "@DexStateUnknown"), (1, "@DexStateHeard"), (2, "@DexStateSeen"), (3, "@DexStateCaught")], "DexState"));
            main.Fields.Add(Fields.Bool("new", () => pal.Get(species).GetDisplayIsNew(), v => pal.Get(species).SetDisplayIsNew(v), "DexIsNew"));
            var seen = f.Add("dex_seen");
            seen.Fields.Add(Fields.Bool("g0", () => pal.Get(species).GetIsGenderSeen(0), v => pal.Get(species).SetIsGenderSeen(0, v), "DexMale"));
            seen.Fields.Add(Fields.Bool("g1", () => pal.Get(species).GetIsGenderSeen(1), v => pal.Get(species).SetIsGenderSeen(1, v), "DexFemale"));
            seen.Fields.Add(Fields.Bool("g2", () => pal.Get(species).GetIsGenderSeen(2), v => pal.Get(species).SetIsGenderSeen(2, v), "DexGenderless"));
            seen.Fields.Add(Fields.Bool("shiny", () => pal.Get(species).GetSeenIsShiny(), v => pal.Get(species).SetSeenIsShiny(v), "DexShiny"));
            var fs = f.Add("dex_forms_seen");
            for (byte i = 0; i < names.Length; i++)
            {
                var form = i;
                fs.Fields.Add(Fields.Bool($"form{i}", () => pal.Get(species).GetIsFormSeen(form), v => pal.Get(species).SetIsFormSeen(form, v), "DexForm", names[i]));
            }
            var disp = f.Add("dex_display");
            disp.Fields.Add(Fields.Options("disp_form", () => (int)pal.Get(species).GetDisplayForm(), v => pal.Get(species).SetDisplayForm((uint)v), FormOptions(names), "DexDisplayForm"));
            disp.Fields.Add(Fields.Options("disp_gender", () => (int)pal.Get(species).GetDisplayGender(), v => pal.Get(species).SetDisplayGender(v),
                [(0, "♂"), (1, "♀"), (2, "-")], "DexDisplayGender"));
            disp.Fields.Add(Fields.Bool("disp_shiny", () => pal.Get(species).GetDisplayIsShiny(), v => pal.Get(species).SetDisplayIsShiny(v), "DexDisplayShiny"));
            disp.Fields.Add(Fields.Bool("disp_gdiff", () => pal.Get(species).GetDisplayGenderIsDifferent(), v => pal.Get(species).SetDisplayGenderIsDifferent(v), "DexDisplayGenderDifferent"));
            Languages9(f, id => pal.Get(species).GetLanguageFlag(id), (id, v) => pal.Get(species).SetLanguageFlag(id, v), false);
            return;
        }

        // From The Teal Mask on, one record per species with per-form flags and a display choice per region dex.
        var kit = sv.Zukan.DexKitakami;
        var forms = f.Add("dex_forms");
        for (byte i = 0; i < names.Length && i < 32; i++)
        {
            var form = i;
            forms.Fields.Add(Fields.Bool($"form{i}.seen", () => kit.Get(species).GetSeenForm(form), v => kit.Get(species).SetSeenForm(form, v), "DexFormSeenFlag", names[i]));
            forms.Fields.Add(Fields.Bool($"form{i}.obtained", () => kit.Get(species).GetObtainedForm(form), v => kit.Get(species).SetObtainedForm(form, v), "DexFormCaughtFlag", names[i]));
            forms.Fields.Add(Fields.Bool($"form{i}.heard", () => kit.Get(species).GetHeardForm(form), v => kit.Get(species).SetHeardForm(form, v), "DexFormHeardFlag", names[i]));
            forms.Fields.Add(Fields.Bool($"form{i}.viewed", () => kit.Get(species).GetCheckedForm(form), v => kit.Get(species).SetCheckedForm(form, v), "DexFormViewedFlag", names[i]));
        }
        var seen2 = f.Add("dex_seen");
        seen2.Fields.Add(Fields.Bool("g0", () => kit.Get(species).GetIsGenderSeen(0), v => kit.Get(species).SetIsGenderSeen(0, v), "DexMale"));
        seen2.Fields.Add(Fields.Bool("g1", () => kit.Get(species).GetIsGenderSeen(1), v => kit.Get(species).SetIsGenderSeen(1, v), "DexFemale"));
        seen2.Fields.Add(Fields.Bool("g2", () => kit.Get(species).GetIsGenderSeen(2), v => kit.Get(species).SetIsGenderSeen(2, v), "DexGenderless"));
        seen2.Fields.Add(Fields.Bool("shiny", () => kit.Get(species).GetIsModelSeen(true), v => kit.Get(species).SetIsModelSeen(true, v), "DexShiny"));

        var pi = sv.Personal[species];
        bool paldea = false, kitakami = false, blueberry = false;
        for (byte i = 0; i < pi.FormCount; i++)
        {
            var e = sv.Personal.GetFormEntry(species, i);
            paldea |= e.DexPaldea != 0;
            kitakami |= e.DexKitakami != 0;
            blueberry |= e.DexBlueberry != 0;
        }
        void Local(string text, bool on, Func<byte> form, Func<byte> gender, Func<byte> shiny, Action<byte, byte, byte> set, string key)
        {
            if (!on)
                return;
            var sec = f.Add("dex_display", text);
            sec.Fields.Add(Fields.Options($"{key}.form", () => form(), v => set((byte)v, gender(), shiny()), FormOptions(names), "DexDisplayForm"));
            sec.Fields.Add(Fields.Options($"{key}.gender", () => gender(), v => set(form(), (byte)v, shiny()), [(0, "♂"), (1, "♀"), (2, "-")], "DexDisplayGender"));
            sec.Fields.Add(Fields.Bool($"{key}.shiny", () => shiny() != 0, v => set(form(), gender(), (byte)(v ? 1 : 0)), "DexDisplayShiny"));
        }
        Local("@DexRegionPaldea", paldea, () => kit.Get(species).DisplayedPaldeaForm, () => kit.Get(species).DisplayedPaldeaGender,
            () => kit.Get(species).DisplayedPaldeaShiny, (a, b, c) => kit.Get(species).SetLocalPaldea(a, b, c), "paldea");
        Local("@DexRegionKitakami", kitakami, () => kit.Get(species).DisplayedKitakamiForm, () => kit.Get(species).DisplayedKitakamiGender,
            () => kit.Get(species).DisplayedKitakamiShiny, (a, b, c) => kit.Get(species).SetLocalKitakami(a, b, c), "kitakami");
        Local("@DexRegionBlueberry", blueberry, () => kit.Get(species).DisplayedBlueberryForm, () => kit.Get(species).DisplayedBlueberryGender,
            () => kit.Get(species).DisplayedBlueberryShiny, (a, b, c) => kit.Get(species).SetLocalBlueberry(a, b, c), "blueberry");
        Languages9(f, id => kit.Get(species).GetLanguageFlag(id), (id, v) => kit.Get(species).SetLanguageFlag(id, v), false);
    }

    private static void Languages9(Form f, Func<int, bool> get, Action<int, bool> set, bool latam)
    {
        var sec = f.Add("dex_languages");
        foreach (var id in latam ? [.. DexLanguages, LanguageID.SpanishL] : DexLanguages)
        {
            var lid = (int)id;
            sec.Fields.Add(Fields.Bool($"lang{lid}", () => get(lid), v => set(lid, v), "DexLanguage", LanguageName(id)));
        }
    }

    // ---- Legends: Z-A ----

    private void Gen9a(Form f, SAV9ZA za, ushort species)
    {
        var z = za.Zukan;
        var names = FormNames(species);
        var main = f.Add("dex_status");
        main.Fields.Add(Fields.Bool("new", () => z.GetEntry(species).GetDisplayIsNew(), v => z.GetEntry(species).SetDisplayIsNew(v), "DexIsNew"));
        main.Fields.Add(Fields.Bool("alpha", () => z.GetEntry(species).GetIsSeenAlpha(), v => z.GetEntry(species).SetIsSeenAlpha(v), "DexSeenAlpha"));
        var megaCount = Zukan9a.IsMegaFormXY(species, za.SaveRevision) || Zukan9a.IsMegaFormZA(species, za.SaveRevision)
            || species is (int)Species.Meowstic or (int)Species.Magearna ? 2 : species == (int)Species.Tatsugiri ? 3 : 1;
        for (byte m = 0; m < megaCount; m++)
        {
            var mi = m;
            main.Fields.Add(Fields.Bool($"mega{m}", () => z.GetEntry(species).GetIsSeenMega(mi), v => z.GetEntry(species).SetIsSeenMega(mi, v), "DexSeenMega", megaCount > 1 ? $"{m + 1}" : null));
        }
        var seen = f.Add("dex_seen");
        seen.Fields.Add(Fields.Bool("g0", () => z.GetEntry(species).GetIsGenderSeen(0), v => z.GetEntry(species).SetIsGenderSeen(0, v), "DexMale"));
        seen.Fields.Add(Fields.Bool("g1", () => z.GetEntry(species).GetIsGenderSeen(1), v => z.GetEntry(species).SetIsGenderSeen(1, v), "DexFemale"));
        seen.Fields.Add(Fields.Bool("g2", () => z.GetEntry(species).GetIsGenderSeen(2), v => z.GetEntry(species).SetIsGenderSeen(2, v), "DexGenderless"));
        var forms = f.Add("dex_forms");
        for (byte i = 0; i < names.Length && i < 32; i++)
        {
            var form = i;
            forms.Fields.Add(Fields.Bool($"form{i}.seen", () => z.GetEntry(species).GetIsFormSeen(form), v => z.GetEntry(species).SetIsFormSeen(form, v), "DexFormSeenFlag", names[i]));
            forms.Fields.Add(Fields.Bool($"form{i}.caught", () => z.GetEntry(species).GetIsFormCaught(form), v => z.GetEntry(species).SetIsFormCaught(form, v), "DexFormCaughtFlag", names[i]));
            forms.Fields.Add(Fields.Bool($"form{i}.shiny", () => z.GetEntry(species).GetIsShinySeen(form), v => z.GetEntry(species).SetIsShinySeen(form, v), "DexFormShiny", names[i]));
        }
        var disp = f.Add("dex_display");
        disp.Fields.Add(Fields.Options("disp_form", () => z.GetEntry(species).DisplayForm, v => { var e = z.GetEntry(species); e.DisplayForm = (byte)v; }, FormOptions(names), "DexDisplayForm"));
        disp.Fields.Add(Fields.Options("disp_gender", () => (int)z.GetEntry(species).DisplayGender, v => { var e = z.GetEntry(species); e.DisplayGender = (DisplayGender9a)v; },
            [((int)DisplayGender9a.Male, "♂"), ((int)DisplayGender9a.Female, "♀"), ((int)DisplayGender9a.Genderless, "-"), ((int)DisplayGender9a.GenderedNoDifference, "@DexGenderSame")], "DexDisplayGender"));
        disp.Fields.Add(Fields.Bool("disp_shiny", () => z.GetEntry(species).GetDisplayIsShiny(), v => z.GetEntry(species).SetDisplayIsShiny(v), "DexDisplayShiny"));
        Languages9(f, id => z.GetEntry(species).GetLanguageFlag(id), (id, v) => z.GetEntry(species).SetLanguageFlag(id, v), true);
    }
#endif
}
