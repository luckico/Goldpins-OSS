// SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections;
using System.Diagnostics.CodeAnalysis;
using System.Reflection;
using System.Text.Json.Nodes;
using Goldpins.Engine.Host;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// A typed field of a <see cref="Form"/>. The app renders every form with one widget: the engine says what a value is
/// (number with range, switch, text, choice), the app localizes <see cref="Label"/> when it knows the key and
/// otherwise shows <see cref="Text"/> (upstream data such as ribbon names) or a humanized property name.
/// </summary>
internal sealed class Field
{
    public required string Key { get; init; }
    /// <summary>Label id the app localizes (usually the upstream property name).</summary>
    public required string Label { get; init; }
    /// <summary>Display text from upstream data, used when the app has no translation for <see cref="Label"/>.</summary>
    public string? Text { get; init; }
    public required string Kind { get; init; } // int, bool, text, choice, hex, date, float
    public long Min { get; init; }
    public long Max { get; init; }
    public int MaxLength { get; init; }
    /// <summary>Picker list the app already has (species, moves, items, balls, abilities, natures, types).</summary>
    public string? Source { get; init; }
    public JsonArray? Options { get; init; }
    public required Func<JsonNode?> Get { get; init; }
    public Action<JsonNode?>? Set { get; init; }
    /// <summary>Sprite atlas name for what the field is about (a species or item), when known.</summary>
    public string? Sprite { get; set; }

    public JsonObject ToJson()
    {
        var o = new JsonObject { ["key"] = Key, ["label"] = Label, ["kind"] = Kind, ["value"] = Get() };
        if (Text is not null) o["text"] = Text;
        if (Kind is "int" or "hex") { o["min"] = Min; o["max"] = Max; }
        if (Kind == "text") o["max_length"] = MaxLength;
        if (Source is not null) o["source"] = Source;
        if (Sprite is not null) o["sprite"] = Sprite;
        if (Options is not null) o["options"] = Options.DeepClone();
        if (Set is null) o["readonly"] = true;
        return o;
    }
}

/// <summary>A one-step operation on a section or form (unlock all, delete, move up...). Runs as one undo step.</summary>
internal sealed class FormAction
{
    public required string Id { get; init; }
    /// <summary>Label id the app localizes.</summary>
    public required string Label { get; init; }
    public string? Text { get; init; }
    /// <summary>Destructive actions ask before running.</summary>
    public bool Confirm { get; init; }
    public required Action Run { get; init; }

    public JsonObject ToJson()
    {
        var o = new JsonObject { ["id"] = Id, ["label"] = Label };
        if (Text is not null) o["text"] = Text;
        if (Confirm) o["confirm"] = true;
        return o;
    }
}

/// <summary>Data the section holds as a whole file (recording, wallpaper, video): export and, when allowed, import.
/// <see cref="Image"/> marks a picture the app can show and exchange as PNG.</summary>
internal sealed class FormFile
{
    public required string Id { get; init; }
    public required string Label { get; init; }
    public string? Text { get; init; }
    /// <summary>File name without extension, and extension, for export.</summary>
    public required string Name { get; init; }
    public required string Extension { get; init; }
    public required Func<byte[]> Export { get; init; }
    /// <summary>Validates and stores an imported file; throws <see cref="EngineException"/> on wrong input.</summary>
    public Action<byte[]>? Import { get; init; }
    public bool Empty { get; init; }
    public FormImage? Image { get; init; }

    public JsonObject ToJson()
    {
        var o = new JsonObject { ["id"] = Id, ["label"] = Label, ["name"] = Name, ["extension"] = Extension };
        if (Text is not null) o["text"] = Text;
        if (Import is null) o["readonly"] = true;
        if (Empty) o["empty"] = true;
        if (Image is { } img) { o["image_width"] = img.Width; o["image_height"] = img.Height; }
        return o;
    }
}

/// <summary>Pixels of a picture as RGBA, 8 bits a channel, rows top to bottom.</summary>
internal sealed record FormImage(int Width, int Height, Func<byte[]> GetRgba, Action<byte[]>? SetRgba);

internal sealed class Section(string title, string? text = null)
{
    /// <summary>Title id the app localizes; <see cref="Text"/> is the fallback (upstream names, indexes).</summary>
    public string Title { get; } = title;
    public string? Text { get; } = text;
    /// <summary>Sprite for the whole section (the species of a raid, roamer or honey tree), when known.</summary>
    public string? Sprite { get; set; }
    public List<Field> Fields { get; } = [];
    public List<FormAction> Actions { get; } = [];
    public List<FormFile> Files { get; } = [];

    public bool IsEmpty => Fields.Count == 0 && Actions.Count == 0 && Files.Count == 0;

    public JsonObject ToJson()
    {
        var arr = new JsonArray();
        foreach (var f in Fields)
        {
            // A field whose upstream getter fails on this save (index not used by this game) is left out.
            try { arr.Add((JsonNode)f.ToJson()); }
            catch (Exception) { }
        }
        var o = new JsonObject { ["title"] = Title, ["text"] = Text, ["sprite"] = Sprite, ["fields"] = arr };
        if (Actions.Count > 0) o["actions"] = new JsonArray([.. Actions.Select(a => (JsonNode)a.ToJson())]);
        if (Files.Count > 0) o["files"] = new JsonArray([.. Files.Select(f => (JsonNode)f.ToJson())]);
        return o;
    }
}

internal sealed class Form
{
    public List<Section> Sections { get; } = [];
    /// <summary>Runs after changes are applied (write back copies, refresh checksums).</summary>
    public Action? Commit { get; set; }

    public Section Add(string title, string? text = null)
    {
        var s = new Section(title, text);
        Sections.Add(s);
        return s;
    }

    private static bool SameNumber(JsonNode? a, JsonNode? b)
    {
        try { return a is not null && b is not null && Fields.ToLong(a, "") == Fields.ToLong(b, ""); }
        catch (EngineException) { return false; }
    }

    /// <summary>Operations on the whole form (shown above its sections).</summary>
    public List<FormAction> Actions { get; } = [];

    public JsonObject ToJson()
    {
        var o = new JsonObject
        {
            ["sections"] = new JsonArray([.. Sections.Select(s => s.ToJson())
                .Where(s => s["fields"]!.AsArray().Count > 0 || s.ContainsKey("actions") || s.ContainsKey("files")).Select(s => (JsonNode)s)]),
        };
        if (Actions.Count > 0) o["actions"] = new JsonArray([.. Actions.Select(a => (JsonNode)a.ToJson())]);
        return o;
    }

    private FormAction FindAction(string id)
        => Actions.Concat(Sections.SelectMany(s => s.Actions)).FirstOrDefault(a => a.Id == id)
           ?? throw new EngineException(ErrorCode.InvalidRequest, $"Unknown action '{id}'.");

    public FormFile FindFile(string id)
        => Sections.SelectMany(s => s.Files).FirstOrDefault(f => f.Id == id)
           ?? throw new EngineException(ErrorCode.InvalidRequest, $"Unknown file '{id}'.");

    public void Run(string actionId)
    {
        var a = FindAction(actionId);
        try { a.Run(); }
        catch (EngineException) { throw; }
        catch (Exception e) { throw new EngineException(ErrorCode.InvalidRequest, $"{actionId}: {e.Message}"); }
        Commit?.Invoke();
    }

    public void Import(string fileId, byte[] data)
    {
        var f = FindFile(fileId);
        if (f.Import is null)
            throw new EngineException(ErrorCode.InvalidRequest, $"File '{fileId}' cannot be replaced.");
        try { f.Import(data); }
        catch (EngineException) { throw; }
        catch (Exception e) { throw new EngineException(ErrorCode.InvalidRequest, $"{fileId}: {e.Message}"); }
        Commit?.Invoke();
    }

    public void ImportImage(string fileId, byte[] rgba, int width, int height)
    {
        var f = FindFile(fileId);
        if (f.Image is not { SetRgba: { } set } img)
            throw new EngineException(ErrorCode.InvalidRequest, $"File '{fileId}' is not a picture.");
        if (width != img.Width || height != img.Height || rgba.Length != width * height * 4)
            throw new EngineException(ErrorCode.InvalidRequest, $"Picture must be {img.Width}x{img.Height}.");
        set(rgba);
        Commit?.Invoke();
    }

    /// <summary>Applies <c>{key: value}</c>; unknown or read-only keys are rejected before anything changes.</summary>
    public void Apply(JsonObject changes)
    {
        var all = Sections.SelectMany(s => s.Fields).ToDictionary(f => f.Key);
        var plan = new List<(Field, JsonNode?)>();
        foreach (var (key, value) in changes)
        {
            if (!all.TryGetValue(key, out var f) || f.Set is null)
                throw new EngineException(ErrorCode.InvalidRequest, $"Field '{key}' cannot be changed.");
            // Unchanged values are not written: some upstream setters have side effects or reject a rewrite.
            if (JsonNode.DeepEquals(f.Get(), value) || (f.Kind is "int" or "hex" or "choice" && SameNumber(f.Get(), value)))
                continue;
            plan.Add((f, value));
        }
        foreach (var (f, value) in plan)
        {
            try { f.Set!(value); }
            catch (EngineException) { throw; }
            catch (Exception e) { throw new EngineException(ErrorCode.InvalidRequest, $"{f.Key}: {e.Message}"); }
        }
        Commit?.Invoke();
    }
}

/// <summary>Builds fields from getters/setters or, for upstream objects, from their public properties.</summary>
internal static class Fields
{
    public static Field Int(string key, Func<long> get, Action<long>? set, long min, long max, string? label = null, string? text = null)
        => new()
        {
            Key = key, Label = label ?? key, Text = text, Kind = "int", Min = min, Max = max,
            Get = () => get(),
            Set = set is null ? null : v => set(CheckRange(key, ToLong(v, key), min, max)),
        };

    public static Field Bool(string key, Func<bool> get, Action<bool>? set, string? label = null, string? text = null)
        => new()
        {
            Key = key, Label = label ?? key, Text = text, Kind = "bool",
            Get = () => get(),
            Set = set is null ? null : v => set(v?.GetValue<bool>() ?? false),
        };

    public static Field Choice(string key, Func<int> get, Action<int>? set, string source, string? label = null, string? text = null)
        => new()
        {
            Key = key, Label = label ?? key, Text = text, Kind = "choice", Source = source,
            Get = () => get(),
            Set = set is null ? null : v => set((int)ToLong(v, key)),
        };

    public static Field Options(string key, Func<int> get, Action<int>? set, IEnumerable<(int Id, string Text)> options, string? label = null, string? text = null)
    {
        var list = options.ToList();
        return new()
        {
            Key = key, Label = label ?? key, Text = text, Kind = "choice",
            Options = new JsonArray([.. list.Select(o => (JsonNode)new JsonArray(o.Id, o.Text))]),
            Get = () => get(),
            Set = set is null ? null : v =>
            {
                var id = (int)ToLong(v, key);
                if (!list.Any(o => o.Id == id))
                    throw new EngineException(ErrorCode.InvalidRequest, $"{key}: value not allowed.");
                set(id);
            },
        };
    }

    public static Field Text(string key, Func<string> get, Action<string>? set, int maxLength, string? label = null, string? text = null)
        => new()
        {
            Key = key, Label = label ?? key, Text = text, Kind = "text", MaxLength = maxLength,
            Get = () => get(),
            Set = set is null ? null : v =>
            {
                var s = v?.GetValue<string>() ?? "";
                set(s.Length > maxLength ? s[..maxLength] : s);
            },
        };

    public static Field Date(string key, Func<DateOnly?> get, Action<DateOnly?>? set, string? label = null)
        => new()
        {
            Key = key, Label = label ?? key, Kind = "date",
            Get = () => get()?.ToString("yyyy-MM-dd"),
            Set = set is null ? null : v =>
            {
                var s = v?.GetValue<string>();
                set(string.IsNullOrEmpty(s) ? null : DateOnly.ParseExact(s, "yyyy-MM-dd"));
            },
        };

    internal static long ToLong(JsonNode? v, string key)
    {
        try
        {
            return v switch
            {
                null => throw new EngineException(ErrorCode.InvalidRequest, $"Missing '{key}'."),
                JsonValue jv when jv.TryGetValue<long>(out var l) => l,
                JsonValue jv when jv.TryGetValue<int>(out var i) => i,
                JsonValue jv when jv.TryGetValue<uint>(out var u) => u,
                JsonValue jv when jv.TryGetValue<double>(out var d) && d == Math.Floor(d) => checked((long)d),
                JsonValue jv when jv.TryGetValue<bool>(out var b) => b ? 1 : 0,
                JsonValue jv when jv.TryGetValue<string>(out var s) => s.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
                    ? Convert.ToInt64(s[2..], 16) : long.Parse(s, System.Globalization.CultureInfo.InvariantCulture),
                _ => throw new EngineException(ErrorCode.InvalidRequest, $"'{key}' must be a number."),
            };
        }
        catch (FormatException) { throw new EngineException(ErrorCode.InvalidRequest, $"'{key}' must be a number."); }
        catch (OverflowException) { throw new EngineException(ErrorCode.InvalidRequest, $"'{key}' out of range."); }
    }

    private static long CheckRange(string key, long v, long min, long max)
        => v < min || v > max ? throw new EngineException(ErrorCode.InvalidRequest, $"{key}: {v} not in {min}..{max}.") : v;

    // ---- Reflection over upstream objects (PKHeX.Core is rooted for trimming; see Goldpins.Engine.csproj) ----

    private static readonly HashSet<string> Skipped =
    [
        // Raw buffers, checksums and bookkeeping that the editors never expose.
        "Data", "Checksum", "ChecksumValid", "Valid", "Offset", "SIZE", "Size", "Raw", "Buffer", "Span", "Memory",
        "Length", "Count", "Item", "Context", "Version", "Generation", "Format",
        // Structural: changing them corrupts the save; the box and party tools manage them.
        "PartyCount", "BoxCount", "SlotCount", "CurrentBox", "CurrentSlot", "SaveRevision", "Revision", "Magic", "ROMCode", "SaveFileExists", "FlagsBoxContentChanged",
    ];

    /// <summary>Adds a field for each public, read-write, scalar property of <paramref name="obj"/>.
    /// <paramref name="readOnly"/> also lists read-only scalars (shown, not editable).</summary>
    [UnconditionalSuppressMessage("Trimming", "IL2075", Justification = "PKHeX.Core is rooted (TrimmerRootAssembly).")]
    public static void AddProperties(Section section, object obj, string prefix, bool readOnly = false, ISet<string>? exclude = null, Action? afterSet = null)
    {
        var type = obj.GetType();
        if (Context is { } ctx)
            section.Sprite ??= SpriteOf(obj, ctx); // A raid, roamer or showcased Pokémon shows its sprite.
        foreach (var p in type.GetProperties(BindingFlags.Public | BindingFlags.Instance))
        {
            if (p.GetIndexParameters().Length != 0 || !p.CanRead || p.GetMethod?.IsPublic != true)
                continue;
            if (Skipped.Contains(p.Name) || exclude?.Contains(p.Name) == true)
                continue;
            var writable = p.CanWrite && p.SetMethod?.IsPublic == true;
            if (!writable && !readOnly)
                continue;
            try { p.GetValue(obj); }
            catch (Exception) { continue; } // Not available on this save (upstream throws).
            if (Scalar(section, obj, p, prefix, writable, afterSet) is { } f)
                section.Fields.Add(f);
        }
    }

    private static Field? Scalar(Section section, object obj, PropertyInfo p, string prefix, bool writable, Action? afterSet)
    {
        var t = Nullable.GetUnderlyingType(p.PropertyType) ?? p.PropertyType;
        var key = prefix + p.Name;
        JsonNode? Read()
        {
            object? v;
            try { v = p.GetValue(obj); }
            catch (Exception) { return null; }
            return v switch
            {
                null => null,
                bool b => b,
                string s => s,
                Enum e => Convert.ToInt64(e, System.Globalization.CultureInfo.InvariantCulture),
                float f => (double)f,
                double d => d,
                ulong u => (long)u,
                IConvertible c => c.ToInt64(System.Globalization.CultureInfo.InvariantCulture),
                _ => null,
            };
        }
        Action<JsonNode?>? Writer(Func<JsonNode?, object?> convert) => !writable ? null : v =>
        {
            p.SetValue(obj, convert(v));
            afterSet?.Invoke();
        };

        if (t == typeof(bool))
            return new Field { Key = key, Label = p.Name, Kind = "bool", Get = Read, Set = Writer(v => v?.GetValue<bool>() ?? false) };
        if (t == typeof(string))
            return new Field { Key = key, Label = p.Name, Kind = "text", MaxLength = 64, Get = Read, Set = Writer(v => v?.GetValue<string>() ?? "") };
        if (t == typeof(float) || t == typeof(double))
            return new Field
            {
                Key = key, Label = p.Name, Kind = "float", Get = Read,
                Set = Writer(v => Convert.ChangeType(v?.GetValue<double>() ?? 0, t, System.Globalization.CultureInfo.InvariantCulture)),
            };
        if (t.IsEnum)
        {
            // Natures and types get the app's pickers.
            var enumSource = t == typeof(PKHeX.Core.Nature) ? "natures" : t == typeof(PKHeX.Core.MoveType) ? "types" : null;
            if (enumSource is not null && writable)
                return new Field
                {
                    Key = key, Label = p.Name, Kind = "choice", Source = enumSource, Get = Read,
                    Set = Writer(v => Enum.ToObject(t, ToLong(v, key))),
                };
            if (t.IsDefined(typeof(FlagsAttribute), false))
                return IntField(Enum.GetUnderlyingType(t), v => Enum.ToObject(t, v));
            var names = Enum.GetNames(t);
            var values = Enum.GetValuesAsUnderlyingType(t).Cast<object>()
                .Select(o => Convert.ToInt64(o, System.Globalization.CultureInfo.InvariantCulture)).ToArray();
            var opts = new JsonArray();
            for (var i = 0; i < names.Length; i++)
                opts.Add((JsonNode)new JsonArray(values[i], Humanize(names[i])));
            return new Field
            {
                Key = key, Label = p.Name, Kind = "choice", Options = opts, Get = Read,
                Set = Writer(v => Enum.ToObject(t, ToLong(v, key))),
            };
        }
        if (Range(t) is { } r)
        {
            // Upstream ids get the app's pickers instead of bare numbers.
            var source = p.Name switch
            {
                "Species" => "species",
                "HeldItem" or "Item" or "ItemID" => "items",
                "Move" or "Move1" or "Move2" or "Move3" or "Move4"
                    or "RelearnMove1" or "RelearnMove2" or "RelearnMove3" or "RelearnMove4" => "moves",
                "Ability" => "abilities",
                "Ball" => "balls",
                _ => null,
            };
            if (source is not null && writable)
                return new Field
                {
                    Key = key, Label = p.Name, Kind = "choice", Source = source, Get = Read,
                    Set = Writer(v => Convert.ChangeType(CheckRange(key, ToLong(v, key), r.Min, r.Max), t, System.Globalization.CultureInfo.InvariantCulture)),
                };
            return IntField(t, v => Convert.ChangeType(v, t, System.Globalization.CultureInfo.InvariantCulture));
        }
        return null;

        Field? IntField(Type it, Func<long, object> make)
        {
            if (Range(it) is not { } rr)
                return null;
            var hex = it == typeof(uint) || it == typeof(ulong) || it == typeof(long);
            return new Field
            {
                Key = key, Label = p.Name, Kind = hex && rr.Max > int.MaxValue ? "hex" : "int", Min = rr.Min, Max = rr.Max, Get = Read,
                Set = Writer(v => make(CheckRange(key, ToLong(v, key), rr.Min, rr.Max))),
            };
        }
    }

    private static (long Min, long Max)? Range(Type t) => Type.GetTypeCode(t) switch
    {
        TypeCode.Byte => (byte.MinValue, byte.MaxValue),
        TypeCode.SByte => (sbyte.MinValue, sbyte.MaxValue),
        TypeCode.Int16 => (short.MinValue, short.MaxValue),
        TypeCode.UInt16 => (ushort.MinValue, ushort.MaxValue),
        TypeCode.Int32 => (int.MinValue, int.MaxValue),
        TypeCode.UInt32 => (uint.MinValue, uint.MaxValue),
        TypeCode.Int64 => (long.MinValue, long.MaxValue),
        TypeCode.UInt64 => (0, long.MaxValue),
        _ => null,
    };

    /// <summary>Sprite of a species ("b…" atlas names, as in the box view); null for none.</summary>
    public static string? SpeciesSprite(int species, int form, PKHeX.Core.EntityContext context)
        => species <= 0 ? null : 'b' + PKHeX.Drawing.PokeSprite.SpriteName.GetResourceStringSprite((ushort)species, (byte)form, 0, 0, context);

    public static string? ItemSprite(int item) => item <= 0 ? null : $"bitem_{item}";

    /// <summary>Species sprite for an upstream object with a <c>Species</c> (and optional <c>Form</c>) property.</summary>
    [UnconditionalSuppressMessage("Trimming", "IL2075", Justification = "PKHeX.Core is rooted (TrimmerRootAssembly).")]
    public static string? SpriteOf(object obj, PKHeX.Core.EntityContext context)
    {
        try
        {
            var t = obj.GetType();
            if (t.GetProperty("Species")?.GetValue(obj) is not IConvertible sp)
                return null;
            var form = t.GetProperty("Form")?.GetValue(obj) is IConvertible f ? f.ToInt32(null) : 0;
            return SpeciesSprite(sp.ToInt32(null), form, context);
        }
        catch (Exception) { return null; }
    }

    /// <summary>One section per element of an upstream list (raid dens, poffins, secret bases...).</summary>
    /// <summary>Game of the open save, for sprite names (set by <see cref="SaveEditors"/>).</summary>
    [ThreadStatic] public static PKHeX.Core.EntityContext? Context;

    public static void AddEach(Form form, string title, IEnumerable items, string prefix, Action? afterSet = null)
    {
        var i = 0;
        foreach (var item in items)
        {
            if (item is null) { i++; continue; }
            var s = form.Add(title, $"#{i + 1}");
            AddProperties(s, item, $"{prefix}{i}.", afterSet: afterSet);
            i++;
        }
    }

    /// <summary>"RaidSeed" → "Raid Seed", "HT_HP" → "HT HP".</summary>
    public static string Humanize(string name)
    {
        var sb = new System.Text.StringBuilder(name.Length + 8);
        for (var i = 0; i < name.Length; i++)
        {
            var c = name[i];
            if (c == '_') { sb.Append(' '); continue; }
            if (i > 0 && char.IsUpper(c) && (char.IsLower(name[i - 1]) || (i + 1 < name.Length && char.IsLower(name[i + 1]) && char.IsUpper(name[i - 1]))))
                sb.Append(' ');
            sb.Append(c);
        }
        return sb.ToString().Replace("  ", " ");
    }
}
