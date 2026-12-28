// SPDX-License-Identifier: GPL-3.0-or-later
//
// Exports upstream sprites (PKHeX.Drawing.PokeSprite) for the app, named by their upstream resource
// name, plus an index used to diff upstream syncs.
//
//   Goldpins.SpriteExport <pkhex root> <output dir> <index.json> [full|store]
//
// "store" leaves out images only Nintendo Switch games use (StoreSprites.cs) and does not touch the index,
// which always describes the full set.
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using Goldpins.SpriteExport;

var edition = args.Length > 3 ? args[3] : "full";
if (args.Length is not (3 or 4) || edition is not ("full" or "store"))
{
    Console.Error.WriteLine("usage: Goldpins.SpriteExport <pkhex root> <output dir> <index.json> [full|store]");
    return 2;
}

var (root, outDir, indexPath) = (args[0], args[1], args[2]);
// Sets the app shows: Pokémon sprites (exported under b_), held items (bitem_), balls, status/marker icons, and ribbons/marks.
// Upstream only keeps pixel box sprites (b_) through #905, while Artwork sprites (a_) cover #1–#1025 in one 68×56 style.
// Prefer a_ for Pokémon (falling back to b_ only when a_ lacks that species/form), and never fall back to pixel shinies
// (b_*s) when the non-shiny artwork exists so the art style stays consistent across the grid.
(string Project, Regex Include)[] sources =
[
    ("PKHeX.Drawing.PokeSprite", new Regex(@"^(b_|bitem_|_ball|alpha|rare_icon|sick|dyna$|helditem$|locked$|starter$|valid$|warn$|hint$)")),
    ("PKHeX.Drawing.Misc", new Regex(@"^ribbon")),
];

if (Directory.Exists(outDir))
    Directory.Delete(outDir, true);
Directory.CreateDirectory(outDir);

var switchOnly = edition == "store" ? StoreSprites.SwitchOnly() : null;
var entries = new SortedDictionary<string, string>(StringComparer.Ordinal);
var written = new HashSet<string>(StringComparer.Ordinal);
var artworkBase = new HashSet<string>(StringComparer.Ordinal);

void WriteSprite(string name, string source)
{
    var bytes = File.ReadAllBytes(source);
    File.WriteAllBytes(Path.Combine(outDir, name + ".png"), bytes);
    entries[name] = Convert.ToHexStringLower(SHA256.HashData(bytes))[..16];
}

foreach (var (project, include) in sources)
{
    var spriteProject = Path.Combine(root, project);
    var resx = XDocument.Load(Path.Combine(spriteProject, "Properties", "Resources.resx"));
    var boxPokemon = new List<(string Target, string Source)>();
    var itemFallbacks = new List<(string Target, string Source)>();
    var primaryItems = new HashSet<string>(StringComparer.Ordinal);
    foreach (var data in resx.Root!.Elements("data"))
    {
        var name = data.Attribute("name")?.Value;
        var type = data.Attribute("type")?.Value ?? "";
        var value = data.Element("value")?.Value;
        if (name is null || value is null || !type.StartsWith("System.Resources.ResXFileRef"))
            continue;
        var relative = value.Split(';')[0].Replace('\\', Path.DirectorySeparatorChar);
        if (!relative.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
            continue;
        var source = Path.GetFullPath(Path.Combine(spriteProject, "Properties", relative));
        if (project == "PKHeX.Drawing.PokeSprite" && name.StartsWith("a_", StringComparison.Ordinal))
        {
            var target = "b_" + name[2..];
            written.Add(target);
            if (!name.EndsWith('s'))
                artworkBase.Add(target);
            if (switchOnly?.Invoke(target) != true)
                WriteSprite(target, source);
        }
        else if (project == "PKHeX.Drawing.PokeSprite" && name.StartsWith("b_", StringComparison.Ordinal))
        {
            boxPokemon.Add((name, source));
        }
        else if (include.IsMatch(name))
        {
            primaryItems.Add(name);
            if (switchOnly?.Invoke(name) != true)
                WriteSprite(name, source);
        }
        else if (project == "PKHeX.Drawing.PokeSprite" && name.StartsWith("aitem_", StringComparison.Ordinal))
        {
            itemFallbacks.Add(("bitem_" + name[6..], source));
        }
    }
    foreach (var (target, source) in boxPokemon)
    {
        if (written.Contains(target))
            continue;
        if (target.EndsWith('s') && artworkBase.Contains(target[..^1]))
            continue;
        if (switchOnly?.Invoke(target) == true)
            continue;
        WriteSprite(target, source);
    }
    foreach (var (target, source) in itemFallbacks)
    {
        if (primaryItems.Contains(target) || entries.ContainsKey(target))
            continue;
        if (switchOnly?.Invoke(target) == true)
            continue;
        WriteSprite(target, source);
    }
}

if (edition == "store")
{
    Console.WriteLine($"Exported {entries.Count} store edition sprites to {outDir}");
    return 0;
}

var index = new JsonObject
{
    ["schema"] = 1,
    ["count"] = entries.Count,
    ["sprites"] = new JsonObject(entries.Select(e => KeyValuePair.Create(e.Key, (JsonNode?)e.Value))),
};
Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(indexPath))!);
File.WriteAllText(indexPath, index.ToJsonString(new JsonSerializerOptions { WriteIndented = true }) + "\n");
Console.WriteLine($"Exported {entries.Count} sprites to {outDir}");
return 0;
