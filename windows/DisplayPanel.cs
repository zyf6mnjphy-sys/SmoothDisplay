using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace SmoothDisplay
{
    sealed partial class Panel
    {
        static readonly Color Sky = Color.FromArgb(132, 198, 255);

        void PaintTray(TrayPanel p)
        {
            int count = screens.Items.Count;
            int y = ToolPanel.Header(p, count == 0 ? "未连接" : count + " 台在线", count == 0 ? TrayPanel.Muted : Sky);
            int width = p.Width - 32;
            var display = Selected;
            if (display == null)
            {
                p.Text("尚未检测到在线显示器", 16, y, width, 54, 14, TrayPanel.Muted, false, 1);
                y += 59;
                if (!p.Preview) { p.Button("重新检测", 16, y, width, 33, Reload, false); y += 44; }
                ToolPanel.Footer(p, y, "显示设置");
                return;
            }

            var m = display.Current;
            string label = display.Primary ? "主显示器" : "扩展显示器";
            string id = display.Name.Replace(@"\\.\DISPLAY", "");
            p.Box(16, y, width, 98, 12, TrayPanel.Surface);
            Monitor(p, m, 25, y + 9, 94, 80);
            p.Text(label + "  " + id, 131, y + 8, width - 120, 23, 12, TrayPanel.Muted);
            p.Text(Resolution(m), 131, y + 30, width - 120, 32, p.Preview ? 20 : 22, TrayPanel.Ink, true);
            p.Text(RefreshName(m.Hz), 131, y + 62, width - 124, 26, 16, Sky, true);
            y += 109;
            int resolutions = display.Modes.Select(o => o.Resolution).Distinct().Count();
            int ratesHere = display.Modes.Count(o => o.Resolution == m.Resolution);
            if (p.Preview)
            {
                p.Text("分辨率", 16, y, 100, 24, 12, TrayPanel.Muted);
                p.Text(resolutions + " 档", p.Width - 132, y, 116, 24, 13, TrayPanel.Ink, true, 2);
                p.Text("当前分辨率可选刷新率", 16, y + 26, 192, 24, 12, TrayPanel.Muted);
                p.Text(ratesHere + " 档", p.Width - 132, y + 26, 116, 24, 13, TrayPanel.Ink, true, 2);
                if (favorites.Items.Count > 0)
                {
                    p.Text("收藏模式", 16, y + 52, 140, 24, 12, TrayPanel.Muted);
                    p.Text(favorites.Items.Count + " 个", p.Width - 132, y + 52, 116, 24, 13, TrayPanel.Ink, true, 2);
                    y += 26;
                }
                ToolPanel.Footer(p, y + 52);
                return;
            }

            if (count > 1)
            {
                Stepper(p, "显示器", screens, (screens.SelectedIndex + 1) + " / " + count, y);
                y += 43;
            }
            Stepper(p, "分辨率", sizes, ((string)sizes.SelectedItem ?? "").Replace("x", " × "), y);
            Stepper(p, "刷新率", rates, rates.SelectedItem == null ? "—" : RefreshName((int)rates.SelectedItem), y + 42);
            y += 86;
            ToolPanel.Toggle(p, "锁定当前刷新率", y, lockRate.Checked, () => lockRate.Checked = !lockRate.Checked);
            ToolPanel.Toggle(p, "仅显示相同比例", y + 36, aspect.Checked, () => aspect.Checked = !aspect.Checked);
            y += 81;

            Mode target;
            bool available = GetSelection(out target);
            bool canSwitch = available && target.Key != m.Key && !switching;
            bool star = available && saved.Contains(Favorite(target));
            Action save = () => {
                if (display != Selected) return;
                if (!saved.Add(Favorite(target))) saved.Remove(Favorite(target));
                SaveFavorites();
            };
            p.Button(star ? "取消收藏" : "收藏选择", 16, y, 99, 34, available ? save : null, false);
            Action apply = () => { if (display == Selected) Switch(target); };
            bool hover = p.Hit("应用模式", 123, y, 129, 34, canSwitch ? apply : null);
            p.Box(123, y, 129, 34, 8, canSwitch ? Color.FromArgb(hover ? 84 : 49, Sky) : TrayPanel.Surface);
            p.Text(canSwitch ? "应用模式" : "当前模式", 123, y, 129, 34, 13,
                canSwitch ? Sky : TrayPanel.Muted, true, 1);
            Mode last;
            bool canUndo = previous.TryGetValue(display.Name, out last) && last.Key != m.Key &&
                display.Modes.Any(o => o.Key == last.Key) && !switching;
            Action undo = () => { if (display == Selected) Switch(last); };
            p.Button("撤销", 260, y, 88, 34, canUndo ? undo : null);
            y += 41;
            p.Text("切换后 12 秒内未确认将自动恢复", 16, y, width, 23, 11, TrayPanel.Muted, false, 1);
            y += 31;

            if (favorites.Items.Count != 0)
            {
                p.Rule(16, y, width);
                p.Text("收藏模式", 16, y + 7, width, 25, 12, TrayPanel.Muted);
                y += 37;
                foreach (Mode choice in favorites.Items)
                {
                    bool current = choice.Key == m.Key;
                    Action use = () => { if (display == Selected) Switch(choice); };
                    bool hot = p.Hit("切换至 " + choice.Key, 16, y, width, 33, current || switching ? null : use);
                    if (hot) p.Box(16, y, width, 33, 7, TrayPanel.Hover);
                    p.Text(Resolution(choice) + "   ·   " + RefreshName(choice.Hz), 23, y, width - 71, 33, 13, TrayPanel.Ink);
                    p.Text(current ? "当前" : "切换", p.Width - 78, y, 55, 33, 12,
                        current ? TrayPanel.Muted : Sky, false, 2);
                    y += 33;
                }
                y += 9;
            }
            p.Button("重新检测", 16, y, 162, 34, Reload, false);
            p.Button("系统缩放设置", 186, y, 162, 34, () => Process.Start("ms-settings:display"));
            ToolPanel.Footer(p, y + 46, "显示器管理");
        }

        static string Resolution(Mode m) { return m.Width + " × " + m.Height; }
        static string RefreshName(int hz) { return hz <= 1 ? "默认刷新率" : hz + " Hz"; }

        static void Stepper(TrayPanel p, string name, ComboBox box, string value, int y)
        {
            p.Text(name, 16, y, 95, 34, 13, TrayPanel.Ink);
            p.Text(value, 137, y, 176, 34, 15, Sky, true, 1);
            for (int step = -1; step <= 1; step += 2)
            {
                int next = box.SelectedIndex + step;
                bool valid = next >= 0 && next < box.Items.Count;
                Action move = () => { if (next < box.Items.Count) box.SelectedIndex = next; };
                int x = step < 0 ? 102 : 313;
                bool over = p.Hit((step < 0 ? "上一档" : "下一档") + name, x, y, 35, 34, valid ? move : null, false);
                p.Box(x, y, 35, 34, 8, over ? TrayPanel.Hover : TrayPanel.Surface);
                p.Text(step < 0 ? "−" : "+", x, y, 35, 34, 18, valid ? TrayPanel.Ink : TrayPanel.Muted, false, 1);
            }
        }

        // Draw the active display at its real aspect ratio. This is purely a
        // mode indicator, never a capture of the user's screen.
        static void Monitor(TrayPanel p, Mode mode, int x, int y, int width, int height)
        {
            double ratio = Math.Min((width - 6.0) / mode.Width, (height - 17.0) / mode.Height);
            int w = Math.Max(8, (int)Math.Round(mode.Width * ratio)), h = Math.Max(8, (int)Math.Round(mode.Height * ratio));
            int left = x + (width - w) / 2, top = y + (height - h - 10) / 2;
            p.Box(x + width / 2 - 3, top + h, 6, 9, 1, TrayPanel.Muted);
            p.Box(x + width / 2 - 14, top + h + 8, 28, 3, 2, TrayPanel.Muted);
            p.Box(left - 2, top - 2, w + 4, h + 4, 6, Color.FromArgb(181, 190, 210));
            p.Box(left - 1, top - 1, w + 2, h + 2, 5, TrayPanel.Background);
            var state = p.G.Save();
            using (var clip = TrayPanel.Round(left + 1, top + 1, w - 2, h - 2, 4))
            using (var sky = new LinearGradientBrush(new Rectangle(left, top, w, h),
                Color.FromArgb(47, 98, 197), Color.FromArgb(116, 202, 249), 132f))
            using (var ridge = new SolidBrush(Color.FromArgb(109, 38, 53, 153)))
            {
                p.G.SetClip(clip, CombineMode.Intersect);
                p.G.FillRectangle(sky, left, top, w, h);
                p.G.FillEllipse(ridge, left - w / 4, top + h / 2, w * 2, h * 2);
                p.G.FillEllipse(ridge, left + w / 3, top + h / 3, w * 2, h * 2);
            }
            p.G.Restore(state);
        }
    }
}
