// SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics.CodeAnalysis;
using System.Reflection;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Game-specific save editors (F-23), one entry per upstream editor that the save supports. Each builds a
/// <see cref="Form"/> over upstream objects, so formats stay upstream. Ids are stable; titles are ids the app
/// localizes (block editors carry the upstream block name as text instead).
/// </summary>
internal sealed partial class SaveEditors(SaveFile sav)
{
    private sealed record Editor(string Id, string Title, string? Text, Func<Form> Build);

    private List<Editor>? _editors;

    private List<Editor> Editors => _editors ??= Discover();

    public JsonObject List() => new()
    {
        ["editors"] = new JsonArray([.. Editors.Select(e => (JsonNode)new JsonObject { ["id"] = e.Id, ["title"] = e.Title, ["text"] = e.Text })]),
    };

    public JsonObject Get(string id)
    {
        Fields.Context = sav.Context;
        return Find(id).Build().ToJson();
    }

    public JsonObject Set(string id, JsonObject changes)
    {
        Fields.Context = sav.Context;
        var form = Find(id).Build();
        form.Apply(changes);
        return Find(id).Build().ToJson();
    }

    /// <summary>Runs a form or section action; returns the rebuilt form.</summary>
    public JsonObject Act(string id, string action)
    {
        Fields.Context = sav.Context;
        Find(id).Build().Run(action);
        return Find(id).Build().ToJson();
    }

    /// <summary>A section's file: <c>{name, extension, data}</c>, plus RGBA pixels when it is a picture.</summary>
    public JsonObject ExportFile(string id, string file)
    {
        Fields.Context = sav.Context;
        var f = Find(id).Build().FindFile(file);
        var o = new JsonObject
        {
            ["name"] = f.Name, ["extension"] = f.Extension, ["data"] = Convert.ToBase64String(f.Export()),
        };
        if (f.Image is { } img)
        {
            o["width"] = img.Width;
            o["height"] = img.Height;
            o["rgba"] = Convert.ToBase64String(img.GetRgba());
        }
        return o;
    }

    public JsonObject ImportFile(string id, string file, byte[] data)
    {
        Fields.Context = sav.Context;
        Find(id).Build().Import(file, data);
        return Find(id).Build().ToJson();
    }

    public JsonObject ImportImage(string id, string file, byte[] rgba, int width, int height)
    {
        Fields.Context = sav.Context;
        Find(id).Build().ImportImage(file, rgba, width, height);
        return Find(id).Build().ToJson();
    }

    private Editor Find(string id) => Editors.FirstOrDefault(e => e.Id == id)
        ?? throw new EngineException(ErrorCode.InvalidRequest, $"Unknown editor '{id}'.");

    private List<Editor> Discover()
    {
        Fields.Context = sav.Context;
        var list = new List<Editor>();
        void Add(string id, Func<Form> build, string? text = null)
        {
            // Only offer editors that build and have something to show on this save.
            try
            {
                if (build().ToJson()["sections"]!.AsArray().Count > 0)
                    list.Add(new Editor(id, id, text, build));
            }
            catch (Exception) { }
        }

        AddDedicated(Add);
        AddMore(Add);
        Add("save_general", General);
        AddBlocks(list);
        return list;
    }

    private void AddDedicated(Action<string, Func<Form>, string?> add)
    {
        // ---- Records (game statistics) ----
#if GOLDPINS_SWITCH
        if (sav is IRecordStatStorage records || (sav is SAV3 or SAV6 or SAV7 or SAV5 or SAV4 or SAV8BS) )
#else
        if (sav is IRecordStatStorage records || (sav is SAV3 or SAV6 or SAV7 or SAV5 or SAV4))
#endif
            add("records", Records, null);

        // ---- Box wallpapers ----
        if (sav is IBoxDetailWallpaper wp && sav.BoxCount > 0)
            add("box_layout", () =>
            {
                var f = new Form();
                var s = f.Add("box_layout");
                var names = sav is IBoxDetailName n ? n : null;
                for (var b = 0; b < sav.BoxCount; b++)
                {
                    var box = b;
                    s.Fields.Add(Fields.Int($"wallpaper{b}", () => wp.GetBoxWallpaper(box), v => wp.SetBoxWallpaper(box, (int)v), 0, 255,
                        "BoxWallpaper", names?.GetBoxName(b) ?? $"#{b + 1}"));
                }
                return f;
            }, null);

        // ---- Gift ribbons (gen 3, 4) ----
        if (sav is IGiftRibbons gr)
            add("gift_ribbons", () =>
            {
                var f = new Form();
                var s = f.Add("gift_ribbons");
                var len = sav.Generation == 3 ? IGiftRibbons.SIZE_3 : IGiftRibbons.SIZE_4;
                var max = sav.Generation == 3 ? IGiftRibbons.MAX_3 : IGiftRibbons.MAX_4;
                for (var i = 0; i < len; i++)
                {
                    var idx = i;
                    s.Fields.Add(Fields.Int($"gift{i}", () => gr.GiftRibbons[idx], v => gr.GiftRibbons[idx] = (byte)v, 0, max, "GiftRibbon", $"#{i + 1}"));
                }
                return f;
            }, null);

        // ---- Mailbox (stored mail in the PC; held mail stays with its Pokémon) ----
        if (sav is SAV3 or SAV4 or SAV5)
            add("mailbox", Mailbox, null);

        switch (sav)
        {
            case SAV3 s3:
                add("roamer", () =>
                {
                    var f = new Form();
                    var roamer = new Roamer3(s3.LargeBlock);
                    var sec = f.Add("roamer");
                    Fields.AddProperties(sec, roamer, "");
                    sec.Sprite = Fields.SpriteOf(roamer, sav.Context);
                    return f;
                }, null);
                if (s3.SmallBlock is ISaveBlock3SmallHoenn small)
                    add("clock", () =>
                    {
                        var f = new Form();
                        var initial = small.ClockInitial;
                        var elapsed = small.ClockElapsed;
                        Fields.AddProperties(f.Add("clock_initial"), initial, "initial.");
                        Fields.AddProperties(f.Add("clock_elapsed"), elapsed, "elapsed.");
                        f.Commit = () => { small.ClockInitial = initial; small.ClockElapsed = elapsed; };
                        return f;
                    }, null);
                if (s3.LargeBlock is ISaveBlock3LargeHoenn hoenn)
                    add("pokeblocks", () =>
                    {
                        var f = new Form();
                        var pc = hoenn.PokeBlocks;
                        Fields.AddEach(f, "pokeblock", pc.Blocks, "block");
                        f.Commit = () => hoenn.PokeBlocks = pc;
                        return f;
                    }, null);
                break;

            case SAV4 s4:
                if (s4 is SAV4HGSS hg)
                {
                    add("apricorns", () =>
                    {
                        var f = new Form();
                        var s = f.Add("apricorns");
                        for (var i = 0; i < 7; i++)
                        {
                            var idx = i;
                            s.Fields.Add(Fields.Int($"apricorn{i}", () => hg.GetApricornCount(idx), v => hg.SetApricornCount(idx, (int)v), 0, 99,
                                "ItemCount", GameInfo.Strings.Item[485 + i]));
                            s.Fields[^1].Sprite = Fields.ItemSprite(485 + i);
                        }
                        return f;
                    }, null);
                    add("pokeathlon", () =>
                    {
                        var f = new Form();
                        var p = hg.Pokeathlon;
                        Fields.AddProperties(f.Add("pokeathlon"), p, "");
                        var s = f.Add("pokeathlon_best");
                        foreach (var e in Enum.GetValues<PokeathlonEvent4>())
                        {
                            var ev = e;
                            s.Fields.Add(Fields.Int($"best.{e}", () => p.GetBestScore(ev), v => p.SetBestScore(ev, (ushort)v), 0, ushort.MaxValue, "BestScore", Fields.Humanize(e.ToString())));
                        }
                        return f;
                    }, null);
                    add("pokegear", () =>
                    {
                        var f = new Form();
                        var sec = f.Add("pokegear");
                        var names = Enum.GetValues<PokegearNumber>().Select(e => ((int)e, Fields.Humanize(e.ToString()))).ToList();
                        var count = hg.GetPokeGearRoloDex().Length;
                        for (var i = 0; i < count; i++)
                        {
                            var idx = i;
                            sec.Fields.Add(Fields.Options($"contact{i}", () => (int)hg.GetPokeGearRoloDex()[idx],
                                v => hg.GetPokeGearRoloDex()[idx] = (PokegearNumber)v, names, "PokegearContact", $"#{i + 1}"));
                        }
                        return f;
                    }, null);
                    add("safari", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("safari"), hg.Safari, "");
                        return f;
                    }, null);
                }
                if (s4 is SAV4Sinnoh sinnoh)
                {
                    add("honey_trees", () =>
                    {
                        var f = new Form();
                        for (var i = 0; i < 21; i++)
                        {
                            var idx = i;
                            var tree = sinnoh.GetHoneyTree(i);
                            var sec = f.Add("honey_tree", $"#{i + 1}");
                            Fields.AddProperties(sec, tree, $"tree{i}.", afterSet: () => sinnoh.SetHoneyTree(tree, idx));
                            try { sec.Sprite = tree.Time == 0 ? null : Fields.SpeciesSprite(sinnoh.GetHoneyTreeSpecies(tree.Group, tree.Slot), 0, sav.Context); }
                            catch (Exception) { }
                        }
                        return f;
                    }, null);
                    add("poffins", () =>
                    {
                        var f = new Form();
                        var pc = new PoffinCase4(sinnoh);
                        Fields.AddEach(f, "poffin", pc.Poffins, "poffin");
                        f.Commit = pc.Save;
                        return f;
                    }, null);
                }
                if (s4.Chatter is { } ch4)
                    add("chatter", () => Chatter(ch4), null);
                break;

            case SAV5 s5:
                add("global_link", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("global_link"), s5.GlobalLink, "");
                    return f;
                }, null);
                add("entralink", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("entralink"), s5.Entralink, "");
                    return f;
                }, null);
                add("battle_subway", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("battle_subway"), s5.BattleSubway, "");
                    return f;
                }, null);
                add("chatter", () => Chatter(s5.Chatter), null);
                if (s5 is SAV5B2W2 b2)
                {
                    add("medals", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("medals"), b2.Medals, "");
                        Fields.AddEach(f, "medal", Enumerable.Range(0, 255).Select(i => b2.Medals[i]), "medal");
                        return f;
                    }, null);
                    add("join_avenue", () =>
                    {
                        var f = new Form();
                        var ja = b2.JoinAvenue;
                        Fields.AddProperties(f.Add("join_avenue"), ja, "");
                        Fields.AddEach(f, "join_avenue_visitor", Enumerable.Range(0, JoinAvenue5.VisitorCount).Select(ja.GetVisitor), "visitor");
                        Fields.AddEach(f, "join_avenue_occupant", Enumerable.Range(0, JoinAvenue5.OccupantCount).Select(ja.GetOccupant), "occupant");
                        Fields.AddEach(f, "join_avenue_fan", Enumerable.Range(0, JoinAvenue5.FanCount).Select(ja.GetFan), "fan");
                        Fields.AddEach(f, "join_avenue_assistant", Enumerable.Range(0, JoinAvenue5.AssistantCount).Select(ja.GetAssistant), "assistant");
                        return f;
                    }, null);
                    add("festa", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("festa"), b2.Festa, "");
                        return f;
                    }, null);
                }
                break;

            case SAV6 s6:
                if (s6 is ISaveBlock6Main main)
                {
                    add("opower", () => OPower(main.OPower), null);
                    add("pokepuffs", () => Puffs(main.Puff), null);
                    add("link", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("link"), main.Link, "");
                        return f;
                    }, null);
                    add("super_training", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("super_training"), main.SuperTrain, "");
                        return f;
                    }, null);
                    add("roamer", () =>
                    {
                        var f = new Form();
                        var enc = main.Encount;
                        Fields.AddProperties(f.Add("encount"), enc, "");
                        var sec = f.Add("roamer");
                        Fields.AddProperties(sec, enc.Roamer, "roamer.");
                        sec.Sprite = Fields.SpriteOf(enc.Roamer, sav.Context);
                        return f;
                    }, null);
                }
                if (s6 is SAV6AO ao)
                {
                    add("secret_base", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("secret_base_self"), ao.SecretBase.GetSecretBaseSelf(), "self.");
                        for (var i = 0; i < SecretBase6Block.OtherSecretBaseCount; i++)
                        {
                            var other = ao.SecretBase.GetSecretBaseOther(i);
                            if (other.IsEmpty)
                                continue;
                            Fields.AddProperties(f.Add("secret_base_other", $"#{i + 1}"), other, $"other{i}.");
                        }
                        return f;
                    }, null);
                    add("contest", () =>
                    {
                        var f = new Form();
                        Fields.AddProperties(f.Add("contest"), ao.Contest, "");
                        return f;
                    }, null);
                }
                break;

            case SAV7 s7:
                add("festival_plaza", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("festival_plaza"), s7.Festa, "");
                    for (var i = 0; i < JoinFesta7.FestaFacilityCount; i++)
                        Fields.AddProperties(f.Add("festa_facility", $"#{i + 1}"), s7.Festa.GetFestaFacility(i), $"facility{i}.");
                    return f;
                }, null);
                add("pokebeans", () =>
                {
                    var f = new Form();
                    var s = f.Add("pokebeans");
                    var names = ResortSave7.GetBeanIndexNames();
                    for (var i = 0; i < names.Length; i++)
                    {
                        var idx = i;
                        s.Fields.Add(Fields.Int($"bean{i}", () => s7.ResortSave.GetPokebeanCount(idx), v => s7.ResortSave.SetPokebeanCount(idx, (int)v), 0, 255, "ItemCount", names[i]));
                    }
                    return f;
                }, null);
                add("resort", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("resort"), s7.ResortSave, "");
                    return f;
                }, null);
                break;

#if GOLDPINS_SWITCH
            case SAV7b b7:
                add("capture_records", () =>
                {
                    var f = new Form();
                    var c = b7.Captured;
                    var s = f.Add("capture_records");
                    var t = f.Add("transfer_records");
                    for (var i = 0; i <= CaptureRecords.MaxIndex; i++)
                    {
                        var idx = i;
                        var species = CaptureRecords.GetIndexSpecies((ushort)i);
                        var name = GameInfo.Strings.Species[species];
                        var sprite = Fields.SpeciesSprite(species, 0, sav.Context);
                        s.Fields.Add(Fields.Int($"captured{i}", () => c.GetCapturedCountIndex(idx), v => c.SetCapturedCountIndex(idx, (uint)v), 0, uint.MaxValue, "Captured", name));
                        t.Fields.Add(Fields.Int($"transferred{i}", () => c.GetTransferredCountIndex(idx), v => c.SetTransferredCountIndex(idx, (uint)v), 0, uint.MaxValue, "Transferred", name));
                        s.Fields[^1].Sprite = sprite;
                        t.Fields[^1].Sprite = sprite;
                    }
                    Fields.AddProperties(f.Add("capture_totals"), c, "total.");
                    return f;
                }, null);
                break;

            case SAV8SWSH swsh:
                add("raid_galar", () => Raids8(swsh.RaidGalar), null);
                add("raid_armor", () => Raids8(swsh.RaidArmor), null);
                add("raid_crown", () => Raids8(swsh.RaidCrown), null);
                break;

            case SAV8BS bs:
                add("poffins", () =>
                {
                    var f = new Form();
                    var all = bs.Poffins.GetPoffins();
                    Fields.AddEach(f, "poffin", all.Where(p => !p.IsNull), "poffin");
                    return f;
                }, null);
                add("underground_items", () =>
                {
                    var f = new Form();
                    var items = bs.Underground.ReadItems();
                    Fields.AddEach(f, "underground_item", items.Where(i => i.Count != 0), "ug", () => bs.Underground.WriteItems(items));
                    return f;
                }, null);
                add("seal_stickers", () =>
                {
                    var f = new Form();
                    var items = bs.SealList.ReadItems();
                    Fields.AddEach(f, "seal", items.Where(i => i.Count != 0), "seal", () => bs.SealList.WriteItems(items));
                    return f;
                }, null);
                add("contest", () =>
                {
                    var f = new Form();
                    Fields.AddProperties(f.Add("contest"), bs.Contest, "");
                    return f;
                }, null);
                break;

            case SAV9SV sv:
                add("raid_paldea", () => Raids9(sv.RaidPaldea), null);
                if (sv.SaveRevision >= 1)
                    add("raid_kitakami", () => Raids9(sv.RaidKitakami), null);
                if (sv.SaveRevision >= 2)
                    add("raid_blueberry", () => Raids9(sv.RaidBlueberry), null);
                add("raid_seven_star", () =>
                {
                    var f = new Form();
                    var raids = sv.RaidSevenStar;
                    for (var i = 0; i < raids.CountAll; i++)
                    {
                        var r = raids.GetRaid(i);
                        Fields.AddProperties(f.Add("raid", $"#{i + 1}"), r, $"raid{i}.");
                    }
                    return f;
                }, null);
                break;

            case SAV9ZA za:
                add("donuts", () =>
                {
                    var f = new Form();
                    for (var i = 0; i < DonutPocket9a.MaxCount; i++)
                    {
                        var d = za.Donuts.GetDonut(i);
                        if (d.IsEmpty)
                            continue;
                        Fields.AddProperties(f.Add("donut", $"#{i + 1}"), d, $"donut{i}.");
                    }
                    return f;
                }, null);
                break;

#endif
            case SAV4BR br:
                add("gear", () =>
                {
                    var f = new Form();
                    var s = f.Add("gear");
                    var g = br.GearUnlock;
                    for (var i = 0; i < g.Data.Length * 8; i++)
                    {
                        var idx = i;
                        s.Fields.Add(Fields.Bool($"gear{i}", () => br.GearUnlock.Get(idx), v => br.GearUnlock.Set(idx, v), "GearUnlocked", $"#{i + 1}"));
                    }
                    Fields.AddProperties(f.Add("gear_outfits"), br, "", exclude: OnlyGear(br));
                    return f;
                }, null);
                break;
        }
    }

    [UnconditionalSuppressMessage("Trimming", "IL2075", Justification = "PKHeX.Core is rooted (TrimmerRootAssembly).")]
    private static HashSet<string> OnlyGear(object o)
        => [.. o.GetType().GetProperties().Select(p => p.Name).Where(n => !n.StartsWith("Gear", StringComparison.Ordinal))];

    private Form Records()
    {
        var f = new Form();
        var s = f.Add("records");
        var max = RecordCount();
        for (var i = 0; i < max; i++)
        {
            var idx = i;
            s.Fields.Add(Fields.Int($"record{i}", () => GetRecord(idx), v => SetRecord(idx, (int)v), 0, int.MaxValue, "Record", $"#{i + 1}"));
        }
        return f;
    }

    private int RecordCount() => sav switch
    {
        SAV3 s => Probe(i => s.GetRecord(i), 64),
        SAV4 s => s.Records.Record32 + Record4.Record16,
        SAV5 => Record5.Record32 + Record5.Record16,
        SAV6 or SAV7 => RecordBlock6.RecordCount,
#if GOLDPINS_SWITCH
        SAV8BS => Record8b.RecordCount,
#endif
        _ => 0,
    };

    private int GetRecord(int i) => sav switch
    {
        SAV3 s => (int)s.GetRecord(i),
        SAV4 s => Record4Get(s.Records, i),
        SAV5 s => Record5Get(s.Records, i),
        SAV6 s => s.Records.GetRecord(i),
        SAV7 s => s.Records.GetRecord(i),
#if GOLDPINS_SWITCH
        SAV8BS s => s.Records.GetRecord(i),
#endif
        _ => 0,
    };

    private void SetRecord(int i, int v)
    {
        switch (sav)
        {
            case SAV3 s: s.SetRecord(i, (uint)v); break;
            case SAV4 s:
            {
                // One instance per access: each Records call wraps the same encrypted bytes anew.
                var r = s.Records;
                if (i < r.Record32)
                    r.SetRecord32(i, (uint)Math.Min(v, r.GetMax32(i)));
                else
                    r.SetRecord16(i - r.Record32, (ushort)Math.Min(v, r.GetMax16(i - r.Record32)));
                r.EndAccess();
                break;
            }
            case SAV5 s:
                if (i < Record5.Record32)
                    s.Records.SetRecord32(i, (uint)v);
                else
                    s.Records.SetRecord16(i - Record5.Record32, (ushort)Math.Min(v, ushort.MaxValue));
                s.Records.EndAccess(); // Gen 5 records stay encrypted at rest.
                break;
            case SAV6 s: s.Records.SetRecord(i, v); break;
            case SAV7 s: s.Records.SetRecord(i, v); break;
#if GOLDPINS_SWITCH
            case SAV8BS s: s.Records.SetRecord(i, v); break;
#endif
        }
    }

    /// <summary>Number of records the game keeps: upstream throws past the last one.</summary>
    private static int Probe(Func<int, uint> get, int max)
    {
        for (var i = 0; i < max; i++)
        {
            try { get(i); }
            catch (ArgumentOutOfRangeException) { return i; }
        }
        return max;
    }

    private static int Record4Get(Record4 r, int i)
    {
        var v = i < r.Record32 ? (int)Math.Min(r.GetRecord32(i), int.MaxValue) : r.GetRecord16(i - r.Record32);
        r.EndAccess();
        return v;
    }

    private static int Record5Get(Record5 r, int i)
    {
        var v = i < Record5.Record32 ? (int)Math.Min(r.GetRecord32(i), int.MaxValue) : r.GetRecord16(i - Record5.Record32);
        r.EndAccess();
        return v;
    }

    /// <summary>Mail kept in the PC (gen 3: 10 after the 6 party slots; gen 4, 5: 20). Only letters that exist are shown.</summary>
    private Form Mailbox()
    {
        var f = new Form();
        var (first, count) = sav.Generation == 3 ? (6, 10) : (0, 20);
        for (var i = first; i < first + count; i++)
        {
            MailDetail mail = sav switch
            {
                SAV3 s3 => s3.LargeBlock.GetMail(i),
                SAV4 s4 => s4.GetMail(i),
                SAV5 s5 => s5.GetMail(i),
                _ => throw new InvalidOperationException(),
            };
            if (mail.IsEmpty != false)
                continue;
            var m = mail;
            var sec = f.Add("mail", $"#{i - first + 1}");
            Fields.AddProperties(sec, m, $"mail{i}.", exclude: new HashSet<string> { "UserEntered" }, afterSet: () => m.CopyTo(sav));
            for (var a = 0; a < 3; a++)
            {
                for (var b = 0; b < 4; b++)
                {
                    var (x, y) = (a, b);
                    try { m.GetMessage(x, y); }
                    catch (Exception) { continue; }
                    if (sav.Generation == 3 && y >= 3)
                        continue;
                    sec.Fields.Add(Fields.Int($"mail{i}.word{x}.{y}", () => m.GetMessage(x, y), v => { m.SetMessage(x, y, (ushort)v); m.CopyTo(sav); },
                        0, ushort.MaxValue, "MailWord", $"{x + 1}-{y + 1}"));
                }
            }
            if (sav.Generation >= 4) // Gen 3 mail stores an internal species index.
                sec.Sprite = Fields.SpeciesSprite(m.AppearPKM, 0, sav.Context);
        }
        return f;
    }

    private static Form Chatter(IChatter c)
    {
        var f = new Form();
        var s = f.Add("chatter");
        s.Fields.Add(Fields.Bool("Initialized", () => c.Initialized, v => c.Initialized = v));
        s.Fields.Add(Fields.Int("ConfusionChance", () => c.ConfusionChance, null, 0, 100));
        var empty = !c.Initialized && !c.Recording.ContainsAnyExcept<byte>(0);
        // The recording itself (K-31): a short sound the app can play and exchange as WAV.
        s.Files.Add(new FormFile
        {
            Id = "recording", Label = "ChatterRecording", Name = "Chatot", Extension = "wav", Empty = empty,
            Export = () => ChatterAudio.ToWav(c.Recording),
            Import = data =>
            {
                ChatterAudio.FromWav(data).CopyTo(c.Recording);
                c.Initialized = true;
            },
        });
        s.Files.Add(new FormFile
        {
            Id = "recording_pcm", Label = "ChatterRecordingRaw", Name = "Chatot", Extension = "pcm", Empty = empty,
            Export = () => c.Recording.ToArray(),
            Import = data =>
            {
                if (data.Length != IChatter.SIZE_PCM)
                    throw new EngineException(ErrorCode.InvalidRequest, $"Recording must be {IChatter.SIZE_PCM} bytes.");
                data.CopyTo(c.Recording);
                c.Initialized = true;
            },
        });
        return f;
    }

    private static Form OPower(OPower6 op)
    {
        var f = new Form();
        var s = f.Add("opower");
        s.Fields.Add(Fields.Int("Points", () => op.Points, v => op.Points = (byte)v, 0, 255));
        var states = Enum.GetValues<OPowerFlagState>().Select(e => ((int)e, Fields.Humanize(e.ToString()))).ToList();
        foreach (var idx in Enum.GetValues<OPower6Index>())
        {
            var i = idx;
            s.Fields.Add(Fields.Options($"opower.{idx}", () => (int)op.GetState(i), v => op.SetState(i, (OPowerFlagState)v), states, "OPowerState", Fields.Humanize(idx.ToString())));
        }
        return f;
    }

    private static Form Puffs(Puff6 puff)
    {
        var f = new Form();
        var s = f.Add("pokepuffs");
        s.Fields.Add(Fields.Int("PuffCount", () => puff.PuffCount, v => puff.PuffCount = (int)v, 0, puff.GetPuffs().Length));
        var count = puff.GetPuffs().Length;
        for (var i = 0; i < count; i++)
        {
            var idx = i;
            s.Fields.Add(Fields.Int($"puff{i}", () => puff.GetPuffs()[idx], v =>
            {
                var all = puff.GetPuffs().ToArray();
                all[idx] = (byte)v;
                puff.SetPuffs(all);
            }, 0, 255, "Puff", $"#{i + 1}"));
        }
        return f;
    }

#if GOLDPINS_SWITCH
    private static Form Raids8(RaidSpawnList8 raids)
    {
        var f = new Form();
        var all = raids.GetAllRaids();
        for (var i = 0; i < all.Length; i++)
            Fields.AddProperties(f.Add("raid", $"#{i + 1}"), all[i], $"raid{i}.");
        return f;
    }

    private static Form Raids9(RaidSpawnList9 raids)
    {
        var f = new Form();
        var s = f.Add("raid_seeds");
        Fields.AddProperties(s, raids, "list.");
        var all = raids.GetAllRaids();
        for (var i = 0; i < all.Length; i++)
            Fields.AddProperties(f.Add("raid", $"#{i + 1}"), all[i], $"raid{i}.");
        return f;
    }

#endif
    /// <summary>Scalars stored directly on the save object (coins, battle points, underground stats...).</summary>
    private Form General()
    {
        var f = new Form();
        // Covered by the trainer page and box tools, or structural.
        HashSet<string> skip = ["OT", "TID16", "SID16", "ID32", "DisplayTID", "DisplaySID", "TrainerTID7", "TrainerSID7", "Gender",
            "Money", "PlayedHours", "PlayedMinutes", "PlayedSeconds", "CurrentBox", "Language", "Version", "Game",
            "BoxesUnlocked", "SecondsToStart", "SecondsToFame", "Metadata", "State", "Personal", "SAV", "HeldItems"];
        Fields.AddProperties(f.Add("save_general"), sav, "", exclude: skip);
        return f;
    }

    /// <summary>Upstream's block accessor (gen 5+): one editor per named block with editable values.</summary>
    [UnconditionalSuppressMessage("Trimming", "IL2075", Justification = "PKHeX.Core is rooted (TrimmerRootAssembly).")]
    private void AddBlocks(List<Editor> list)
    {
        var blocksProp = sav.GetType().GetProperty("Blocks", BindingFlags.Public | BindingFlags.Instance);
        if (blocksProp?.GetValue(sav) is not { } blocks)
            return;
        foreach (var p in blocksProp.PropertyType.GetProperties(BindingFlags.Public | BindingFlags.Instance)
                     .OrderBy(p => p.Name, StringComparer.Ordinal))
        {
            if (p.GetIndexParameters().Length != 0 || p.PropertyType.IsValueType || p.PropertyType == typeof(string)
                || p.PropertyType.Namespace != "PKHeX.Core" || typeof(System.Collections.IEnumerable).IsAssignableFrom(p.PropertyType))
                continue;
            var name = p.Name;
            // Storage and gifts have their own tools; raw edits there would bypass them.
            if (name is "Storage" or "BoxLayout" or "PartyInfo" or "MysteryGift" or "Gifts")
                continue;
            Form Build()
            {
                var f = new Form();
                var block = p.GetValue(blocks) ?? throw new InvalidOperationException();
                Fields.AddProperties(f.Add("block", Fields.Humanize(name)), block, "");
                return f;
            }
            try
            {
                if (Build().ToJson()["sections"]!.AsArray().Count > 0)
                    list.Add(new Editor($"block:{name}", "block", Fields.Humanize(name), Build));
            }
            catch (Exception) { }
        }
    }
}
