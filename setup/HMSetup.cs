// HM_Setup.exe: installs HOOD Malevolence (HM) next to HOOD, and makes HM again after a Steam update.
//   HM_Setup.exe                    install (or repair): finds HOOD through Steam, makes the "HOOD Malevolence" folder
//                                   next to it and a desktop shortcut. Your normal HOOD is not touched.
//   HM_Setup.exe --game "<dir>"     the same, with HOOD's folder given
//   HM_Setup.exe --quiet            no windows: errors go to stderr and the exit code (scripts, tests)
//   hm_setup.exe --relink "<dir>"   run by HM itself (hm\hm.gd) after Steam updated HOOD: waits for HM to close,
//                                   makes HM.exe and the links again, starts HM.
// The "HOOD Malevolence" folder: HM.exe (a copy of HOOD.exe with HM's icon), HM.pck and Steam's DLLs (hard links to
// the Steam copy: the same files under another name, no extra space), override.cfg and hm\ (HM's code, carried
// inside this exe), mods\ for real mods. Saves, settings and mod choices: %APPDATA%\HOOD_Malevolence.
// Built by setup\build.cmd with the C# compiler that comes with Windows (.NET Framework 4): C# 5 only.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("HOOD Malevolence Setup")]
[assembly: AssemblyProduct("HOOD Malevolence")]
[assembly: AssemblyDescription("Installs HOOD Malevolence, a launcher for HOOD dedicated servers. HOOD is a game by AOZ.")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class HMSetup {
    const int AppId = 5165390;
    const string Title = "HOOD Malevolence";
    static readonly bool Es = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "es";
    static bool quiet;

    static string T(string es, string en) { return Es ? es : en; }

    [STAThread]
    static int Main(string[] args) {
        string game = Arg(args, "--game");
        string relink = Arg(args, "--relink");
        quiet = Array.IndexOf(args, "--quiet") >= 0;
        try {
            if (relink != null) {
                Relink(relink);
                return 0;
            }
            return Install(game) ? 0 : 2;
        } catch (Exception e) {
            Say(T("No se pudo terminar:\n\n", "Could not finish:\n\n") + e.Message, MessageBoxIcon.Error);
            return 1;
        }
    }

    static void Say(string text, MessageBoxIcon icon) {
        if (quiet) Console.Error.WriteLine(text);
        else MessageBox.Show(text, Title, MessageBoxButtons.OK, icon);
    }

    static string Arg(string[] args, string name) {
        for (int i = 0; i + 1 < args.Length; i++)
            if (args[i] == name) return args[i + 1];
        return null;
    }

    // ------------------------------------------------------------------------------------------------ install

    static bool Install(string game) {
        if (game == null || !File.Exists(Path.Combine(game, "HOOD.exe"))) game = FindHood();
        if (game == null) {
            Say(T("HOOD Malevolence necesita HOOD comprado e instalado en Steam.\n\nInstala HOOD desde Steam y vuelve a abrir este instalador.",
                "HOOD Malevolence needs HOOD bought and installed on Steam.\n\nInstall HOOD from Steam, then run this setup again."),
                MessageBoxIcon.Warning);
            if (!quiet) Process.Start("steam://store/" + AppId);
            return false;
        }
        string hm = Path.Combine(Path.GetDirectoryName(game.TrimEnd('\\', '/')), Title);
        string user = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "HOOD_Malevolence");
        if (File.Exists(Path.Combine(hm, "HM.exe")) && !WaitDeletable(Path.Combine(hm, "HM.exe"), 0))
            throw new Exception(T("HOOD Malevolence está abierto: ciérralo y vuelve a intentarlo.",
                "HOOD Malevolence is running: close it and try again."));
        Directory.CreateDirectory(Path.Combine(hm, "mods"));
        Directory.CreateDirectory(user);
        string self = Path.GetFullPath(Assembly.GetExecutingAssembly().Location);
        // earlier HM versions: their files go (and the old hm\, except this very exe when it runs from there)
        foreach (string old in new[] { "HM_launch.ps1", "hood_game_path.txt", "install_hm.ps1", "find_game.ps1",
                "HOOD Malevolence.exe", "HOOD Malevolence.pck" })
            if (File.Exists(Path.Combine(hm, old))) File.Delete(Path.Combine(hm, old));
        foreach (string old in new[] { @"mods\hood_servers", @"mods\hood_malevolence" })
            if (Directory.Exists(Path.Combine(hm, old))) Directory.Delete(Path.Combine(hm, old), true);
        string code = Path.Combine(hm, "hm");
        if (Directory.Exists(code))
            foreach (string f in Directory.GetFiles(code, "*", SearchOption.AllDirectories))
                if (!string.Equals(Path.GetFullPath(f), self, StringComparison.OrdinalIgnoreCase)) File.Delete(f);
        // HM's code, carried in this exe
        Assembly me = Assembly.GetExecutingAssembly();
        foreach (string name in me.GetManifestResourceNames()) {
            string to = Path.Combine(hm, name.Replace('/', '\\'));
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            using (Stream s = me.GetManifestResourceStream(name))
            using (FileStream f = File.Create(to))
                s.CopyTo(f);
        }
        string kept = Path.Combine(code, "hm_setup.exe");   // HM runs it after a Steam update
        if (!string.Equals(self, Path.GetFullPath(kept), StringComparison.OrdinalIgnoreCase)) File.Copy(self, kept, true);
        // earlier HM versions were mods: their entries leave the mod choices
        string cfg = Path.Combine(user, "mods.cfg");
        if (File.Exists(cfg))
            File.WriteAllText(cfg, Regex.Replace(File.ReadAllText(cfg), @"(?m)^(hood_servers|hood_malevolence)=.*\r?\n", ""));
        MakeExe(game, hm);
        Link(game, hm);
        // the first time, HM starts with your HOOD's settings (video, controls, sound), never its saves
        string mine = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Godot\app_userdata\HOOD\settings.cfg");
        if (File.Exists(mine) && !File.Exists(Path.Combine(user, "settings.cfg"))) File.Copy(mine, Path.Combine(user, "settings.cfg"));
        Shortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Title + ".lnk"), hm);
        if (quiet) {
            Console.WriteLine("installed: " + hm);
            return true;
        }
        if (MessageBox.Show(T("HOOD Malevolence está instalado en:\n" + hm + "\n\nTienes el acceso directo \"HOOD Malevolence\" en el escritorio. ¿Abrirlo ahora?",
                "HOOD Malevolence is installed in:\n" + hm + "\n\nThe \"HOOD Malevolence\" shortcut is on your desktop. Start it now?"),
                Title, MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
            Start(hm);
        return true;
    }

    // ------------------------------------------------------------------------------------------------ relink

    // After a Steam update: HM closed itself to let this run (hm\hm.gd); its exe is free once it has really exited.
    static void Relink(string game) {
        string hm = Path.GetDirectoryName(Path.GetDirectoryName(Path.GetFullPath(Assembly.GetExecutingAssembly().Location)));
        if (!File.Exists(Path.Combine(game, "HOOD.exe")) || !File.Exists(Path.Combine(hm, "override.cfg")))
            throw new Exception(T("No encuentro HOOD o HOOD Malevolence. Vuelve a instalar HOOD Malevolence.",
                "HOOD or HOOD Malevolence not found. Install HOOD Malevolence again."));
        if (!WaitDeletable(Path.Combine(hm, "HM.exe"), 30))
            throw new Exception(T("HOOD Malevolence sigue abierto.", "HOOD Malevolence is still running."));
        MakeExe(game, hm);
        Link(game, hm);
        Start(hm);
    }

    // True once [path] is gone or could be removed (a running exe can't be), trying for [seconds].
    static bool WaitDeletable(string path, int seconds) {
        for (int i = 0; ; i++) {
            try {
                if (File.Exists(path)) File.Delete(path);
                return true;
            } catch (IOException) {
            } catch (UnauthorizedAccessException) {
            }
            if (i >= seconds * 2) return false;
            Thread.Sleep(500);
        }
    }

    static void Start(string hm) {
        var p = new ProcessStartInfo(Path.Combine(hm, "HM.exe"), "--rendering-driver d3d12 -- --no-intro");
        p.WorkingDirectory = hm;
        p.UseShellExecute = false;
        Process.Start(p);
    }

    // ------------------------------------------------------------------------------------------------ files

    // HM.exe: a copy of HOOD.exe (the Godot runtime) with HM's icon; hm\exe_source.txt notes which HOOD.exe it was
    // made from ("unix seconds|bytes"), so HM knows when Steam updated HOOD.
    static void MakeExe(string game, string hm) {
        string from = Path.Combine(game, "HOOD.exe");
        string to = Path.Combine(hm, "HM.exe");
        if (File.Exists(to)) File.Delete(to);   // never write through an old hard link (that would change HOOD.exe)
        File.Copy(from, to);
        File.SetAttributes(to, FileAttributes.Normal);
        Icon.Set(to, Path.Combine(hm, @"hm\hm.ico"));
        var src = new FileInfo(from);
        long seconds = (long)(src.LastWriteTimeUtc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds;
        File.WriteAllText(Path.Combine(hm, @"hm\exe_source.txt"), seconds + "|" + src.Length);
    }

    [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool CreateHardLink(string link, string target, IntPtr security);

    // HM.pck and Steam's files: hard links to the Steam copy (a plain copy when HOOD is on another drive).
    static void Link(string game, string hm) {
        var pairs = new Dictionary<string, string>();
        pairs["HOOD.pck"] = "HM.pck";
        pairs["steam_appid.txt"] = "steam_appid.txt";
        foreach (string dll in Directory.GetFiles(game, "*.dll")) pairs[Path.GetFileName(dll)] = Path.GetFileName(dll);
        foreach (KeyValuePair<string, string> pair in pairs) {
            string from = Path.Combine(game, pair.Key);
            string to = Path.Combine(hm, pair.Value);
            if (!File.Exists(from)) continue;
            if (File.Exists(to)) File.Delete(to);
            if (!CreateHardLink(to, from, IntPtr.Zero)) File.Copy(from, to);
        }
    }

    static void Shortcut(string lnk, string hm) {
        Type shell = Type.GetTypeFromProgID("WScript.Shell");
        object sh = Activator.CreateInstance(shell);
        object link = shell.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnk });
        Type t = link.GetType();
        string exe = Path.Combine(hm, "HM.exe");
        t.InvokeMember("TargetPath", BindingFlags.SetProperty, null, link, new object[] { exe });
        t.InvokeMember("Arguments", BindingFlags.SetProperty, null, link, new object[] { "--rendering-driver d3d12 -- --no-intro" });
        t.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, link, new object[] { hm });
        t.InvokeMember("IconLocation", BindingFlags.SetProperty, null, link, new object[] { exe + ",0" });
        t.InvokeMember("Save", BindingFlags.InvokeMethod, null, link, null);
    }

    // ------------------------------------------------------------------------------------------------ Steam

    // HOOD as Steam installed it: Steam's libraries (libraryfolders.vdf) and app 5165390's manifest, like HM itself
    // checks at start (a folder copied by hand does not count).
    static string FindHood() {
        string steam = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", null) as string;
        if (string.IsNullOrEmpty(steam)) return null;
        var libs = new List<string>();
        libs.Add(steam.Replace('/', '\\'));
        string vdf = Path.Combine(libs[0], @"steamapps\libraryfolders.vdf");
        if (File.Exists(vdf))
            foreach (Match m in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s+\"([^\"]+)\""))
                libs.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
        foreach (string lib in libs) {
            string manifest = Path.Combine(lib, @"steamapps\appmanifest_" + AppId + ".acf");
            if (!File.Exists(manifest)) continue;
            Match m = Regex.Match(File.ReadAllText(manifest), "\"installdir\"\\s+\"([^\"]+)\"");
            if (!m.Success) continue;
            string dir = Path.Combine(lib, @"steamapps\common", m.Groups[1].Value);
            if (File.Exists(Path.Combine(dir, "HOOD.exe")) && File.Exists(Path.Combine(dir, "HOOD.pck"))) return dir;
        }
        return null;
    }
}

// The exe's first icon group (the one Explorer shows) gets the .ico's images, in every language it has.
static class Icon {
    const uint LoadAsData = 0x2;
    static readonly IntPtr RtIcon = (IntPtr)3, RtGroupIcon = (IntPtr)14;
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

    public static void Set(string exe, string ico) {
        object group = 1;
        var langs = new List<ushort>();
        IntPtr module = LoadLibraryEx(exe, IntPtr.Zero, LoadAsData);
        if (module != IntPtr.Zero) {
            bool found = false;
            NameProc names = (m, t, n, p) => {
                if (found) return false;
                found = true;
                long v = n.ToInt64();
                group = (v >> 16) == 0 ? (object)(int)v : Marshal.PtrToStringUni(n);
                LangProc each = (m2, t2, n2, lang, p2) => { langs.Add(lang); return true; };
                EnumResourceLanguages(m, t, n, each, IntPtr.Zero);
                return false;
            };
            EnumResourceNames(module, RtGroupIcon, names, IntPtr.Zero);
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
                if (!UpdateResource(update, RtIcon, (IntPtr)id, lang, image, (uint)size))
                    throw new Exception("UpdateResource (icon) failed: " + Marshal.GetLastWin32Error());
            w.Write(file, e, 12);   // width, height, colours, reserved, planes, bit count, size
            w.Write(id);
        }
        byte[] groupData = dir.ToArray();
        foreach (ushort lang in langs) {
            bool ok = group is int
                ? UpdateResource(update, RtGroupIcon, (IntPtr)(int)group, lang, groupData, (uint)groupData.Length)
                : UpdateResource(update, RtGroupIcon, (string)group, lang, groupData, (uint)groupData.Length);
            if (!ok) throw new Exception("UpdateResource (group) failed: " + Marshal.GetLastWin32Error());
        }
        if (!EndUpdateResource(update, false)) throw new Exception("EndUpdateResource failed: " + Marshal.GetLastWin32Error());
    }
}
