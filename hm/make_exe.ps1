# Makes HM.exe: a copy of the Steam copy's HOOD.exe (the Godot runtime) with HOOD Malevolence's icon (hm\hm.ico),
# and notes which HOOD.exe it was made from in hm\exe_source.txt ("unix seconds|bytes"), so HM knows when Steam
# updated HOOD. Run by install_hm.ps1 and, after a Steam update, by HM itself (hm.gd). Only HM.exe is changed.
param([Parameter(Mandatory = $true)][string]$GameDir, [string]$HmDir = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'
$from = Join-Path $GameDir 'HOOD.exe'
$to = Join-Path $HmDir 'HM.exe'
# never write through an old hard link (that would change HOOD.exe itself): a new, separate file
if (Test-Path $to) { Remove-Item $to -Force }
Copy-Item $from $to

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

public static class HmIcon {
    const uint LOAD_AS_DATA = 0x2;
    static readonly IntPtr RT_ICON = (IntPtr)3, RT_GROUP_ICON = (IntPtr)14;
    delegate bool NameProc(IntPtr module, IntPtr type, IntPtr name, IntPtr param);
    delegate bool LangProc(IntPtr module, IntPtr type, IntPtr name, ushort lang, IntPtr param);
    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr LoadLibraryEx(string file, IntPtr h, uint flags);
    [DllImport("kernel32")] static extern bool FreeLibrary(IntPtr module);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool EnumResourceNames(IntPtr module, IntPtr type, NameProc cb, IntPtr param);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool EnumResourceLanguages(IntPtr module, IntPtr type, IntPtr name, LangProc cb, IntPtr param);
    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr BeginUpdateResource(string file, bool deleteExisting);
    [DllImport("kernel32", SetLastError = true)] static extern bool UpdateResource(IntPtr update, IntPtr type, IntPtr name, ushort lang, byte[] data, uint size);
    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool UpdateResource(IntPtr update, IntPtr type, string name, ushort lang, byte[] data, uint size);
    [DllImport("kernel32", SetLastError = true)] static extern bool EndUpdateResource(IntPtr update, bool discard);

    // The exe's first icon group (the one Explorer shows) gets the .ico's images, in every language it has.
    public static void Set(string exe, string ico) {
        object group = 1;
        var langs = new List<ushort>();
        IntPtr module = LoadLibraryEx(exe, IntPtr.Zero, LOAD_AS_DATA);
        if (module != IntPtr.Zero) {
            bool found = false;
            EnumResourceNames(module, RT_GROUP_ICON, (m, t, n, p) => {
                if (found) return false;
                found = true;
                long v = n.ToInt64();
                group = (v >> 16) == 0 ? (object)(int)v : Marshal.PtrToStringUni(n);
                EnumResourceLanguages(m, t, n, (m2, t2, n2, lang, p2) => { langs.Add(lang); return true; }, IntPtr.Zero);
                return false;
            }, IntPtr.Zero);
            FreeLibrary(module);
        }
        if (langs.Count == 0) langs.Add(1033);
        byte[] file = File.ReadAllBytes(ico);
        int count = BitConverter.ToUInt16(file, 4);
        var dir = new MemoryStream();
        var w = new BinaryWriter(dir);
        w.Write((ushort)0); w.Write((ushort)1); w.Write((ushort)count);
        IntPtr update = BeginUpdateResource(exe, false);
        if (update == IntPtr.Zero) throw new Exception("BeginUpdateResource failed: " + Marshal.GetLastWin32Error());
        for (int i = 0; i < count; i++) {
            int e = 6 + 16 * i;
            int size = BitConverter.ToInt32(file, e + 8), offset = BitConverter.ToInt32(file, e + 12);
            byte[] image = new byte[size];
            Array.Copy(file, offset, image, 0, size);
            ushort id = (ushort)(9001 + i);   // new ids: the old images stay unused
            foreach (ushort lang in langs)
                if (!UpdateResource(update, RT_ICON, (IntPtr)id, lang, image, (uint)size))
                    throw new Exception("UpdateResource (icon) failed: " + Marshal.GetLastWin32Error());
            w.Write(file, e, 12);   // width, height, colours, reserved, planes, bit count, size
            w.Write(id);
        }
        byte[] groupData = dir.ToArray();
        foreach (ushort lang in langs) {
            bool ok = group is int
                ? UpdateResource(update, RT_GROUP_ICON, (IntPtr)(int)group, lang, groupData, (uint)groupData.Length)
                : UpdateResource(update, RT_GROUP_ICON, (string)group, lang, groupData, (uint)groupData.Length);
            if (!ok) throw new Exception("UpdateResource (group) failed: " + Marshal.GetLastWin32Error());
        }
        if (!EndUpdateResource(update, false)) throw new Exception("EndUpdateResource failed: " + Marshal.GetLastWin32Error());
    }
}
'@
[HmIcon]::Set($to, (Join-Path $PSScriptRoot 'hm.ico'))

$src = Get-Item $from
$stamp = '{0}|{1}' -f ([DateTimeOffset]$src.LastWriteTimeUtc).ToUnixTimeSeconds(), $src.Length
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'exe_source.txt'), $stamp)
