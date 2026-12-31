// SPDX-License-Identifier: GPL-3.0-or-later
//
// Exports upstream sprites (PKHeX.Drawing.PokeSprite) into a single binary archive
// (`sprites.pak`) for the app, plus a JSON index used to diff upstream syncs.
//
//   Goldpins.SpriteExport <pkhex root> <output dir> <index.json> [full|store]
//
// "store" leaves out images only Nintendo Switch games use (StoreSprites.cs) and does not touch the index,
// which always describes the full set.
//
// Archive format (`sprites.pak`, little-endian):
//   [4B]  magic   "GPSP"
//   [4B]  version 1 (uint32)
//   [4B]  count   N (uint32)
//   N * entry (sorted by ordinal name):
//     [2B] nameLen (uint16)
//     [nameLen B] UTF-8 sprite name (without .png)
//     [4B] offset  (uint32, byte offset from start of file)
//     [4B] length  (uint32, byte length of raw PNG)
//   Followed by concatenated raw PNG payloads.
using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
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
var payloads = new SortedDictionary<string, byte[]>(StringComparer.Ordinal);
var written = new HashSet<string>(StringComparer.Ordinal);
var artworkBase = new HashSet<string>(StringComparer.Ordinal);

void CollectSprite(string name, string source)
{
    var bytes = File.ReadAllBytes(source);
    payloads[name] = bytes;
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
                CollectSprite(target, source);
        }
        else if (project == "PKHeX.Drawing.PokeSprite" && name.StartsWith("b_", StringComparison.Ordinal))
        {
            boxPokemon.Add((name, source));
        }
        else if (include.IsMatch(name))
        {
            primaryItems.Add(name);
            if (switchOnly?.Invoke(name) != true)
                CollectSprite(name, source);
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
        CollectSprite(target, source);
    }
    foreach (var (target, source) in itemFallbacks)
    {
        if (primaryItems.Contains(target) || entries.ContainsKey(target))
            continue;
        if (switchOnly?.Invoke(target) == true)
            continue;
        CollectSprite(target, source);
    }
}

// Write single binary archive `sprites.pak`.
var encodedNames = payloads.Keys.Select(k => (Name: k, Bytes: Encoding.UTF8.GetBytes(k))).ToList();
var headerSize = 12 + encodedNames.Sum(e => 2 + e.Bytes.Length + 8);
var pakPath = Path.Combine(outDir, "sprites.pak");
using (var fs = File.Create(pakPath))
using (var bw = new BinaryWriter(fs))
{
    bw.Write("GPSP"u8);
    bw.Write((uint)1);
    bw.Write((uint)payloads.Count);
    uint offset = (uint)headerSize;
    foreach (var (name, nameBytes) in encodedNames)
    {
        var data = payloads[name];
        bw.Write((ushort)nameBytes.Length);
        bw.Write(nameBytes);
        bw.Write(offset);
        bw.Write((uint)data.Length);
        offset += (uint)data.Length;
    }
    foreach (var (name, _) in encodedNames)
        bw.Write(payloads[name]);
}

if (edition == "store")
{
    Console.WriteLine($"Exported {entries.Count} store edition sprites to {pakPath}");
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
Console.WriteLine($"Exported {entries.Count} sprites to {pakPath}");
return 0;
