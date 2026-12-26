using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace SmoothDisplay
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (args.Length != 0 && args[0] == "--self-test") return Test();
            if (args.Length != 0 && args[0] == "--list")
            {
                foreach (Display d in Display.All())
                {
                    Console.WriteLine(d);
                    Console.WriteLine("  " + String.Join(" ", d.Modes.Select(m => m.Key)));
                }
                return 0;
            }
            if (args.Length != 0 && args[0] == "--set")
            {
                Application.EnableVisualStyles();
                Display d = Display.All().FirstOrDefault(x => args.Length < 3 ? x.Primary :
                    x.Name.Equals(args[2], StringComparison.OrdinalIgnoreCase));
                Mode target;
                if (args.Length < 2 || args.Length > 3 || d == null || !d.Find(args[1], out target))
                {
                    Console.Error.WriteLine("Usage: --set WIDTHxHEIGHT[@HZ] [DEVICE] (see --list)");
                    return 2;
                }
                try { return d.TrySwitch(target, () => Confirm(d, target)) ? 0 : 1; }
                catch (Exception e) { Console.Error.WriteLine(e.Message); return 1; }
            }
            return ToolBridge.Run(args, () => new Panel());
        }

        internal static bool Confirm(Display d, Mode target)
        {
            using (var dialog = new ModeDialog(d, target))
                return dialog.ShowDialog() == DialogResult.Yes && dialog.InTime;
        }

        static int Test()
        {
            if (Marshal.SizeOf(typeof(Mode)) != 220) return 1;
            var displays = Display.All().ToList();
            if (displays.Count == 0) return 2;
            foreach (Display d in displays)
            {
                Mode m;
                if (!d.Find(d.Current.Key, out m) || !d.Find(d.Current.Resolution, out m) ||
                    m.Key != d.Current.Key || d.Find("0x0", out m)) return 3;
            }
            string steps = "";
            Func<int, int> apply = f => { steps += f; return 0; };
            Func<int> restore = () => { steps += "R"; return 0; };
            if (Display.Trial(apply, () => false, restore) || steps != "20R") return 4;
            steps = "";
            if (!Display.Trial(apply, () => true, restore) || steps != "201") return 5;
            steps = "";
            try { Display.Trial(f => f == 1 ? -1 : apply(f), () => true, restore); return 6; }
            catch (InvalidOperationException) { if (steps != "20R") return 7; }
            steps = "";
            try { Display.Trial(f => -1, () => true, restore); return 8; }
            catch (InvalidOperationException) { if (steps != "") return 9; }
            Console.WriteLine("Mode enumeration and preview/restore tests passed.");
            return 0;
        }
    }

    sealed partial class Panel : Form
    {
        readonly string file = Path.Combine(ToolBridge.DataDir, "favorites.txt");
        readonly HashSet<string> saved = new HashSet<string>();
        readonly Dictionary<string, Mode> previous = new Dictionary<string, Mode>();
        bool switching;
        Display Selected { get { return screens.SelectedItem as Display; } }

        public Panel()
        {
            Setup();
            if (File.Exists(file)) saved.UnionWith(File.ReadAllLines(file));
            screens.SelectedIndexChanged += delegate { Options(); };
            lockRate.CheckedChanged += delegate { Options(); };
            aspect.CheckedChanged += delegate { Options(); };
            sizes.SelectedIndexChanged += delegate { RefreshRates(); };
            slider.ValueChanged += delegate { if (slider.Value < sizes.Items.Count) sizes.SelectedIndex = slider.Value; };
            favorites.DoubleClick += delegate { if (favorites.SelectedItem != null) Switch((Mode)favorites.SelectedItem); };
            rates.SelectedIndexChanged += delegate { RefreshPreview(); };
            VisibleChanged += delegate { if (Visible) Reload(); };
            ToolBridge.Action = command => { if (command == "refresh") Reload(); };
            ToolBridge.Status = () => Selected == null ? "无在线显示器" : Selected.Current.ToString();
            ToolBridge.PaintTray = PaintTray;
            Reload();
        }

        void Reload()
        {
            if (switching) return;
            string key = Selected == null ? "" : Selected.Name;
            screens.Items.Clear();
            foreach (var item in Display.All()) screens.Items.Add(item);
            screens.SelectedItem = screens.Items.Cast<Display>().FirstOrDefault(x => x.Name == key);
            if (Selected == null && screens.Items.Count > 0) screens.SelectedIndex = 0;
            if (Selected == null) Options();
            notice = ""; RefreshPreview();
        }

        protected override void WndProc(ref Message message)
        {
            base.WndProc(ref message);
            if (message.Msg == 0x7E && !switching && IsHandleCreated)
                BeginInvoke(new MethodInvoker(Reload)); // WM_DISPLAYCHANGE
        }

        string Favorite(Mode m) { return Selected.Name + "|" + m.Key; }

        void AddFavorite()
        {
            Mode m;
            if (GetSelection(out m) && saved.Add(Favorite(m))) SaveFavorites();
        }

        void DeleteFavorite()
        {
            if (Selected != null && favorites.SelectedItem != null && saved.Remove(Favorite((Mode)favorites.SelectedItem))) SaveFavorites();
        }

        void SaveFavorites()
        {
            try { File.WriteAllLines(file, saved); notice = ""; }
            catch (IOException e) { notice = e.Message; }
            catch (UnauthorizedAccessException e) { notice = e.Message; }
            UpdateFavorites();
        }

        void UpdateFavorites()
        {
            favorites.Items.Clear();
            if (Selected == null) return;
            foreach (var mode in Selected.Modes)
                if (saved.Contains(Favorite(mode))) favorites.Items.Add(mode);
            RefreshPreview();
        }

        void Options()
        {
            UpdateFavorites();
            sizes.Items.Clear();
            rates.Items.Clear();
            if (Selected == null) return;
            var cur = Selected.Current;
            foreach (var key in Selected.Modes.Where(m => (!lockRate.Checked || m.Hz == cur.Hz) &&
                (!aspect.Checked || Math.Abs((double)m.Width / m.Height - (double)cur.Width / cur.Height) < 0.035))
                .Select(m => m.Resolution).Distinct()) sizes.Items.Add(key);
            slider.Maximum = sizes.Items.Count - 1;
            sizes.SelectedItem = cur.Resolution;
            RefreshRates();
        }

        void RefreshRates()
        {
            if (Selected == null || sizes.SelectedIndex < 0) return;
            slider.Value = sizes.SelectedIndex;
            int desired = lockRate.Checked || rates.SelectedItem == null ? Selected.Current.Hz : (int)rates.SelectedItem;
            rates.Items.Clear();
            foreach (var m in Selected.Modes.Where(x => x.Resolution == (string)sizes.SelectedItem))
                if (!lockRate.Checked || m.Hz == desired) rates.Items.Add(m.Hz);
            rates.SelectedItem = rates.Items.Cast<int>().OrderBy(hz => Math.Abs(hz - desired)).First();
        }

        bool GetSelection(out Mode m)
        {
            m = new Mode();
            return Selected != null && sizes.SelectedItem != null && rates.SelectedItem != null &&
                Selected.Find(sizes.SelectedItem + "@" + rates.SelectedItem, out m);
        }

        void Switch(Mode m)
        {
            Display d = Selected;
            if (ToolBridge.Smoke || switching || d == null || d.Current.Key == m.Key) return;
            switching = true;
            try
            {
                if (d.TrySwitch(m, () => Program.Confirm(d, m))) previous[d.Name] = d.Current;
            }
            catch (Exception e) { MessageBox.Show(this, e.Message, "SmoothDisplay"); }
            finally { switching = false; Reload(); }
        }
    }
}
