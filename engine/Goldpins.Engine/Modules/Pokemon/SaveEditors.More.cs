// SPDX-License-Identifier: GPL-3.0-or-later
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Upstream editors that K-31 listed as missing: download content (gen 4, 5), Global Link countries (gen 4),
/// Unity Tower floors (gen 5), berry plots (X/Y), outfits (S/V, Z-A), trainer rematches (BD/SP) and
/// battle passes (Battle Revolution). Formats stay upstream; the app only shows fields, actions and files.
/// </summary>
internal sealed partial class SaveEditors
{
    private void AddMore(Action<string, Func<Form>, string?> add)
    {
        switch (sav)
        {
            case SAV4 s4:
                if (s4 is SAV4Pt or SAV4HGSS)
                    add("global_link4", () => Geonet(new Geonet4(s4), 4, null), null);
                add("battle_videos", () => BattleVideos4(s4), null);
                break;
            case SAV5 s5:
                add("unity_tower", () => Geonet(s5.UnityTower, 5, s5.UnityTower), null);
                add("dlc5", () => Dlc5(s5), null);
                break;
            case SAV6XY xy:
                add("berry_field", () => BerryField(xy.BerryField), null);
                break;
#if GOLDPINS_SWITCH
            case SAV8BS bs:
                add("battle_trainers", () => Trainers8b(bs.BattleTrainer), null);
                break;
            case SAV9SV sv:
                add("fashion", () => Fashion9(sv.Blocks, Fashion9SV), null);
                break;
            case SAV9ZA za:
                add("fashion", () => Fashion9(za.Blocks, Fashion9ZA), null);
                break;
#endif
            case SAV4BR br:
                add("battle_passes", () => BattlePasses(br), null);
                break;
        }
    }

    // ---- Global Link (gen 4) and Unity Tower (gen 5): countries and their regions ----

    private static readonly (int Id, string Text)[] GeonetPoints =
    [
        // "@" texts are translated by the app.
        ((int)GeonetPoint.None, "@PointNone"), ((int)GeonetPoint.Blue, "@PointBlue"), ((int)GeonetPoint.Yellow, "@PointYellow"), ((int)GeonetPoint.Red, "@PointRed"),
    ];

    private Form Geonet(IGeonet geo, int gen, UnityTower5? tower)
    {
        var f = new Form();
        var lang = GameInfo.CurrentLanguage;
        var countries = Util.GetCountryRegionList($"gen{gen}_countries", lang);
        var srDefault = Util.GetCountryRegionList($"gen{gen}_sr_default", lang);
        var count = gen == 4 ? LocaleNDS4.CountryCount : LocaleNDS5.CountryCount;

        var main = f.Add(tower is null ? "global_link4" : "unity_tower");
        main.Fields.Add(Fields.Bool("GlobalFlag", () => geo.GlobalFlag, v => geo.GlobalFlag = v));
        if (tower is not null)
            main.Fields.Add(Fields.Bool("UnityTowerFlag", () => tower.UnityTowerFlag, v => tower.UnityTowerFlag = v));
        // Gen 4 edits a copy; everything else writes through.
        var save = geo is Geonet4 g4 ? g4.Save : (Action)(() => { });
        f.Commit = () =>
        {
            geo.SetSAVCountry();
            save();
        };
        main.Actions.Add(new FormAction { Id = "geo_all", Label = "GeonetSetAll", Run = geo.SetAll });
        main.Actions.Add(new FormAction { Id = "geo_legal", Label = "GeonetSetLegal", Run = geo.SetAllLegal });
        main.Actions.Add(new FormAction { Id = "geo_clear", Label = "GeonetClear", Confirm = true, Run = geo.ClearAll });

        var options = GeonetPoints.Select(p => (p.Id, p.Text)).ToList();
        for (var i = 1; i <= count && i < countries.Count; i++)
        {
            var country = (byte)countries[i].Value;
            var sec = f.Add("country", countries[i].Text);
            if (tower is not null)
                sec.Fields.Add(Fields.Bool($"floor{country}", () => tower.GetUnityTowerFloor(country), v => tower.SetUnityTowerFloor(country, v), "UnityTowerFloor"));
            var srCount = gen == 4 ? LocaleNDS4.GetSubregionCount(country) : LocaleNDS5.GetSubregionCount(country);
            var regions = srCount == 0 ? srDefault : Util.GetCountryRegionList($"gen{gen}_sr_{country:000}", lang);
            var from = srCount == 0 ? 0 : 1;
            var to = srCount == 0 ? 0 : srCount;
            for (var j = from; j <= to && j < regions.Count; j++)
            {
                var sr = (byte)regions[j].Value;
                sec.Fields.Add(Fields.Options($"point{country}.{sr}", () => (int)geo.GetCountrySubregion(country, sr),
                    v => geo.SetCountrySubregion(country, sr, (GeonetPoint)v), options, "GeonetPoint", srCount == 0 ? null : regions[j].Text));
            }
        }
        return f;
    }

    // ---- Battle videos (gen 4) ----

    private static Form BattleVideos4(SAV4 s4)
    {
        var f = new Form();
        for (var i = 0; i < 4; i++)
        {
            var idx = i;
            if (s4.GetBattleVideo(i) is not { } video)
                continue;
            var name = video.GetName();
            var sec = f.Add("battle_video", $"#{i + 1}");
            sec.Files.Add(new FormFile
            {
                Id = $"video{i}", Label = "BattleVideo", Text = name, Name = $"Battle Video {i + 1:00}", Extension = BattleVideo4.Extension,
                Export = () => s4.GetBattleVideo(idx)!.Data.ToArray(),
                Import = data =>
                {
                    var target = s4.GetBattleVideo(idx) ?? throw new EngineException(ErrorCode.NotAvailable, "Slot unavailable.");
                    if (!BattleVideo4.IsValid(data))
                        throw new EngineException(ErrorCode.InvalidRequest, $"Battle video must be {BattleVideo4.SIZE_USED} bytes.");
                    var state = BattleVideo4.DetectEncryption(data);
                    if (state == BattleVideo4DecryptionState.Invalid)
                        throw new EngineException(ErrorCode.InvalidRequest, "Not a battle video.");
                    // The slot keeps its own block footer; only the video payload is replaced.
                    var imported = new BattleVideo4(data)
                    {
                        IsDecrypted = state == BattleVideo4DecryptionState.Decrypted,
                        Magic = target.Magic, Revision = target.Revision, BlockSize = target.BlockSize, BlockID = target.BlockID,
                    };
                    imported.RefreshChecksums();
                    imported.Encrypt();
                    imported.Data.CopyTo(target.Data);
                },
            });
        }
        return f;
    }

    // ---- Download content (gen 5) ----

    private static Form Dlc5(SAV5 s5)
    {
        var f = new Form();
        CGearBackground Bg() => s5 is SAV5BW ? new CGearBackgroundBW(s5.CGearSkinData) : new CGearBackgroundB2W2(s5.CGearSkinData);

        var cgear = f.Add("cgear");
        var bgEmpty = Bg().IsUninitialized;
        cgear.Files.Add(new FormFile
        {
            Id = "cgear", Label = "CGearSkin", Name = "C-Gear", Extension = s5 is SAV5BW ? CGearBackgroundBW.Extension : CGearBackgroundB2W2.Extension,
            Empty = bgEmpty,
            Export = () => s5.CGearSkinData.ToArray(),
            Import = data =>
            {
                if (data.Length != CGearBackground.SIZE)
                    throw new EngineException(ErrorCode.InvalidRequest, $"Wallpaper must be {CGearBackground.SIZE} bytes.");
                // Same-game wallpaper files only: the other pair of games orders tiles differently.
                s5.SetCGearSkin(data);
            },
            Image = new FormImage(CGearBackground.Width, CGearBackground.Height,
                () => ArgbToRgba(Bg() switch
                {
                    CGearBackgroundBW bw => bw.GetImageData(),
                    CGearBackgroundB2W2 b2 => b2.GetImageData(),
                    _ => throw new InvalidOperationException(),
                }),
                rgba =>
                {
                    // Convert on a copy: a picture the game cannot hold leaves the save untouched.
                    var copy = s5.CGearSkinData.ToArray();
                    CGearBackground bg = s5 is SAV5BW ? new CGearBackgroundBW(copy) : new CGearBackgroundB2W2(copy);
                    var argb = RgbaToArgb(rgba);
                    var stat = bg switch
                    {
                        CGearBackgroundBW bw => bw.SetImageData(argb),
                        CGearBackgroundB2W2 b2 => b2.SetImageData(argb),
                        _ => throw new InvalidOperationException(),
                    };
                    // The game keeps 16 colors and 255 distinct tiles.
                    if (stat.ColorCount > 0x10 || stat.TileCount > 0xFF)
                        throw new EngineException(ErrorCode.InvalidRequest,
                            $"Too many colors ({stat.ColorCount}/16) or tiles ({stat.TileCount}/255).");
                    s5.SetCGearSkin(bg.Data);
                }),
        });

        var other = f.Add("dlc_content");
        other.Files.Add(Blob("dex_skin", "PokedexSkin", "Pokedex Skin", PokeDexSkin5.Extension,
            () => s5.PokedexSkinData.ToArray(), new PokeDexSkin5(s5.PokedexSkinData).IsUninitialized,
            data =>
            {
                const int pporg = 0x6200; // Older dumps lack the trailing flag.
                if (data.Length == pporg) Array.Resize(ref data, s5.PokedexSkinData.Length);
                Expect(data, s5.PokedexSkinData.Length);
                s5.SetPokeDexSkin(data);
            }));
        other.Files.Add(Blob("musical", "MusicalShow", string.IsNullOrWhiteSpace(s5.Musical.MusicalName) ? "Musical Show" : s5.Musical.MusicalName,
            MusicalShow5.Extension, () => s5.MusicalDownloadData.ToArray(), !s5.MusicalDownloadData.Span.ContainsAnyExcept<byte>(0, 0xFF),
            data =>
            {
                var size = s5 is SAV5B2W2 ? MusicalShow5.SIZE_B2W2 : MusicalShow5.SIZE_BW;
                const int pporg = 0x17D78;
                if (data.Length == pporg) Array.Resize(ref data, size);
                Expect(data, size);
                s5.SetMusical(data);
            }));
        other.Files.Add(Blob("battle_test", "BattleTest", "Battle Test", BattleTest5.Extension,
            () => s5.BattleTest.ToArray(), !s5.BattleTest.Span.ContainsAnyExcept<byte>(0, 0xFF),
            data =>
            {
                Expect(data, BattleTest5.SIZE);
                var test = new BattleTest5(data);
                if (!test.IsUninitialized)
                {
                    test.Magic = BattleTest5.Sentinel;
                    test.RefreshChecksums();
                }
                s5.SetBattleTest(data);
            }));
        other.Files.Add(Blob("memory_link1", "MemoryLink", "Memory Link 1", "ml5", () => s5.Link1Data.ToArray(),
            !s5.Link1Data.Span.ContainsAnyExcept<byte>(0, 0xFF), data => { Expect(data, s5.Link1Data.Length); s5.SetLink1Data(data); }, "1"));
        other.Files.Add(Blob("memory_link2", "MemoryLink", "Memory Link 2", "ml5", () => s5.Link2Data.ToArray(),
            !s5.Link2Data.Span.ContainsAnyExcept<byte>(0, 0xFF), data => { Expect(data, s5.Link2Data.Length); s5.SetLink2Data(data); }, "2"));

        var videos = f.Add("battle_videos");
        for (var i = 0; i < 4; i++)
        {
            var idx = i;
            var bv = new BattleVideo5(s5.GetBattleVideo(i));
            videos.Files.Add(Blob($"video{i}", "BattleVideo", $"Battle Video {i + 1:00}", BattleVideo5.Extension,
                () => s5.GetBattleVideo(idx).ToArray(), bv.IsUninitialized,
                data =>
                {
                    Expect(data, BattleVideo5.SIZE);
                    var imported = new BattleVideo5(data) { IsDecrypted = BattleVideo5.GetIsDecrypted(data) };
                    imported.Encrypt();
                    if (!imported.IsUninitialized)
                        imported.RefreshChecksums();
                    s5.SetBattleVideo(idx, data);
                }, bv.IsUninitialized ? $"#{i + 1}" : $"#{i + 1} {bv.GetTrainerNames()}"));
        }

        if (s5 is SAV5B2W2 b2)
        {
            var stars = f.Add("pokestar");
            for (var i = 0; i < SAV5B2W2.PokestarCount; i++)
            {
                var idx = i;
                var movie = new PokestarMovie5(b2.GetPokestarMovie(i));
                stars.Files.Add(Blob($"movie{i}", "PokestarMovie", $"Pokestar {i + 1:00}", PokestarMovie5.Extension,
                    () => b2.GetPokestarMovie(idx).ToArray(), !b2.GetPokestarMovie(idx).Span.ContainsAnyExcept<byte>(0, 0xFF),
                    data => { Expect(data, PokestarMovie5.SIZE); b2.SetPokestarMovie(idx, data); }, $"#{i + 1} {movie.Name}".TrimEnd()));
            }
            var pwt = f.Add("pwt");
            for (var i = 0; i < SAV5B2W2.PWTCount; i++)
            {
                var idx = i;
                var t = new WorldTournament5(b2.GetPWT(i));
                pwt.Files.Add(Blob($"pwt{i}", "WorldTournament", string.IsNullOrWhiteSpace(t.Name) ? $"PWT {i + 1}" : t.Name, WorldTournament5.Extension,
                    () => b2.GetPWT(idx).ToArray(), string.IsNullOrWhiteSpace(t.Name),
                    data =>
                    {
                        const int pporg = 0x1314;
                        if (data.Length == pporg) Array.Resize(ref data, WorldTournament5.SIZE);
                        Expect(data, WorldTournament5.SIZE);
                        b2.SetPWT(idx, data);
                    }, $"#{i + 1} {t.Name}".TrimEnd()));
            }
        }
        return f;
    }

    private static FormFile Blob(string id, string label, string name, string ext, Func<byte[]> export, bool empty, Action<byte[]> import, string? text = null)
        => new() { Id = id, Label = label, Text = text, Name = name, Extension = ext, Export = export, Import = import, Empty = empty };

    private static void Expect(byte[] data, int size)
    {
        if (data.Length != size)
            throw new EngineException(ErrorCode.InvalidRequest, $"File must be {size} bytes, got {data.Length}.");
    }

    /// <summary>Upstream pixels are 32-bit ARGB stored little-endian (B, G, R, A); the app uses R, G, B, A.</summary>
    internal static byte[] ArgbToRgba(byte[] bgra)
    {
        var o = new byte[bgra.Length];
        for (var i = 0; i < bgra.Length; i += 4)
        {
            o[i] = bgra[i + 2];
            o[i + 1] = bgra[i + 1];
            o[i + 2] = bgra[i];
            o[i + 3] = 0xFF; // The game has no transparency.
        }
        return o;
    }

    internal static byte[] RgbaToArgb(byte[] rgba)
    {
        return ArgbToRgba(rgba); // Swapping R and B is its own inverse; alpha becomes opaque.
    }

    // ---- Berry plots (X/Y) ----

    private static Form BerryField(BerryField6XY field)
    {
        var f = new Form();
        for (var i = 0; i < BerryField6XY.Count; i++)
        {
            var idx = i;
            var sec = f.Add("berry_plot", $"#{i + 1}");
            ushort Get(int word) => System.Buffers.Binary.BinaryPrimitives.ReadUInt16LittleEndian(field.GetPlot(idx)[(word * 2)..]);
            void Set(int word, ushort v) => System.Buffers.Binary.BinaryPrimitives.WriteUInt16LittleEndian(field.GetPlot(idx)[(word * 2)..], v);
            sec.Fields.Add(Fields.Choice($"plot{i}.berry", () => Get(0), v => Set(0, (ushort)v), "items", "Berry"));
            sec.Fields[^1].Sprite = Fields.ItemSprite(Get(0));
            sec.Sprite = Fields.ItemSprite(Get(0));
            for (var w = 1; w < 8; w++)
            {
                var word = w;
                sec.Fields.Add(Fields.Int($"plot{i}.u{w}", () => Get(word), v => Set(word, (ushort)v), 0, ushort.MaxValue, "PlotValue", $"{w}"));
            }
        }
        return f;
    }

#if GOLDPINS_SWITCH
    // ---- Trainer rematches (BD/SP) ----

    private static Form Trainers8b(BattleTrainerStatus8b bt)
    {
        var f = new Form();
        var s = f.Add("battle_trainers");
        s.Actions.Add(new FormAction { Id = "trainers_defeat", Label = "TrainersDefeatAll", Run = bt.DefeatAll });
        s.Actions.Add(new FormAction { Id = "trainers_rebattle", Label = "TrainersRebattleAll", Run = bt.RebattleAll });
        for (var i = 0; ; i++)
        {
            var idx = i;
            try { bt.GetIsWin(i); }
            catch (ArgumentOutOfRangeException) { break; }
            var sec = f.Add("battle_trainer", $"#{i + 1}");
            sec.Fields.Add(Fields.Bool($"t{i}.win", () => bt.GetIsWin(idx), v => bt.SetIsWin(idx, v), "TrainerDefeated"));
            sec.Fields.Add(Fields.Bool($"t{i}.searcher", () => bt.GetIsBattleSearcher(idx), v => bt.SetIsBattleSearcher(idx, v), "TrainerRematchReady"));
            if (i >= 2000) break;
        }
        return f;
    }

    // ---- Outfits (S/V, Z-A) ----

    private static readonly (uint Key, string Name)[] Fashion9SV =
    [
        (SaveBlockAccessor9SV.KFashionUnlockedEyewear, "Eyewear"), (SaveBlockAccessor9SV.KFashionUnlockedGloves, "Gloves"),
        (SaveBlockAccessor9SV.KFashionUnlockedBag, "Bag"), (SaveBlockAccessor9SV.KFashionUnlockedFootwear, "Footwear"),
        (SaveBlockAccessor9SV.KFashionUnlockedHeadwear, "Headwear"), (SaveBlockAccessor9SV.KFashionUnlockedLegwear, "Legwear"),
        (SaveBlockAccessor9SV.KFashionUnlockedClothing, "Clothing"), (SaveBlockAccessor9SV.KFashionUnlockedPhoneCase, "PhoneCase"),
    ];

    private static readonly (uint Key, string Name)[] Fashion9ZA =
    [
        (SaveBlockAccessor9ZA.KFashionTops, "Tops"), (SaveBlockAccessor9ZA.KFashionBottoms, "Bottoms"),
        (SaveBlockAccessor9ZA.KFashionAllInOne, "AllInOne"), (SaveBlockAccessor9ZA.KFashionHeadwear, "Headwear"),
        (SaveBlockAccessor9ZA.KFashionEyewear, "Eyewear"), (SaveBlockAccessor9ZA.KFashionGloves, "Gloves"),
        (SaveBlockAccessor9ZA.KFashionLegwear, "Legwear"), (SaveBlockAccessor9ZA.KFashionFootwear, "Footwear"),
        (SaveBlockAccessor9ZA.KFashionSatchels, "Satchels"), (SaveBlockAccessor9ZA.KFashionEarrings, "Earrings"),
        (SaveBlockAccessor9ZA.KHairMake00StyleHair, "Hair:StyleHair"), (SaveBlockAccessor9ZA.KHairMake01StyleBangs, "Hair:StyleBangs"),
        (SaveBlockAccessor9ZA.KHairMake02ColorHair, "Hair:ColorHair"), (SaveBlockAccessor9ZA.KHairMake03ColorHair, "Hair:ColorHairBlocking"),
        (SaveBlockAccessor9ZA.KHairMake04ColorHair, "Hair:ColorHairBalayage"), (SaveBlockAccessor9ZA.KHairMake05StyleEyebrow, "Hair:StyleEyebrow"),
        (SaveBlockAccessor9ZA.KHairMake06ColorEyebrow, "Hair:ColorEyebrow"), (SaveBlockAccessor9ZA.KHairMake07StyleEyes, "Hair:StyleEyes"),
        (SaveBlockAccessor9ZA.KHairMake08ColorEyes, "Hair:ColorEyes"), (SaveBlockAccessor9ZA.KHairMake09StyleEyelash, "Hair:StyleEyelash"),
        (SaveBlockAccessor9ZA.KHairMake10ColorEyelash, "Hair:ColorEyelash"), (SaveBlockAccessor9ZA.KHairMake11Lips, "Hair:Lips"),
        (SaveBlockAccessor9ZA.KHairMake12BeautyMark, "Hair:BeautyMark"), (SaveBlockAccessor9ZA.KHairMake13Freckles, "Hair:Freckles"),
        (SaveBlockAccessor9ZA.KHairMake14DarkCircles, "Hair:DarkCircles"),
    ];

    /// <summary>One section per outfit category. Each unlocked entry is its item id with its flags; Z-A also
    /// marks ownership, so "own all" there flips every listed entry.</summary>
    private static Form Fashion9(SCBlockAccessor blocks, (uint Key, string Name)[] list)
    {
        var f = new Form();
        var commits = new List<Action>();
        f.Commit = () => { foreach (var c in commits) c(); };
        foreach (var (key, name) in list)
        {
            SCBlock block;
            try { block = blocks.GetBlock(key); }
            catch (Exception) { continue; }
            var hair = name.StartsWith("Hair:", StringComparison.Ordinal);
            var title = hair ? name[5..] : name;
            var sec = f.Add("fashion_category", Fields.Humanize(title));
            var safe = title.Replace(":", "", StringComparison.Ordinal);
            if (blocks is SaveBlockAccessor9SV)
            {
                var items = FashionItem9.GetArray(block.Raw.Span);
                commits.Add(() => FashionItem9.SetArray(items, block.Raw.Span));
                for (var i = 0; i < items.Length; i++)
                {
                    var it = items[i];
                    if (it.Value == FashionItem9.None)
                        continue;
                    sec.Fields.Add(Fields.Int($"{safe}{i}.value", () => it.Value, v => it.Value = (uint)v, 0, ushort.MaxValue, "FashionItem", $"#{i + 1}"));
                    sec.Fields.Add(Fields.Bool($"{safe}{i}.new", () => it.IsNew, v => it.IsNew = v, "FashionNew", $"{it.Value}"));
                }
            }
            else if (hair)
            {
                var items = HairMakeItem9a.GetArray(block.Raw.Span);
                commits.Add(() => HairMakeItem9a.SetArray(items, block.Raw.Span));
                for (var i = 0; i < items.Length; i++)
                {
                    var it = items[i];
                    if (it.Value == HairMakeItem9a.None)
                        continue;
                    sec.Fields.Add(Fields.Bool($"{safe}{i}.new", () => it.IsNew, v => it.IsNew = v, "FashionNew", $"{it.Value}"));
                }
            }
            else
            {
                var items = FashionItem9a.GetArray(block.Raw.Span);
                commits.Add(() => FashionItem9a.SetArray(items, block.Raw.Span));
                sec.Actions.Add(new FormAction
                {
                    Id = $"{safe}.own_all", Label = "FashionOwnAll",
                    Run = () => { foreach (var it in items) if (it.Value != FashionItem9a.None) it.IsOwned = true; },
                });
                for (var i = 0; i < items.Length; i++)
                {
                    var it = items[i];
                    if (it.Value == FashionItem9a.None)
                        continue;
                    sec.Fields.Add(Fields.Bool($"{safe}{i}.owned", () => it.IsOwned, v => it.IsOwned = v, "FashionOwned", $"{it.Value}"));
                    sec.Fields.Add(Fields.Bool($"{safe}{i}.new", () => it.IsNew, v => it.IsNew = v, "FashionNew", $"{it.Value}"));
                    sec.Fields.Add(Fields.Bool($"{safe}{i}.equipped", () => it.IsEquipped, v => it.IsEquipped = v, "FashionEquipped", $"{it.Value}"));
                }
            }
        }
        return f;
    }

#endif
    // ---- Battle passes (Battle Revolution) ----

    private static Form BattlePasses(SAV4BR br)
    {
        var f = new Form();
        var passes = br.BattlePasses;
        f.Actions.Add(new FormAction { Id = "unlock_custom", Label = "PassUnlockCustom", Run = passes.UnlockAllCustomPasses });
        f.Actions.Add(new FormAction { Id = "unlock_rental", Label = "PassUnlockRental", Run = passes.UnlockAllRentalPasses });
        var strings = GameInfo.Strings.Species;
        for (var i = 0; i < BattlePassAccessor.PASS_COUNT; i++)
        {
            var idx = i;
            var pass = passes[i];
            var type = passes.GetPassType(i);
            if (!pass.Issued && !pass.Available && string.IsNullOrWhiteSpace(pass.Name))
                continue;
            var name = string.IsNullOrWhiteSpace(pass.Name) ? "" : $" {pass.Name}";
            var sec = f.Add("battle_pass", $"#{i + 1} · {Fields.Humanize(type.ToString())}{name}");
            Fields.AddProperties(sec, pass, $"pass{i}.");
            for (var p = 0; p < BattlePass.Count; p++)
            {
                if (!pass.GetPartySlotPresent(p))
                    continue;
                var pk = pass.GetPartySlotAtIndex(p);
                if (pk.Species == 0)
                    continue;
                sec.Fields.Add(Fields.Choice($"pass{i}.party{p}", () => pk.Species, null, "species", "PassPokemon", $"{p + 1}"));
                sec.Fields[^1].Sprite = Fields.SpeciesSprite(pk.Species, pk.Form, EntityContext.Gen4);
                sec.Sprite ??= sec.Fields[^1].Sprite;
            }
            sec.Files.Add(new FormFile
            {
                Id = $"pass{i}", Label = "BattlePassFile", Name = string.IsNullOrWhiteSpace(pass.Name) ? $"Battle Pass {i + 1}" : pass.Name, Extension = "bin",
                Export = () => passes[idx].Data.ToArray(),
                Import = data => { Expect(data, BattlePass.Size); data.CopyTo(passes[idx].Data); },
            });
            if (i > 0 && passes.GetPassType(i - 1) == type)
                sec.Actions.Add(new FormAction { Id = $"pass{i}.up", Label = "PassMoveUp", Run = () => passes.Swap(idx, idx - 1) });
            if (i + 1 < BattlePassAccessor.PASS_COUNT && passes.GetPassType(i + 1) == type)
                sec.Actions.Add(new FormAction { Id = $"pass{i}.down", Label = "PassMoveDown", Run = () => passes.Swap(idx, idx + 1) });
            if (type != BattlePassType.Rental)
                sec.Actions.Add(new FormAction { Id = $"pass{i}.delete", Label = "PassDelete", Confirm = true, Run = () => passes.Delete(idx) });
        }
        return f;
    }
}

/// <summary>Chatot's recording: 1000 bytes of unsigned 4-bit samples at 2 kHz, two per byte (low nibble first).</summary>
internal static class ChatterAudio
{
    private const int Rate = 2000;

    public static byte[] ToWav(ReadOnlySpan<byte> pcm)
    {
        var samples = pcm.Length * 2;
        var o = new byte[44 + samples];
        WriteHeader(o, samples);
        var i = 44;
        foreach (var b in pcm)
        {
            o[i++] = (byte)((b & 0x0F) << 4);
            o[i++] = (byte)(b & 0xF0);
        }
        return o;
    }

    /// <summary>Reads a mono or stereo 8- or 16-bit PCM WAV and resamples it to the game's format.</summary>
    public static byte[] FromWav(ReadOnlySpan<byte> wav)
    {
        if (wav.Length < 12 || !wav[..4].SequenceEqual("RIFF"u8) || !wav[8..12].SequenceEqual("WAVE"u8))
            throw new EngineException(ErrorCode.InvalidRequest, "Not a WAV file.");
        int channels = 0, rate = 0, bits = 0;
        ReadOnlySpan<byte> data = default;
        var p = 12;
        while (p + 8 <= wav.Length)
        {
            var id = wav.Slice(p, 4);
            var size = System.Buffers.Binary.BinaryPrimitives.ReadInt32LittleEndian(wav[(p + 4)..]);
            var body = wav.Slice(p + 8, Math.Min(size, wav.Length - p - 8));
            if (id.SequenceEqual("fmt "u8) && body.Length >= 16)
            {
                if (System.Buffers.Binary.BinaryPrimitives.ReadUInt16LittleEndian(body) != 1)
                    throw new EngineException(ErrorCode.InvalidRequest, "Only uncompressed WAV is supported.");
                channels = System.Buffers.Binary.BinaryPrimitives.ReadUInt16LittleEndian(body[2..]);
                rate = System.Buffers.Binary.BinaryPrimitives.ReadInt32LittleEndian(body[4..]);
                bits = System.Buffers.Binary.BinaryPrimitives.ReadUInt16LittleEndian(body[14..]);
            }
            else if (id.SequenceEqual("data"u8))
            {
                data = body;
            }
            p += 8 + size + (size & 1);
        }
        if (channels is < 1 or > 2 || bits is not (8 or 16) || rate <= 0 || data.IsEmpty)
            throw new EngineException(ErrorCode.InvalidRequest, "Unsupported WAV format.");

        var frame = channels * bits / 8;
        var frames = data.Length / frame;
        var outSamples = IChatter.SIZE_PCM * 2;
        var result = new byte[IChatter.SIZE_PCM];
        for (var s = 0; s < outSamples; s++)
        {
            var src = (int)((long)s * rate / Rate);
            var v = 0;
            if (src < frames)
            {
                var at = data[(src * frame)..];
                v = bits == 8 ? at[0] : (System.Buffers.Binary.BinaryPrimitives.ReadInt16LittleEndian(at) + 32768) >> 8;
            }
            else
            {
                v = 0x80; // Silence after the end of a short clip.
            }
            var nibble = (byte)(v >> 4);
            if ((s & 1) == 0) result[s >> 1] = nibble;
            else result[s >> 1] |= (byte)(nibble << 4);
        }
        return result;
    }

    private static void WriteHeader(Span<byte> o, int samples)
    {
        "RIFF"u8.CopyTo(o);
        System.Buffers.Binary.BinaryPrimitives.WriteInt32LittleEndian(o[4..], 36 + samples);
        "WAVEfmt "u8.CopyTo(o[8..]);
        System.Buffers.Binary.BinaryPrimitives.WriteInt32LittleEndian(o[16..], 16);
        System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(o[20..], 1);
        System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(o[22..], 1);
        System.Buffers.Binary.BinaryPrimitives.WriteInt32LittleEndian(o[24..], Rate);
        System.Buffers.Binary.BinaryPrimitives.WriteInt32LittleEndian(o[28..], Rate);
        System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(o[32..], 1);
        System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(o[34..], 8);
        "data"u8.CopyTo(o[36..]);
        System.Buffers.Binary.BinaryPrimitives.WriteInt32LittleEndian(o[40..], samples);
    }
}
