// SPDX-License-Identifier: GPL-3.0-or-later
using static System.Buffers.Binary.BinaryPrimitives;

namespace Goldpins.Engine.Tests;

/// <summary>
/// Builds a formatted GameCube memory card image (251 blocks) and copies <c>.gci</c> files onto it,
/// the way a memory card manager does. Used only to test whole-card support (K-24).
/// </summary>
internal sealed class GcCardBuilder
{
    private const int Block = 0x2000, Blocks = 256, Reserved = 5, Entry = 0x40;
    private readonly byte[] _card = new byte[Block * Blocks];
    private int _nextBlock = Reserved, _entries;

    public GcCardBuilder()
    {
        _card.AsSpan().Fill(0xFF);
        var header = _card.AsSpan(0, Block);
        header[..0x200].Clear();
        WriteUInt16BigEndian(header[0x22..], Block * Blocks / Block / 0x10); // size in megabits
        WriteUInt16BigEndian(header[0x24..], 0); // encoding: ANSI
        for (int b = 1; b <= 2; b++)
        {
            var dir = _card.AsSpan(b * Block, Block);
            WriteUInt16BigEndian(dir[0x1FFA..], (ushort)(b == 1 ? 1 : 0));
        }
        for (int b = 3; b <= 4; b++)
            _card.AsSpan(b * Block, Block).Clear();
    }

    public GcCardBuilder Add(byte[] gci)
    {
        var count = (gci.Length - Entry) / Block;
        var entry = gci.AsSpan(0, Entry).ToArray();
        WriteUInt16BigEndian(entry.AsSpan(0x36), (ushort)_nextBlock);
        WriteUInt16BigEndian(entry.AsSpan(0x38), (ushort)count);
        gci.AsSpan(Entry).CopyTo(_card.AsSpan(_nextBlock * Block));
        for (int b = 1; b <= 2; b++)
            entry.CopyTo(_card.AsSpan(b * Block + _entries * Entry));
        for (int b = 3; b <= 4; b++)
        {
            var bat = _card.AsSpan(b * Block, Block);
            for (int i = 0; i < count; i++)
            {
                int block = _nextBlock + i;
                WriteUInt16BigEndian(bat[(0x0A + (block - Reserved) * 2)..], (ushort)(i == count - 1 ? 0xFFFF : block + 1));
            }
            WriteUInt16BigEndian(bat[0x08..], (ushort)(_nextBlock + count - 1));
        }
        _nextBlock += count;
        _entries++;
        return this;
    }

    public byte[] Build()
    {
        Checksum(0, 0, 0x1FC, 0x1FC);
        for (int b = 1; b <= 2; b++)
            Checksum(b * Block, 0, 0x1FFC, 0x1FFC);
        for (int b = 3; b <= 4; b++)
        {
            var bat = _card.AsSpan(b * Block, Block);
            WriteUInt16BigEndian(bat[0x04..], 1);
            WriteUInt16BigEndian(bat[0x06..], (ushort)(Blocks - _nextBlock));
            Checksum(b * Block, 4, 0x1FFC, 0);
        }
        return (byte[])_card.Clone();
    }

    private void Checksum(int block, int start, int length, int at)
    {
        ushort sum = 0, inv = 0;
        var span = _card.AsSpan(block + start, length);
        for (int i = 0; i < span.Length; i += 2)
        {
            var v = ReadUInt16BigEndian(span[i..]);
            sum += v;
            inv += (ushort)~v;
        }
        if (sum == 0xFFFF) sum = 0;
        if (inv == 0xFFFF) inv = 0;
        WriteUInt16BigEndian(_card.AsSpan(block + at), sum);
        WriteUInt16BigEndian(_card.AsSpan(block + at + 2), inv);
    }
}
