// "Workshop Weaver.exe": abre o companheiro com o jogo e o fecha com ele, sem nenhuma janela. Nada fica rodando depois.
// O instalador (workspace/setup.mjs) o compila neste PC, com o compilador que vem no Windows: nenhum .exe é baixado.
//
//   "Workshop Weaver.exe" <jogo e os argumentos dele>   é o que as opções de inicialização da Steam chamam
//   "Workshop Weaver.exe"                               pelo menu Iniciar: abre o jogo, ou acompanha o que já está aberto
//   "Workshop Weaver.exe" --steam <dll> list            os mods inscritos, um número por linha
//   "Workshop Weaver.exe" --steam <dll> unsubscribe <n> cancela a inscrição em um
//
// Regra que vale mais que as outras: se algo daqui falhar, o jogo abre do mesmo jeito.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

static class Launcher
{
    static readonly string Here = AppDomain.CurrentDomain.BaseDirectory;

    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length >= 3 && args[0] == "--steam") return Steam.Run(args);
        string command = Rest(Environment.CommandLine);
        bool first;
        using (var one = new Mutex(true, "Local\\WorkshopWeaverCompanion", out first))
        {
            Process companion = first ? OpenCompanion() : null;
            int code = 0;
            try
            {
                if (command != "") code = Play(command);
                else if (!GameIsOpen())
                {
                    Process.Start("steam://rungameid/322330");
                    for (int i = 0; i < 180 && !GameIsOpen(); i++) Thread.Sleep(1000);
                }
                // o jogo pode se abrir de novo sozinho, depois de uma atualização
                for (int away = 0; away < 3; away = GameIsOpen() ? 0 : away + 1) Thread.Sleep(1000);
            }
            finally { CloseCompanion(companion); }
            return code;
        }
    }

    // a linha de comando sem o nome deste programa, letra por letra: as aspas do jogo não são nossas
    static string Rest(string line)
    {
        line = line.TrimStart();
        string me = Application.ExecutablePath; // pode vir sem aspas, mesmo com espaços
        int end = line.StartsWith(me, StringComparison.OrdinalIgnoreCase) ? me.Length : line.StartsWith("\"") ? line.IndexOf('"', 1) + 1 : line.IndexOf(' ');
        return end <= 0 || end >= line.Length ? "" : line.Substring(end).Trim();
    }

    static int Play(string command)
    {
        string file, rest;
        if (command.StartsWith("\""))
        {
            int end = command.IndexOf('"', 1);
            file = command.Substring(1, end - 1);
            rest = command.Substring(end + 1).Trim();
        }
        else
        {
            int end = command.IndexOf(' ');
            file = end < 0 ? command : command.Substring(0, end);
            rest = end < 0 ? "" : command.Substring(end + 1).Trim();
        }
        try
        {
            // mesma pasta e mesmas variáveis que a Steam nos deu: é por elas que o jogo sabe quem o abriu
            using (Process game = Process.Start(new ProcessStartInfo(file, rest) { UseShellExecute = false }))
            {
                game.WaitForExit();
                return game.ExitCode;
            }
        }
        catch (Exception e)
        {
            MessageBox.Show("Workshop Weaver could not start the game:\n\n" + command + "\n\n" + e.Message
                + "\n\nTo play without it, clear the game's launch options in Steam.", "Workshop Weaver", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }
    }

    static bool GameIsOpen()
    {
        foreach (Process p in Process.GetProcesses())
            using (p)
                if (p.ProcessName.StartsWith("dontstarve", StringComparison.OrdinalIgnoreCase) && p.ProcessName.IndexOf("dedicated", StringComparison.OrdinalIgnoreCase) < 0) return true;
        return false;
    }

    static Process OpenCompanion()
    {
        try
        {
            string node = Path.Combine(Here, "workspace", "bin", "node.exe");
            if (!File.Exists(node)) node = File.ReadAllText(Path.Combine(Here, "state", "node.txt")).Trim();
            string script = Path.Combine(Here, "workspace", "ww.mjs");
            if (!File.Exists(node) || !File.Exists(script)) return null;
            // a entrada dele é um cano nosso: quando fecha, ele se despede e sai, mesmo que este programa seja morto
            return Process.Start(new ProcessStartInfo(node, "\"" + script + "\" serve --with-game")
            {
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, WorkingDirectory = Here
            });
        }
        catch { return null; }
    }

    static void CloseCompanion(Process p)
    {
        if (p == null) return;
        try
        {
            p.StandardInput.Close();
            if (!p.WaitForExit(4000)) p.Kill();
        }
        catch { /* já saiu */ }
    }
}

// As inscrições na Oficina, pela biblioteca da Steam que vem com o jogo. O jogo só sabe cancelar todas de uma vez.
static class Steam
{
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibrary(string path);
    [DllImport("kernel32", CharSet = CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr dll, string name);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] [return: MarshalAs(UnmanagedType.I1)] delegate bool Init();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate void Plain();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate IntPtr Interface();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate uint Count(IntPtr ugc);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate uint Items(IntPtr ugc, [Out] ulong[] ids, uint max);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate uint State(IntPtr ugc, ulong id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate ulong Call(IntPtr ugc, ulong id);

    static IntPtr dll;
    static T Get<T>(string name) where T : class
    {
        IntPtr f = GetProcAddress(dll, name);
        return f == IntPtr.Zero ? null : Marshal.GetDelegateForFunctionPointer(f, typeof(T)) as T;
    }

    // 0 certo, 3 sem a Steam, 4 ela não respondeu
    public static int Run(string[] args)
    {
        Environment.SetEnvironmentVariable("SteamAppId", "322330");
        Environment.SetEnvironmentVariable("SteamGameId", "322330");
        dll = LoadLibrary(args[1]);
        if (dll == IntPtr.Zero) return 3;
        var init = Get<Init>("SteamAPI_Init");
        if (init == null || !init()) return 3;
        try
        {
            Interface make = null; // o número muda quando o jogo atualiza a biblioteca
            for (int v = 30; v >= 10 && make == null; v--) make = Get<Interface>("SteamAPI_SteamUGC_v0" + v);
            IntPtr ugc = make == null ? IntPtr.Zero : make();
            if (ugc == IntPtr.Zero) return 3;
            if (args[2] == "list")
            {
                var ids = new ulong[Get<Count>("SteamAPI_ISteamUGC_GetNumSubscribedItems")(ugc)];
                uint n = Get<Items>("SteamAPI_ISteamUGC_GetSubscribedItems")(ugc, ids, (uint)ids.Length);
                for (uint i = 0; i < n; i++) Console.Out.WriteLine(ids[i]);
                Console.Out.Flush();
                return 0;
            }
            if (args[2] == "unsubscribe" && args.Length == 4 && Regex.IsMatch(args[3], "^[0-9]+$"))
            {
                ulong id = ulong.Parse(args[3]);
                var state = Get<State>("SteamAPI_ISteamUGC_GetItemState");
                var pump = Get<Plain>("SteamAPI_RunCallbacks");
                Get<Call>("SteamAPI_ISteamUGC_UnsubscribeItem")(ugc, id);
                for (int i = 0; i < 100; i++)
                {
                    pump();
                    if ((state(ugc, id) & 1) == 0) { for (int j = 0; j < 5; j++) { pump(); Thread.Sleep(100); } return 0; } // mais um instante, para o pedido sair
                    Thread.Sleep(100);
                }
                return 4;
            }
            return 2;
        }
        finally { Get<Plain>("SteamAPI_Shutdown")(); }
    }
}
