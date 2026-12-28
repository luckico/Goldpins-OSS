// SPDX-License-Identifier: GPL-3.0-or-later
using PKHeX.Core;

namespace Goldpins.Engine.Modules.Pokemon;

/// <summary>
/// Round-trip check for an unmodified save. Upstream rewrites a few fields on every write on purpose;
/// those byte ranges are listed here per save type and nothing else may differ.
/// </summary>
internal static class RoundTrip
{
    public static bool Matches(SaveFile sav, ReadOnlySpan<byte> original, ReadOnlySpan<byte> written)
    {
        if (written.Length != original.Length)
            return false;
        var allowed = Normalized(sav);
        for (int i = 0; i < original.Length; i++)
        {
            if (original[i] != written[i] && !allowed.Any(r => r.Contains(i)))
                return false;
        }
        return true;
    }

    private readonly record struct Range(int Start, int Length)
    {
        public bool Contains(int offset) => (uint)(offset - Start) < (uint)Length;
    }

    // HG/SS: upstream marks every box as changed so the game rewrites all boxes on its next save
    // (SAV4HGSS.GetFinalData). The flags sit at storage+0x12004; the storage block checksum follows from them.
    // Storage starts at 0xF700 in either 0x40000 partition.
    private const int HgssStorage = 0xF700, HgssStorageSize = 0x12310, HgssPartition = 0x40000;

    private static Range[] Normalized(SaveFile sav) => sav switch
    {
        SAV4HGSS =>
        [
            new(HgssStorage + 0x12004, 4), new(HgssStorage + HgssStorageSize - 2, 2),
            new(HgssPartition + HgssStorage + 0x12004, 4), new(HgssPartition + HgssStorage + HgssStorageSize - 2, 2),
        ],
        _ => [],
    };
}
